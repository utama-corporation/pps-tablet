import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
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

  // =============== PENGIRIMAN BERTAHAP =================
  //
  // Satu label ESC/POS ±70 KB. Dulu dikirim sekaligus (dan rangkap kedua
  // langsung menyusul) — printer Bluetooth ber-buffer kecil membuang byte,
  // salah menghitung panjang `GS v 0`, lalu mencetak sisa gambar sebagai
  // teks acak. Sekarang: gambar dipotong per pita, dikirim per potongan
  // dengan jeda (≈ kecepatan cetak), dan ada jeda antar rangkap / sebelum
  // koneksi diputus job berikutnya.

  /// Tinggi pita raster per perintah `GS v 0` (baris dot).
  static const rasterBandHeight = 128;

  /// Ukuran potongan per `writeBytes` dan jeda di antaranya (≈ 25 KB/s).
  static const sendChunkSize = 1024;
  static const sendChunkDelay = Duration(milliseconds: 40);

  /// Jeda setelah satu rangkap terkirim, sebelum rangkap berikutnya.
  static const betweenCopiesDelay = Duration(milliseconds: 1500);

  /// Jeda setelah job selesai dikirim, supaya buffer printer habis tercetak
  /// sebelum job berikutnya memutus koneksi (disconnect di awal job).
  static const drainDelay = Duration(milliseconds: 1000);

  /// Pembagian tinggi gambar menjadi pita ≤ [rasterBandHeight] baris.
  @visibleForTesting
  static List<({int start, int height})> rasterBands(
    int imageHeight, {
    int bandHeight = rasterBandHeight,
  }) => [
    for (var y = 0; y < imageHeight; y += bandHeight)
      (
        start: y,
        height: imageHeight - y < bandHeight ? imageHeight - y : bandHeight,
      ),
  ];

  /// Potong [bytes] menjadi bagian ≤ [size] byte (urutan tetap).
  @visibleForTesting
  static List<List<int>> chunks(List<int> bytes, {int size = sendChunkSize}) => [
    for (var i = 0; i < bytes.length; i += size)
      bytes.sublist(i, i + size > bytes.length ? bytes.length : i + size),
  ];

  /// Kirim [escBytes] sebanyak [copies] kali secara bertahap, lalu tunggu
  /// buffer printer terkuras. Return false bila salah satu potongan gagal.
  Future<bool> _sendPaced(
    List<int> escBytes, {
    int copies = 1,
    Function(String)? onStatus,
  }) async {
    final parts = chunks(escBytes);
    for (var c = 1; c <= copies; c++) {
      onStatus?.call(
        copies > 1 ? 'Mencetak rangkap $c dari $copies...' : 'Mencetak...',
      );
      for (final part in parts) {
        final ok = await PrintBluetoothThermal.writeBytes(part);
        if (!ok) {
          debugPrint('🖨️ writeBytes gagal (rangkap $c/$copies)');
          return false;
        }
        await Future.delayed(sendChunkDelay);
      }
      debugPrint(
        '🖨️ Rangkap $c/$copies terkirim: ${escBytes.length} bytes, '
        '${parts.length} potongan',
      );
      if (c < copies) await Future.delayed(betweenCopiesDelay);
    }
    await Future.delayed(drainDelay);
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
      final escBytes = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${escBytes.length}');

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

      final ok = await _sendPaced(escBytes, onStatus: onStatus);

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
      final escBytes = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${escBytes.length}');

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

      final ok = await _sendPaced(escBytes, copies: n, onStatus: onStatus);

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
      final escBytes = await _pdfToEscPos(pdfBytes);
      debugPrint('🖨️ ESC/POS bytes: ${escBytes.length}');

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

      // Step 5: Kirim ESC/POS bytes (bertahap, lihat _sendPaced)
      final ok = await _sendPaced(escBytes, onStatus: onStatus);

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
  /// Gambar dikirim per PITA ([rasterBandHeight] baris per perintah
  /// `GS v 0`), bukan satu perintah raksasa (~70 KB per label). Printer
  /// dengan buffer kecil yang kehilangan beberapa byte hanya merusak satu
  /// pita, tidak "tersesat" lalu mencetak sisa data gambar sebagai teks acak.
  Future<List<int>> _pdfToEscPos(Uint8List pdfBytes) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(PaperSize.mm80, profile);
    // ESC @ di awal: buang sisa state/data rusak dari job sebelumnya.
    final List<int> bytes = [...generator.reset()];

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

      for (final band in rasterBands(processed.height)) {
        bytes.addAll(
          generator.imageRaster(
            img.copyCrop(
              processed,
              x: 0,
              y: band.start,
              width: processed.width,
              height: band.height,
            ),
            highDensityHorizontal: true,
            highDensityVertical: true,
          ),
        );
      }
    }

    // feed(1) — satu baris kecil sebelum cut agar pisau tidak terlalu mepet
    bytes.addAll(generator.feed(1));
    bytes.addAll(generator.cut());

    return bytes;
  }
}
