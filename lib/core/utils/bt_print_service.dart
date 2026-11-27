import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../printing/label_raster.dart';
import '../services/token_storage.dart';

/// Key untuk SharedPreferences
const _kPrinterMac = 'bt_printer_mac';
const _kPrinterName = 'bt_printer_name';

/// Service untuk print langsung ke thermal printer via classic Bluetooth (SPP)
/// Tidak membutuhkan RawBT atau aplikasi pihak ketiga lainnya.
class BtPrintService {
  BtPrintService({
    required this.baseUrl,
    this.defaultSystem = 'pps',
    this.httpClient,
    this.getAuthHeader,
  });

  final String baseUrl;
  final String defaultSystem;
  final http.Client? httpClient;
  final Map<String, String> Function()? getAuthHeader;

  // =============== PENGIRIMAN PER RANGKAP =================
  //
  // Satu label ESC/POS ±70 KB, dikirim sekaligus — cara ini terbukti tajam
  // untuk SATU label. Masalahnya hanya saat data berikutnya (rangkap kedua /
  // label berikutnya) langsung menyusul selagi printer masih mencetak:
  // printer ber-buffer kecil membuang byte, salah menghitung panjang
  // `GS v 0`, lalu mencetak sisa gambar sebagai teks acak.
  //
  // Jadi setelah tiap rangkap terkirim (per pita, lihat "Pita raster" di
  // bawah) kita MENUNGGU perkiraan waktu cetaknya sebelum mengirim rangkap
  // berikutnya / sebelum job berikutnya memutus koneksi. (v1.0.212 sempat mengirim per potongan 1 KB dengan
  // jeda — lebih lambat dari kecepatan cetak, printer berhenti-jalan dan
  // hasilnya kasar/bergerigi; itu dibatalkan.)

  /// Asumsi kecepatan cetak konservatif: 35 mm/s × 8 dot/mm (203 dpi).
  static const assumedPrintLinesPerSecond = 280;

  /// Margin tambahan di atas perkiraan waktu cetak (potong/feed, latensi BT).
  static const printWaitMargin = Duration(milliseconds: 700);

  /// Perkiraan waktu printer mencetak [rasterLines] baris dot + margin.
  @visibleForTesting
  static Duration estimatedPrintTime(int rasterLines) => Duration(
    milliseconds:
        (rasterLines * 1000 / assumedPrintLinesPerSecond).round() +
        printWaitMargin.inMilliseconds,
  );

  // ── Pita raster (v1.0.215) ──
  //
  // Mengirim ±70 KB sekaligus masih bisa meluap di printer portable
  // (mis. Panda, baterai tidak penuh = cetak lebih lambat): sepertiga label
  // tercetak, sisanya teks acak. Jadi gambar dipecah menjadi pita, tiap
  // pita perintah `GS v 0` UTUH sendiri, dan tiap pita dikirim dalam SATU
  // write (bukan potongan 1 KB seperti v1.0.212 yang membuat printer
  // berhenti di tengah perintah → hasil kasar). Pita dikirim mendahului
  // perkiraan posisi cetak sejauh [sendLeadLines] baris saja, jadi buffer
  // printer tidak pernah berisi lebih dari ±2 pita.
  //
  // v1.0.216: bila printer sempat menunggu pita berikutnya, motor berhenti-
  // jalan dan baris di sambungan bergeser (tulisan "dobel"). Maka pita
  // dipotong di baris KOSONG (putih) — berhenti di situ tidak membekas.

  /// Tinggi sasaran satu pita `GS v 0` (baris dot). 96 × 72 byte ≈ 7 KB.
  static const rasterBandHeight = 96;

  /// Batas tinggi pita bila tidak ada baris kosong dekat sasaran (mis. di
  /// area QR). 256 × 72 byte ≈ 18 KB.
  static const rasterBandMaxHeight = 256;

  /// Pita minimal sebelum boleh dipotong di baris kosong.
  static const rasterBandMinHeight = 24;

  /// Kecepatan acuan pengiriman pita — di atas kecepatan cetak konservatif
  /// supaya printer yang lebih cepat jarang menunggu.
  static const sendLinesPerSecond = 480;

  /// Seberapa jauh pengiriman boleh mendahului perkiraan posisi cetak.
  static const sendLeadLines = 2 * rasterBandHeight;

  /// Jeda minimal (sejak mulai kirim rangkap) sebelum tiap bagian dikirim,
  /// berdasarkan jumlah baris raster bagian-bagian sebelumnya.
  @visibleForTesting
  static List<Duration> sendOffsets(
    List<int> partLines, {
    int linesPerSecond = sendLinesPerSecond,
    int leadLines = sendLeadLines,
  }) {
    final offsets = <Duration>[];
    var before = 0;
    for (final lines in partLines) {
      final ahead = before - leadLines;
      offsets.add(
        ahead <= 0
            ? Duration.zero
            : Duration(milliseconds: (ahead * 1000 / linesPerSecond).round()),
      );
      before += lines;
    }
    return offsets;
  }

  /// Pembagian gambar menjadi pita. [blankRows] = per baris, true bila
  /// baris itu putih semua. Potongan dipilih di antara dua baris kosong
  /// terdekat ke [target] (cari ke atas dulu, lalu ke bawah s.d. [max]);
  /// bila tidak ada, dipotong di [target].
  @visibleForTesting
  static List<({int start, int height})> rasterBands(
    List<bool> blankRows, {
    int target = rasterBandHeight,
    int min = rasterBandMinHeight,
    int max = rasterBandMaxHeight,
  }) {
    final h = blankRows.length;
    bool quietCut(int c) => c > 0 && c < h && blankRows[c - 1] && blankRows[c];
    final bands = <({int start, int height})>[];
    var start = 0;
    while (start < h) {
      if (h - start <= target) {
        bands.add((start: start, height: h - start));
        break;
      }
      int? cut;
      for (var c = start + target; c >= start + min && cut == null; c--) {
        if (quietCut(c)) cut = c;
      }
      for (var c = start + target + 1;
          c <= start + max && c < h && cut == null;
          c++) {
        if (quietCut(c)) cut = c;
      }
      cut ??= start + target;
      bands.add((start: start, height: cut - start));
      start = cut;
    }
    return bands;
  }

  /// Baris yang seluruh pikselnya putih (aman jadi sambungan pita).
  static List<bool> _blankRows(img.Image image) => [
    for (var y = 0; y < image.height; y++)
      () {
        for (var x = 0; x < image.width; x++) {
          if (image.getPixel(x, y).r < 128) return false;
        }
        return true;
      }(),
  ];

  /// Kirim [job] sebanyak [copies] kali; tiap rangkap dikirim per pita
  /// (lihat [sendOffsets]) lalu ditunggu sampai (perkiraan) selesai
  /// tercetak. Return false bila gagal.
  Future<bool> _sendCopies(
    _EscJob job, {
    int copies = 1,
    Function(String)? onStatus,
  }) async {
    final wait = estimatedPrintTime(job.rasterLines);
    final offsets = sendOffsets([for (final p in job.parts) p.lines]);
    for (var c = 1; c <= copies; c++) {
      onStatus?.call(
        copies > 1 ? 'Mencetak rangkap $c dari $copies...' : 'Mencetak...',
      );
      final clock = Stopwatch()..start();
      var ok = true;
      for (var i = 0; i < job.parts.length && ok; i++) {
        final due = offsets[i] - clock.elapsed;
        if (due > Duration.zero) await Future.delayed(due);
        ok = await PrintBluetoothThermal.writeBytes(job.parts[i].bytes);
      }
      debugPrint(
        '🖨️ Rangkap $c/$copies: ${job.byteLength} bytes, '
        '${job.parts.length} bagian, ${job.rasterLines} baris, '
        'kirim ${clock.elapsedMilliseconds} ms, tunggu '
        '${wait.inMilliseconds} ms → $ok',
      );
      if (!ok) return false;
      // Tunggu juga setelah rangkap terakhir: job berikutnya diawali
      // disconnect, jangan sampai memotong data yang belum tercetak.
      await Future.delayed(wait);
    }
    return true;
  }

  // =============== URL BUILDER =================

  Uri buildPdfUri({
    required String reportName,
    required Map<String, String> query,
    String? system,
  }) {
    final u = Uri.parse(
      '$baseUrl/api/crystalreport/${system ?? defaultSystem}/export-pdf',
    );
    return u.replace(queryParameters: {'reportName': reportName, ...query});
  }

  // =============== PRINTER PREFERENCE =================

  /// Simpan printer yang dipilih ke SharedPreferences
  static Future<void> savePrinter({
    required String mac,
    required String name,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPrinterMac, mac);
    await prefs.setString(_kPrinterName, name);
    debugPrint('💾 Printer tersimpan: $name ($mac)');
  }

  /// Ambil printer tersimpan. Null jika belum pernah pilih.
  static Future<({String mac, String name})?> loadSavedPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    final mac = prefs.getString(_kPrinterMac);
    final name = prefs.getString(_kPrinterName);
    if (mac == null || mac.isEmpty) return null;
    return (mac: mac, name: name ?? mac);
  }

  /// Hapus printer tersimpan
  static Future<void> clearSavedPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPrinterMac);
    await prefs.remove(_kPrinterName);
  }

  // =============== PERMISSIONS =================

  /// Request runtime Bluetooth permissions yang diperlukan.
  /// - Android 12+ (API 31+): BLUETOOTH_CONNECT + BLUETOOTH_SCAN
  /// - Android 11 ke bawah  : BLUETOOTH (legacy, biasanya auto-granted)
  ///
  /// Returns true jika semua permission granted, false jika ada yang ditolak.
  static Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return true;

    // Android 12+ butuh runtime request untuk BLUETOOTH_CONNECT & BLUETOOTH_SCAN
    final statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();

    final connectGranted =
        statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    final scanGranted = statuses[Permission.bluetoothScan]?.isGranted ?? false;

    debugPrint(
      '🔐 BT permissions — CONNECT: $connectGranted, SCAN: $scanGranted',
    );

    if (!connectGranted || !scanGranted) {
      debugPrint(
        '⚠️ BT permission ditolak. Buka Settings > Izin Aplikasi > Perangkat Terdekat.',
      );
      return false;
    }
    return true;
  }

  // =============== DEVICE LISTING =================

  /// Ambil daftar Bluetooth device yang sudah di-pair di sistem Android.
  /// User harus pair printer dulu di Settings > Bluetooth Android.
  /// Akan otomatis request permission jika belum diberikan.
  static Future<List<BluetoothInfo>> getPairedDevices() async {
    try {
      final granted = await ensurePermissions();
      if (!granted) {
        debugPrint('❌ getPairedDevices: BT permission tidak diberikan');
        return [];
      }

      final devices = await PrintBluetoothThermal.pairedBluetooths;
      debugPrint('🔵 Paired BT devices: ${devices.length}');
      for (final d in devices) {
        debugPrint('  • ${d.name} [${d.macAdress}]');
      }
      return devices;
    } catch (e) {
      debugPrint('❌ Error getting paired devices: $e');
      return [];
    }
  }

  // =============== MAIN PRINT FUNCTION =================

  /// Print label langsung ke thermal printer via Bluetooth.
  ///
  /// [reportName] nama report Crystal Report, mis. 'CrLabelBarangJadi'
  /// [query]      parameter query, mis. {'NoBJ': '...'}
  /// [mac]        MAC address printer Bluetooth
  /// [onStatus]   callback status update untuk UI
  /// [onError]    callback error untuk UI
  ///
  /// Returns true jika berhasil, false jika gagal.
  /// Print langsung dari URL (tidak melalui Crystal Report URL builder)
  Future<bool> printLabelFromUrl({
    required Uri url,
    required String mac,
    Function(String)? onStatus,
    Function(String)? onError,
  }) async {
    try {
      final granted = await ensurePermissions();
      if (!granted) {
        onError?.call(
          'Permission Bluetooth ditolak.\n'
          'Buka Settings > Izin Aplikasi > lalu aktifkan "Perangkat Terdekat".',
        );
        return false;
      }

      onStatus?.call('Mengunduh PDF dari server...');
      final token = await TokenStorage.getToken();
      final client = httpClient ?? http.Client();
      final resp = await client
          .get(
            url,
            headers: {
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        throw Exception('HTTP ${resp.statusCode} — tidak ada data PDF.');
      }
      final pdfBytes = resp.bodyBytes;
      debugPrint('📄 PDF: ${pdfBytes.length} bytes');

      onStatus?.call('Memproses PDF...');
      final job = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${job.byteLength}, baris: ${job.rasterLines}');

      onStatus?.call('Mengecek Bluetooth...');
      final btOn = await PrintBluetoothThermal.bluetoothEnabled;
      if (!btOn) {
        onError?.call(
          'Bluetooth tidak aktif. Aktifkan Bluetooth lalu coba lagi.',
        );
        return false;
      }

      debugPrint('🔄 Disconnect sesi BT sebelumnya (unconditional)...');
      await PrintBluetoothThermal.disconnect;
      await Future.delayed(const Duration(milliseconds: 2500));

      onStatus?.call('Menghubungkan ke printer...');
      bool connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: mac,
      );
      if (!connected) {
        debugPrint('⚠️ Connect pertama gagal, coba lagi setelah 2s...');
        await Future.delayed(const Duration(milliseconds: 2000));
        connected = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }
      if (!connected) {
        onError?.call(
          'Gagal terhubung ke printer.\n'
          'Pastikan:\n'
          '• Bluetooth aktif\n'
          '• Printer menyala & dalam jangkauan\n'
          '• Printer sudah di-pair di Settings Android\n'
          '• MAC: $mac',
        );
        return false;
      }

      final ok = await _sendCopies(job, onStatus: onStatus);

      if (ok) {
        onStatus?.call('✅ Berhasil dicetak!');
        return true;
      } else {
        onError?.call('Gagal mengirim data ke printer.');
        return false;
      }
    } catch (e) {
      onError?.call('Error: $e');
      return false;
    }
  }

  /// Print langsung dari PDF bytes yang sudah tersedia di memori (mis. hasil
  /// generate lokal dengan `package:pdf`, tanpa endpoint backend). Sama
  /// dengan [printLabelFromUrl] tapi melewati langkah download.
  ///
  /// [copies] = jumlah rangkap: PDF di-raster sekali, lalu data ESC/POS
  /// dikirim [copies] kali dalam satu koneksi.
  Future<bool> printBytes({
    required Uint8List pdfBytes,
    required String mac,
    Function(String)? onStatus,
    Function(String)? onError,
    int copies = 1,
  }) async {
    final n = copies < 1 ? 1 : copies;
    try {
      final granted = await ensurePermissions();
      if (!granted) {
        onError?.call(
          'Permission Bluetooth ditolak.\n'
          'Buka Settings > Izin Aplikasi > lalu aktifkan "Perangkat Terdekat".',
        );
        return false;
      }

      onStatus?.call('Memproses PDF...');
      final job = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${job.byteLength}, baris: ${job.rasterLines}');

      onStatus?.call('Mengecek Bluetooth...');
      final btOn = await PrintBluetoothThermal.bluetoothEnabled;
      if (!btOn) {
        onError?.call(
          'Bluetooth tidak aktif. Aktifkan Bluetooth lalu coba lagi.',
        );
        return false;
      }

      debugPrint('🔄 Disconnect sesi BT sebelumnya (unconditional)...');
      await PrintBluetoothThermal.disconnect;
      await Future.delayed(const Duration(milliseconds: 2500));

      onStatus?.call('Menghubungkan ke printer...');
      bool connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: mac,
      );
      if (!connected) {
        debugPrint('⚠️ Connect pertama gagal, coba lagi setelah 2s...');
        await Future.delayed(const Duration(milliseconds: 2000));
        connected = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }
      if (!connected) {
        onError?.call(
          'Gagal terhubung ke printer.\n'
          'Pastikan:\n'
          '• Bluetooth aktif\n'
          '• Printer menyala & dalam jangkauan\n'
          '• Printer sudah di-pair di Settings Android\n'
          '• MAC: $mac',
        );
        return false;
      }

      final ok = await _sendCopies(job, copies: n, onStatus: onStatus);

      if (ok) {
        onStatus?.call('✅ Berhasil dicetak!');
        return true;
      } else {
        onError?.call('Gagal mengirim data ke printer.');
        return false;
      }
    } catch (e) {
      onError?.call('Error: $e');
      return false;
    }
  }

  Future<bool> printLabel({
    required String reportName,
    required Map<String, String> query,
    required String mac,
    String? system,
    Function(String)? onStatus,
    Function(String)? onError,
  }) async {
    try {
      // Step 0: Pastikan permission BT sudah diberikan
      final granted = await ensurePermissions();
      if (!granted) {
        onError?.call(
          'Permission Bluetooth ditolak.\n'
          'Buka Settings > Izin Aplikasi > lalu aktifkan "Perangkat Terdekat".',
        );
        return false;
      }

      // Step 1: Download PDF
      onStatus?.call('Mengunduh PDF dari server...');
      final url = buildPdfUri(
        reportName: reportName,
        query: query,
        system: system,
      );
      final pdfBytes = await _downloadPdf(url);
      debugPrint('📄 PDF: ${pdfBytes.length} bytes');

      // Step 2: Rasterize PDF → PNG images
      onStatus?.call('Memproses PDF...');
      final job = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${job.byteLength}, baris: ${job.rasterLines}');

      // Step 3: Pastikan BT aktif di sistem
      onStatus?.call('Mengecek Bluetooth...');
      final btOn = await PrintBluetoothThermal.bluetoothEnabled;
      if (!btOn) {
        onError?.call(
          'Bluetooth tidak aktif. Aktifkan Bluetooth lalu coba lagi.',
        );
        return false;
      }

      // Selalu putuskan sesi lama sebelum connect baru.
      // Alasan: connectionStatus bisa return false tapi socket di Android masih
      // dalam state CONNECTED (mSocketState: CONNECTED), sehingga connect() baru
      // langsung gagal dengan "read failed, socket might closed or timeout".
      // Dengan selalu disconnect + delay 1500ms, socket Android punya waktu
      // untuk benar-benar melepas koneksi sebelum kita reconnect.
      debugPrint('🔄 Disconnect sesi BT sebelumnya (unconditional)...');
      await PrintBluetoothThermal.disconnect;
      await Future.delayed(const Duration(milliseconds: 1500));

      // Step 4: Connect ke printer (dengan 1 kali retry jika gagal)
      onStatus?.call('Menghubungkan ke printer...');
      bool connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: mac,
      );
      if (!connected) {
        debugPrint('⚠️ Connect pertama gagal, coba lagi setelah 1.2s...');
        await Future.delayed(const Duration(milliseconds: 1200));
        connected = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }
      if (!connected) {
        onError?.call(
          'Gagal terhubung ke printer.\n'
          'Pastikan:\n'
          '• Bluetooth aktif\n'
          '• Printer menyala & dalam jangkauan\n'
          '• Printer sudah di-pair di Settings Android\n'
          '• MAC: $mac',
        );
        return false;
      }
      debugPrint('✅ Connected to printer: $mac');

      // Step 5: Kirim ESC/POS bytes (lihat _sendCopies)
      final ok = await _sendCopies(job, onStatus: onStatus);

      if (ok) {
        onStatus?.call('✅ Berhasil dicetak!');
        return true;
      } else {
        onError?.call('Gagal mengirim data ke printer.');
        return false;
      }
    } catch (e) {
      debugPrint('❌ BtPrintService error: $e');
      onError?.call('Error: ${e.toString()}');
      return false;
    }
  }

  // =============== INTERNALS =================

  Future<Uint8List> _downloadPdf(Uri url) async {
    final client = httpClient ?? http.Client();
    final headers = <String, String>{};
    if (getAuthHeader != null) headers.addAll(getAuthHeader!());

    final resp = await client
        .get(url, headers: headers)
        .timeout(const Duration(seconds: 30));

    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
      throw Exception('HTTP ${resp.statusCode} — tidak ada data PDF.');
    }
    return resp.bodyBytes;
  }

  /// Convert PDF bytes → ESC/POS byte list siap kirim ke thermal printer.
  ///
  /// Proses:
  /// 1. Raster PDF ke PNG pada 406 DPI (2× resolusi fisik 203 DPI)
  /// 2. Flatten alpha-transparan → background putih (hindari background hitam)
  /// 3. Grayscale
  /// 4. Auto-trim whitespace kosong di bagian bawah gambar
  /// 5. Resize ke 576px dengan cubic interpolation
  /// 6. Floyd-Steinberg dithering → watermark/grayscale terpreservasi sebagai halftone dots
  /// 7. imageRaster dengan high density horizontal + vertical
  ///
  /// Mengembalikan juga total baris dot raster, dasar perkiraan waktu cetak
  /// ([estimatedPrintTime]) supaya rangkap/label berikutnya tidak menyusul
  /// sebelum yang ini selesai tercetak.
  Future<_EscJob> _pdfToEscPos(Uint8List pdfBytes) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(PaperSize.mm80, profile);
    // ESC @ di awal: buang sisa state/data rusak dari job sebelumnya.
    final parts = <_EscPart>[_EscPart(generator.reset(), 0)];

    // 203 DPI = resolusi fisik printer thermal 80mm (576 dot/line).
    final pages = Printing.raster(pdfBytes, dpi: 203);
    await for (final page in pages) {
      final pngBytes = await page.toPng();

      // Image processing (grayscale + trim + resize + dither) dijalankan di
      // background isolate lewat helper bersama [LabelRaster] agar UI tidak
      // freeze. Lebar 576 dot = printable area thermal 80mm @203dpi.
      final result = await Isolate.run(
        () => LabelRaster.processPage(pngBytes, targetWidth: 576),
      );
      if (result == null) continue;

      final processed = LabelRaster.toImage(result);
      debugPrint('✂️ Page processed: ${result.height}px high');

      // Satu perintah `GS v 0` per pita (lihat [rasterBandHeight]).
      for (final band in rasterBands(_blankRows(processed))) {
        final slice = img.copyCrop(
          processed,
          x: 0,
          y: band.start,
          width: processed.width,
          height: band.height,
        );
        parts.add(
          _EscPart(
            generator.imageRaster(
              slice,
              highDensityHorizontal: true,
              highDensityVertical: true,
            ),
            band.height,
          ),
        );
      }
    }

    // feed(1) — satu baris kecil sebelum cut agar pisau tidak terlalu mepet
    parts.add(_EscPart([...generator.feed(1), ...generator.cut()], 0));

    return _EscJob(parts);
  }
}

/// Satu bagian kiriman ESC/POS: perintah utuh + jumlah baris dot raster-nya.
class _EscPart {
  const _EscPart(this.bytes, this.lines);
  final List<int> bytes;
  final int lines;
}

/// Data ESC/POS satu label, terbagi per pita raster.
class _EscJob {
  const _EscJob(this.parts);
  final List<_EscPart> parts;
  int get rasterLines => parts.fold(0, (s, p) => s + p.lines);
  int get byteLength => parts.fold(0, (s, p) => s + p.bytes.length);
}
