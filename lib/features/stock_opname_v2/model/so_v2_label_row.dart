import '../utils/so_v2_number_format.dart';

/// Baris label pada 1 jenis stock opname.
///
/// Nama field mentah berbeda-beda per kategori (NoBroker, NoWashing,
/// NoBahanBaku+NoPallet, dst). Field pertama tiap object JSON selalu
/// "NoSO" (nomor stock opname, sama untuk semua baris, redundant untuk
/// ditampilkan) — field nomor label utama adalah field pertama SETELAH
/// NoSO, jadi ditangani generik lewat [raw] tanpa model bertipe per
/// kategori.
class SoV2LabelRow {
  final String primaryKey;
  final String primaryValue;
  final bool isScanned;

  /// True kalau label ini discan di lokasi yang berbeda dari lokasi acuan
  /// sistem (Blok/IdLokasi) — lihat [scannedBlok]/[scannedLocationId] untuk
  /// lokasi aktual hasil scan.
  final bool isLocationMismatch;
  final String? scannedBlok;
  final int? scannedLocationId;

  /// KodeLokasi (MstLokasi.KodeLokasi) dari lokasi hasil scan; null pada
  /// backend lama.
  final String? scannedKodeLokasi;

  /// Username pelaku scan hasil ini (audit trail perpindahan/scan).
  /// Diisi dari respons REST bila backend mengirimnya, atau dari event
  /// realtime `stock_opname_hasil_inserted` (scannedByUsername).
  final String? scannedByUsername;

  /// Username pelaku penghapusan hasil scan terakhir baris ini (setelah
  /// scan dihapus, mis. perbaikan mismatch) — untuk jejak audit di UI.
  final String? deletedByUsername;

  /// Waktu scan (DateTimeScan) sebagai teks ISO dari backend, bila dikirim.
  final String? scannedAt;

  /// Sumber input hasil scan: 'manual' (ketikan) atau 'scan' (kamera).
  final String? inputSource;

  final Map<String, dynamic> raw;

  /// Teks lokasi hasil scan: KodeLokasi bila ada, selain itu Blok+IdLokasi.
  String get scannedDisplay {
    final kode = (scannedKodeLokasi ?? '').trim();
    if (kode.isNotEmpty) return kode;
    if (scannedBlok == null || scannedLocationId == null) return 'lain';
    return '$scannedBlok$scannedLocationId';
  }

  static const _excludedKeys = {
    'NoSO',
    'isScanned',
    'IdJenisPlastik',
    'IdLokasi',
    'Blok',
    'KodeLokasi',
    'IdBonggolan',
    'ScannedBlok',
    'ScannedIdLokasi',
    'ScannedKodeLokasi',
    'ScannedByUsername',
    'scannedByUsername',
    'ScannedBy',
    'scannedBy',
    'DeletedByUsername',
    'deletedByUsername',
    'DeletedBy',
    'ScannedAt',
    'scannedAt',
    'DateTimeScan',
    'InputSource',
    'inputSource',
    'isLocationMismatch',
  };

  SoV2LabelRow({
    required this.primaryKey,
    required this.primaryValue,
    required this.isScanned,
    this.isLocationMismatch = false,
    this.scannedBlok,
    this.scannedLocationId,
    this.scannedKodeLokasi,
    this.scannedByUsername,
    this.deletedByUsername,
    this.scannedAt,
    this.inputSource,
    required this.raw,
  });

  factory SoV2LabelRow.fromJson(Map<String, dynamic> json) {
    final scannedValue = json['isScanned'];
    final isScanned = scannedValue == 1 || scannedValue == true;
    final mismatchValue = json['isLocationMismatch'];
    final isLocationMismatch = mismatchValue == 1 || mismatchValue == true;
    final scannedBlok = json['ScannedBlok']?.toString();
    final scannedLocationIdRaw = json['ScannedIdLokasi'];
    final scannedLocationId = scannedLocationIdRaw is num
        ? scannedLocationIdRaw.toInt()
        : int.tryParse('$scannedLocationIdRaw');
    final scannedKodeRaw = json['ScannedKodeLokasi']?.toString().trim() ?? '';
    final scannedKodeLokasi = scannedKodeRaw.isEmpty ? null : scannedKodeRaw;

    String? firstUserOf(List<String> keys) {
      for (final key in keys) {
        final v = json[key]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final scannedByUsername = firstUserOf(const [
      'ScannedByUsername',
      'scannedByUsername',
      'ScannedBy',
      'scannedBy',
    ]);
    final deletedByUsername = firstUserOf(const [
      'DeletedByUsername',
      'deletedByUsername',
      'DeletedBy',
    ]);
    final scannedAt = firstUserOf(const [
      'ScannedAt',
      'scannedAt',
      'DateTimeScan',
    ]);
    final inputSource = firstUserOf(const ['InputSource', 'inputSource']);

    // Kategori bahan baku punya NoBahanBaku dan NoPallet sebagai field
    // terpisah, tapi label fisiknya adalah gabungan keduanya.
    if (json.containsKey('NoBahanBaku') && json.containsKey('NoPallet')) {
      final noBahanBaku = json['NoBahanBaku']?.toString() ?? '';
      final noPallet = json['NoPallet']?.toString() ?? '';
      return SoV2LabelRow(
        primaryKey: 'NoBahanBaku',
        primaryValue: '$noBahanBaku-$noPallet',
        isScanned: isScanned,
        isLocationMismatch: isLocationMismatch,
        scannedBlok: scannedBlok,
        scannedLocationId: scannedLocationId,
        scannedKodeLokasi: scannedKodeLokasi,
        scannedByUsername: scannedByUsername,
        deletedByUsername: deletedByUsername,
        scannedAt: scannedAt,
        inputSource: inputSource,
        raw: json,
      );
    }

    final entry = json.entries.firstWhere(
      (e) => !_excludedKeys.contains(e.key),
      orElse: () => json.entries.first,
    );
    return SoV2LabelRow(
      primaryKey: entry.key,
      primaryValue: entry.value?.toString() ?? '',
      isScanned: isScanned,
      isLocationMismatch: isLocationMismatch,
      scannedBlok: scannedBlok,
      scannedLocationId: scannedLocationId,
      scannedKodeLokasi: scannedKodeLokasi,
      scannedByUsername: scannedByUsername,
      deletedByUsername: deletedByUsername,
      scannedAt: scannedAt,
      inputSource: inputSource,
      raw: json,
    );
  }

  /// Entries selain field judul (primaryKey) dan field yang dikecualikan
  /// (NoSO, isScanned), untuk ditampilkan sebagai info tambahan.
  Iterable<MapEntry<String, dynamic>> get secondaryEntries => raw.entries.where(
    (e) =>
        e.key != primaryKey &&
        !_excludedKeys.contains(e.key) &&
        !(primaryKey == 'NoBahanBaku' && e.key == 'NoPallet'),
  );

  static const _weightKeyHints = ['berat'];
  static const _countKeyHints = ['jmlh', 'pcs', 'qty'];

  /// Nilai berat atau jumlah pcs/sak untuk ditampilkan di sisi kanan baris,
  /// mis. "225 kg" atau "14 pcs". Mencari field yang namanya mengandung
  /// "Berat" (prioritas, satuan [weightUnit], default kg — beberapa
  /// kategori seperti furniturewip memakai UOM pcs meski nama field-nya
  /// tetap "Berat") lalu field "Jmlh"/"Pcs"/"Qty" (satuan pcs). Null kalau
  /// tidak ada field yang cocok.
  String? weightOrCountDisplay({String weightUnit = 'kg'}) {
    for (final e in secondaryEntries) {
      if (e.value == null) continue;
      final key = e.key.toLowerCase();
      if (_weightKeyHints.any(key.contains)) {
        return '${_formatValue(e.value)} $weightUnit';
      }
    }
    for (final e in secondaryEntries) {
      if (e.value == null) continue;
      final key = e.key.toLowerCase();
      if (_countKeyHints.any(key.contains)) {
        return '${_formatValue(e.value)} pcs';
      }
    }
    return null;
  }

  static String _formatValue(dynamic value) =>
      value is num ? soV2FormatQty(value) : value.toString();

  SoV2LabelRow markScanned({
    bool isLocationMismatch = false,
    String? scannedBlok,
    int? scannedLocationId,
    String? scannedKodeLokasi,
    String? scannedByUsername,
    String? scannedAt,
    String? inputSource,
  }) {
    if (isScanned) return this;
    return SoV2LabelRow(
      primaryKey: primaryKey,
      primaryValue: primaryValue,
      isScanned: true,
      isLocationMismatch: isLocationMismatch,
      scannedBlok: scannedBlok,
      scannedLocationId: scannedLocationId,
      scannedKodeLokasi: scannedKodeLokasi,
      scannedByUsername: scannedByUsername,
      scannedAt: scannedAt,
      inputSource: inputSource,
      raw: raw,
    );
  }

  /// Kebalikan dari [markScanned] — dipakai setelah hasil scan dihapus
  /// (mis. untuk perbaiki label yang salah lokasi lalu discan ulang).
  /// [deletedByUsername] disimpan sebagai jejak audit penghapusan.
  SoV2LabelRow unmarkScanned({String? deletedByUsername}) {
    if (!isScanned) return this;
    return SoV2LabelRow(
      primaryKey: primaryKey,
      primaryValue: primaryValue,
      isScanned: false,
      deletedByUsername: deletedByUsername,
      raw: raw,
    );
  }
}
