// lib/features/gilingan/model/reject_header_model.dart

class GilinganOutputItem {
  final String noGilingan;
  final int hasBeenPrinted;

  const GilinganOutputItem({
    required this.noGilingan,
    required this.hasBeenPrinted,
  });

  bool get isPrinted => hasBeenPrinted > 0;

  factory GilinganOutputItem.fromJson(Map<String, dynamic> json) {
    return GilinganOutputItem(
      noGilingan: (json['NoGilingan'] ?? '').toString(),
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
    );
  }
}

class GilinganHeader {
  // Core
  final String noGilingan;     // NoGilingan
  final String dateCreate;     // DateCreate (ISO/string dari API)
  final int idGilingan;        // IdGilingan
  final String? namaGilingan;  // NamaGilingan (join MstGilingan)
  final String? blok;          // Blok
  final String? kodeLokasi; // KodeLokasi (MstLokasi.KodeLokasi); null di backend lama

  /// Teks lokasi untuk tampilan: KodeLokasi (MstLokasi.KodeLokasi)
  /// bila terisi, selain itu gabungan Blok+IdLokasi, atau '-' bila
  /// keduanya kosong. Blok/IdLokasi tetap dipertahankan sebagai kunci.
  String get lokasiDisplay {
    final kode = (kodeLokasi ?? '').trim();
    if (kode.isNotEmpty) return kode;
    final blokText = (blok ?? '').trim();
    final idText = (idLokasi ?? '').toString().trim();
    if (blokText.isEmpty && idText.isEmpty) return '-';
    return '$blokText$idText';
  }
  final String? idLokasi;      // IdLokasi (stringified)
  final double? berat;         // Berat (sudah dikurangi partial sesuai service)
  final int idStatus;          // IdStatus (0 / 1)
  final int isPartial;         // IsPartial (0 / 1)
  final String statusText;     // PASS/HOLD

  // Join ke produksi
  final String? gilinganNoProduksi; // dari GilinganProduksiOutput.NoProduksi
  final String? gilinganNamaMesin;  // dari MstMesin.NamaMesin via GilinganProduksi_h
  final String? noBongkarSusun;     // dari BongkarSusunOutputGilingan.NoBongkarSusun

  final int hasBeenPrinted;
  final bool used;

  bool get isPrinted => hasBeenPrinted > 0;

  const GilinganHeader({
    required this.noGilingan,
    required this.dateCreate,
    required this.idGilingan,
    this.namaGilingan,
    this.blok,
    this.kodeLokasi,
    this.idLokasi,
    this.berat,
    required this.idStatus,
    required this.isPartial,
    this.statusText = '',
    this.gilinganNoProduksi,
    this.gilinganNamaMesin,
    this.noBongkarSusun,
    this.hasBeenPrinted = 0,
    this.used = false,
  });

  // Convenience getters (optional, buat dipakai UI)
  bool get isPartialBool => isPartial == 1;
  bool get isPass => idStatus == 1;

  String? get refNoProduksi => gilinganNoProduksi;
  String? get refNamaMesin  => gilinganNamaMesin;

  factory GilinganHeader.fromJson(Map<String, dynamic> json) {
    double? _toDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int _toInt(dynamic v) {
      if (v == null) return 0;

      // 👉 handle boolean dari API: true/false
      if (v is bool) {
        return v ? 1 : 0;
      }

      if (v is num) return v.toInt();

      if (v is String) {
        final lower = v.toLowerCase();
        if (lower == 'true') return 1;
        if (lower == 'false') return 0;
        return int.tryParse(v) ?? 0;
      }

      return 0;
    }

    return GilinganHeader(
      noGilingan: json['NoGilingan'] ?? '',
      dateCreate: json['DateCreate'] ?? '',
      idGilingan: _toInt(json['IdGilingan']),
      namaGilingan: json['NamaGilingan'],
      blok: json['Blok'],
      kodeLokasi: (json['KodeLokasi'] ?? json['kodeLokasi'])?.toString(),
      idLokasi: json['IdLokasi']?.toString(),
      berat: _toDouble(json['Berat']),
      idStatus: _toInt(json['IdStatus']),
      isPartial: _toInt(json['IsPartial']),
      statusText: (json['StatusText'] ?? '').toString(),

      gilinganNoProduksi: json['GilinganNoProduksi'],
      gilinganNamaMesin: json['GilinganNamaMesin'],
      noBongkarSusun: json['NoBongkarSusun'],
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
      used: json['Used'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'NoGilingan': noGilingan,
    'DateCreate': dateCreate,
    'IdGilingan': idGilingan,
    'NamaGilingan': namaGilingan,
    'Blok': blok,
    'KodeLokasi': kodeLokasi,
    'IdLokasi': idLokasi,
    'Berat': berat,
    'IdStatus': idStatus,
    'IsPartial': isPartial,
    'StatusText': statusText,
    'GilinganNoProduksi': gilinganNoProduksi,
    'GilinganNamaMesin': gilinganNamaMesin,
    'NoBongkarSusun': noBongkarSusun,
    'HasBeenPrinted': hasBeenPrinted,
    'Used': used,
  };

  GilinganHeader copyWith({
    String? noGilingan,
    String? dateCreate,
    int? idGilingan,
    String? namaGilingan,
    String? blok,
    String? kodeLokasi,
    String? idLokasi,
    double? berat,
    int? idStatus,
    int? isPartial,
    String? statusText,
    String? gilinganNoProduksi,
    String? gilinganNamaMesin,
    String? noBongkarSusun,
    int? hasBeenPrinted,
    bool? used,
  }) {
    return GilinganHeader(
      noGilingan: noGilingan ?? this.noGilingan,
      dateCreate: dateCreate ?? this.dateCreate,
      idGilingan: idGilingan ?? this.idGilingan,
      namaGilingan: namaGilingan ?? this.namaGilingan,
      blok: blok ?? this.blok,
      kodeLokasi: kodeLokasi ?? this.kodeLokasi,
      idLokasi: idLokasi ?? this.idLokasi,
      berat: berat ?? this.berat,
      idStatus: idStatus ?? this.idStatus,
      isPartial: isPartial ?? this.isPartial,
      statusText: statusText ?? this.statusText,
      gilinganNoProduksi: gilinganNoProduksi ?? this.gilinganNoProduksi,
      gilinganNamaMesin: gilinganNamaMesin ?? this.gilinganNamaMesin,
      noBongkarSusun: noBongkarSusun ?? this.noBongkarSusun,
      hasBeenPrinted: hasBeenPrinted ?? this.hasBeenPrinted,
      used: used ?? this.used,
    );
  }
}
