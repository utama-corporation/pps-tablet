// lib/features/bonggolan/model/reject_header_model.dart

class BonggolanOutputItem {
  final String noBonggolan;
  final int hasBeenPrinted;

  const BonggolanOutputItem({
    required this.noBonggolan,
    required this.hasBeenPrinted,
  });

  bool get isPrinted => hasBeenPrinted > 0;

  factory BonggolanOutputItem.fromJson(Map<String, dynamic> json) {
    return BonggolanOutputItem(
      noBonggolan: (json['NoBonggolan'] ?? '').toString(),
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
    );
  }
}

class BonggolanHeader {
  // Core
  final String noBonggolan; // NoBonggolan
  final String dateCreate; // DateCreate (string/ISO from API)
  final int idBonggolan; // IdBonggolan
  final String? namaBonggolan; // NamaBonggolan (join MstBonggolan)
  final int? idWarehouse; // IdWarehouse
  final String? namaWarehouse; // NamaWarehouse (join)
  final String? blok; // Blok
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
  final String? idLokasi; // IdLokasi (stringified)
  final double? berat; // Berat
  final String statusText; // PASS/HOLD

  // Outputs (Broker)
  final String? brokerNoProduksi; // BrokerNoProduksi
  final String? brokerNamaMesin; // BrokerNamaMesin

  // Outputs (Inject)
  final String? injectNoProduksi; // InjectNoProduksi
  final String? injectNamaMesin; // InjectNamaMesin

  // Bongkar Susun
  final String? noBongkarSusun; // NoBongkarSusun

  final int hasBeenPrinted;
  final bool used;

  bool get isPrinted => hasBeenPrinted > 0;

  const BonggolanHeader({
    required this.noBonggolan,
    required this.dateCreate,
    required this.idBonggolan,
    this.namaBonggolan,
    required this.idWarehouse,
    this.namaWarehouse,
    this.blok,
    this.kodeLokasi,
    this.idLokasi,
    this.berat,
    this.statusText = '',
    this.brokerNoProduksi,
    this.brokerNamaMesin,
    this.injectNoProduksi,
    this.injectNamaMesin,
    this.noBongkarSusun,
    this.hasBeenPrinted = 0,
    this.used = false,
  });

  // Convenience: prefer Inject* then fallback to Broker*
  String? get refNoProduksi =>
      (injectNoProduksi != null && injectNoProduksi!.isNotEmpty)
      ? injectNoProduksi
      : (brokerNoProduksi != null && brokerNoProduksi!.isNotEmpty)
      ? brokerNoProduksi
      : null;

  String? get refNamaMesin =>
      (injectNamaMesin != null && injectNamaMesin!.isNotEmpty)
      ? injectNamaMesin
      : (brokerNamaMesin != null && brokerNamaMesin!.isNotEmpty)
      ? brokerNamaMesin
      : null;

  factory BonggolanHeader.fromJson(Map<String, dynamic> json) {
    double? _toDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int _toInt(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? 0;
      return 0;
    }

    return BonggolanHeader(
      noBonggolan: json['NoBonggolan'] ?? '',
      dateCreate: json['DateCreate'] ?? '',
      idBonggolan: _toInt(json['IdBonggolan']),
      namaBonggolan: json['NamaBonggolan'],
      idWarehouse: _toInt(json['IdWarehouse']),
      namaWarehouse: json['NamaWarehouse'],
      blok: json['Blok'],
      kodeLokasi: (json['KodeLokasi'] ?? json['kodeLokasi'])?.toString(),
      idLokasi: json['IdLokasi']?.toString(),
      berat: _toDouble(json['Berat']),
      statusText: (json['StatusText'] ?? '').toString(),
      brokerNoProduksi: json['BrokerNoProduksi'],
      brokerNamaMesin: json['BrokerNamaMesin'],
      injectNoProduksi: json['InjectNoProduksi'],
      injectNamaMesin: json['InjectNamaMesin'],
      noBongkarSusun: json['NoBongkarSusun'],
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
      used: json['Used'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'NoBonggolan': noBonggolan,
    'DateCreate': dateCreate,
    'IdBonggolan': idBonggolan,
    'NamaBonggolan': namaBonggolan,
    'IdWarehouse': idWarehouse,
    'NamaWarehouse': namaWarehouse,
    'Blok': blok,
    'KodeLokasi': kodeLokasi,
    'IdLokasi': idLokasi,
    'Berat': berat,
    'StatusText': statusText,
    'BrokerNoProduksi': brokerNoProduksi,
    'BrokerNamaMesin': brokerNamaMesin,
    'InjectNoProduksi': injectNoProduksi,
    'InjectNamaMesin': injectNamaMesin,
    'NoBongkarSusun': noBongkarSusun,
    'HasBeenPrinted': hasBeenPrinted,
    'Used': used,
  };

  BonggolanHeader copyWith({
    String? noBonggolan,
    String? dateCreate,
    int? idBonggolan,
    String? namaBonggolan,
    int? idWarehouse,
    String? namaWarehouse,
    String? blok,
    String? kodeLokasi,
    String? idLokasi,
    double? berat,
    String? statusText,
    String? brokerNoProduksi,
    String? brokerNamaMesin,
    String? injectNoProduksi,
    String? injectNamaMesin,
    String? noBongkarSusun,
    int? hasBeenPrinted,
    bool? used,
  }) {
    return BonggolanHeader(
      noBonggolan: noBonggolan ?? this.noBonggolan,
      dateCreate: dateCreate ?? this.dateCreate,
      idBonggolan: idBonggolan ?? this.idBonggolan,
      namaBonggolan: namaBonggolan ?? this.namaBonggolan,
      idWarehouse: idWarehouse ?? this.idWarehouse,
      namaWarehouse: namaWarehouse ?? this.namaWarehouse,
      blok: blok ?? this.blok,
      kodeLokasi: kodeLokasi ?? this.kodeLokasi,
      idLokasi: idLokasi ?? this.idLokasi,
      berat: berat ?? this.berat,
      statusText: statusText ?? this.statusText,
      brokerNoProduksi: brokerNoProduksi ?? this.brokerNoProduksi,
      brokerNamaMesin: brokerNamaMesin ?? this.brokerNamaMesin,
      injectNoProduksi: injectNoProduksi ?? this.injectNoProduksi,
      injectNamaMesin: injectNamaMesin ?? this.injectNamaMesin,
      noBongkarSusun: noBongkarSusun ?? this.noBongkarSusun,
      hasBeenPrinted: hasBeenPrinted ?? this.hasBeenPrinted,
      used: used ?? this.used,
    );
  }
}
