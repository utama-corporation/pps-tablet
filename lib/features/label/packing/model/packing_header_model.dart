// lib/features/packing/model/reject_header_model.dart

class PackingOutputItem {
  final String noBJ;
  final int hasBeenPrinted;

  const PackingOutputItem({required this.noBJ, required this.hasBeenPrinted});

  bool get isPrinted => hasBeenPrinted > 0;

  factory PackingOutputItem.fromJson(Map<String, dynamic> json) {
    return PackingOutputItem(
      noBJ: (json['NoBJ'] ?? '').toString(),
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
    );
  }
}

class PackingHeader {
  // Core
  final String noBJ;        // NoBJ
  final String dateCreate;  // DateCreate (string apa adanya dari API)
  final int idBJ;           // IdBJ
  final String? namaBJ;     // NamaBJ (join MstBarangJadi)

  /// Pcs di sini SUDAH dikurangi total partial
  /// sesuai logic di service (kalau IsPartial = 1).
  final double? pcs;

  /// Berat dari header (tidak dikurangi partial di service)
  final double? berat;

  final int isPartial;        // IsPartial (0 / 1)
  final int? idWarehouse;     // IdWarehouse (boleh null)
  final String? blok;         // Blok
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
  final String? idLokasi;     // IdLokasi (stringified)

  // 🔹 Info sumber produksi
  /// 'PACKING' / 'INJECT' / 'BONGKAR_SUSUN' / 'RETUR'
  final String? outputType;

  /// NoPacking / NoProduksi / NoBongkarSusun / NoRetur
  /// (BD./S./BG./L.***** kalau pakai prefix)
  final String? outputCode;

  /// NamaMesin / 'Bongkar Susun' / NamaPembeli
  final String? outputNamaMesin;

  final int hasBeenPrinted;
  final bool used;

  bool get isPrinted => hasBeenPrinted > 0;

  const PackingHeader({
    required this.noBJ,
    required this.dateCreate,
    required this.idBJ,
    this.namaBJ,
    this.pcs,
    this.berat,
    required this.isPartial,
    this.idWarehouse,
    this.blok,
    this.kodeLokasi,
    this.idLokasi,
    this.outputType,
    this.outputCode,
    this.outputNamaMesin,
    this.hasBeenPrinted = 0,
    this.used = false,
  });

  // ---------------------------------------------------------------------------
  // Convenience getters buat UI
  // ---------------------------------------------------------------------------

  bool get isPartialBool => isPartial == 1;
  bool get hasLocation => (idLokasi ?? '').isNotEmpty;

  /// Label singkat untuk di table, kalau mau dipakai:
  /// contoh: "S.0000029950 | MESIN 280T"
  String get outputDisplay {
    if ((outputCode ?? '').isEmpty && (outputNamaMesin ?? '').isEmpty) {
      return '-';
    }
    if ((outputCode ?? '').isEmpty) return outputNamaMesin ?? '-';
    if ((outputNamaMesin ?? '').isEmpty) return outputCode ?? '-';
    return '$outputCode | $outputNamaMesin';
  }

  // ---------------------------------------------------------------------------
  // JSON helpers
  // ---------------------------------------------------------------------------

  factory PackingHeader.fromJson(Map<String, dynamic> json) {
    double? _toDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int _toInt(dynamic v) {
      if (v == null) return 0;

      // handle boolean dari API: true/false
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

    return PackingHeader(
      noBJ: json['NoBJ']?.toString() ?? '',
      dateCreate: json['DateCreate']?.toString() ?? '',
      idBJ: _toInt(json['IdBJ']),
      namaBJ: json['NamaBJ']?.toString(),
      pcs: _toDouble(json['Pcs']),
      berat: _toDouble(json['Berat']),
      isPartial: _toInt(json['IsPartial']),
      idWarehouse:
      json['IdWarehouse'] != null ? _toInt(json['IdWarehouse']) : null,
      blok: json['Blok']?.toString(),
      kodeLokasi: (json['KodeLokasi'] ?? json['kodeLokasi'])?.toString(),
      idLokasi: json['IdLokasi']?.toString(),
      outputType: json['OutputType']?.toString(),
      outputCode: json['OutputCode']?.toString(),
      outputNamaMesin: json['OutputNamaMesin']?.toString(),
      hasBeenPrinted: (json['HasBeenPrinted'] as num?)?.toInt() ?? 0,
      used: json['Used'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'NoBJ': noBJ,
    'DateCreate': dateCreate,
    'IdBJ': idBJ,
    'NamaBJ': namaBJ,
    'Pcs': pcs,
    'Berat': berat,
    'IsPartial': isPartial,
    'IdWarehouse': idWarehouse,
    'Blok': blok,
    'KodeLokasi': kodeLokasi,
    'IdLokasi': idLokasi,
    'OutputType': outputType,
    'OutputCode': outputCode,
    'OutputNamaMesin': outputNamaMesin,
    'HasBeenPrinted': hasBeenPrinted,
    'Used': used,
  };

  PackingHeader copyWith({
    String? noBJ,
    String? dateCreate,
    int? idBJ,
    String? namaBJ,
    double? pcs,
    double? berat,
    int? isPartial,
    int? idWarehouse,
    String? blok,
    String? kodeLokasi,
    String? idLokasi,
    String? outputType,
    String? outputCode,
    String? outputNamaMesin,
    int? hasBeenPrinted,
    bool? used,
  }) {
    return PackingHeader(
      noBJ: noBJ ?? this.noBJ,
      dateCreate: dateCreate ?? this.dateCreate,
      idBJ: idBJ ?? this.idBJ,
      namaBJ: namaBJ ?? this.namaBJ,
      pcs: pcs ?? this.pcs,
      berat: berat ?? this.berat,
      isPartial: isPartial ?? this.isPartial,
      idWarehouse: idWarehouse ?? this.idWarehouse,
      blok: blok ?? this.blok,
      kodeLokasi: kodeLokasi ?? this.kodeLokasi,
      idLokasi: idLokasi ?? this.idLokasi,
      outputType: outputType ?? this.outputType,
      outputCode: outputCode ?? this.outputCode,
      outputNamaMesin: outputNamaMesin ?? this.outputNamaMesin,
      hasBeenPrinted: hasBeenPrinted ?? this.hasBeenPrinted,
      used: used ?? this.used,
    );
  }
}
