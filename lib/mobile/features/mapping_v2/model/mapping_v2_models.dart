class MappingV2Blok {
  const MappingV2Blok({
    required this.blok,
    required this.idWarehouse,
    required this.namaWarehouse,
    required this.totalLokasi,
    required this.totalJenis,
  });

  final String blok;
  final int idWarehouse;
  final String namaWarehouse;
  final int totalLokasi;
  final int totalJenis;

  factory MappingV2Blok.fromJson(Map<String, dynamic> json) {
    return MappingV2Blok(
      blok: _asString(json['Blok']),
      idWarehouse: _asInt(json['IdWarehouse']),
      namaWarehouse: _asString(json['NamaWarehouse']),
      totalLokasi: _asInt(json['TotalLokasi']),
      totalJenis: _asInt(json['TotalJenis']),
    );
  }
}

class MappingV2Jenis {
  const MappingV2Jenis({
    required this.idKategori,
    required this.idJenis,
    required this.kodeKategori,
    required this.namaKategori,
    required this.namaJenis,
    required this.idUOM,
    required this.namaUOM,
  });

  final int idKategori;
  final int idJenis;
  final String kodeKategori;
  final String namaKategori;
  final String namaJenis;
  final int idUOM;
  final String namaUOM;

  factory MappingV2Jenis.fromJson(Map<String, dynamic> json) {
    return MappingV2Jenis(
      idKategori: _asInt(json['IdKategori']),
      idJenis: _asInt(json['IdJenis']),
      kodeKategori: _asString(json['KodeKategori']),
      namaKategori: _asString(json['NamaKategori']),
      namaJenis: _asString(json['NamaJenis']),
      idUOM: _asInt(json['IdUOM']),
      namaUOM: _asString(json['NamaUOM']),
    );
  }
}

class MappingV2Lokasi {
  const MappingV2Lokasi({
    required this.idLokasi,
    required this.blok,
    required this.description,
    required this.enable,
    required this.jenisList,
    required this.totalLabel,
    required this.totalQty,
    required this.totalBerat,
    this.kodeLokasi = '',
    this.idLokasiInduk,
    this.kapasitasSatuan,
    this.kapasitasMaks,
  });

  final int idLokasi;
  final String blok;

  /// MstLokasi.KodeLokasi (default "Blok+IdLokasi", bisa diubah di Mapping).
  final String kodeLokasi;

  /// Teks lokasi di Mapping: KodeLokasi, atau Blok+IdLokasi bila kosong.
  String get label => kodeLokasi.isNotEmpty ? kodeLokasi : '$blok$idLokasi';
  /// MstLokasi.IdLokasiInduk: induk di blok yang sama bila ini sublokasi.
  final int? idLokasiInduk;

  /// Batas isi lokasi (kuota): satuan LABEL / PCS / KG; null = tanpa batasan.
  final String? kapasitasSatuan;
  final double? kapasitasMaks;
  final String? description;
  final bool enable;
  final List<MappingV2Jenis> jenisList;
  final int totalLabel;
  final double totalQty;
  final double totalBerat;

  factory MappingV2Lokasi.fromJson(Map<String, dynamic> json) {
    return MappingV2Lokasi(
      idLokasi: _asInt(json['IdLokasi']),
      blok: _asString(json['Blok']),
      description: _asNullableString(json['Description']),
      enable: _asBool(json['Enable']),
      jenisList: _asMapList(
        json['JenisList'],
      ).map(MappingV2Jenis.fromJson).toList(),
      totalLabel: _asInt(json['TotalLabel']),
      totalQty: _asDouble(json['TotalQty']),
      totalBerat: _asDouble(json['TotalBerat']),
      kodeLokasi: _asString(json['KodeLokasi']).trim(),
      idLokasiInduk: json['IdLokasiInduk'] == null
          ? null
          : _asInt(json['IdLokasiInduk']),
      kapasitasSatuan: _kapasitasSatuanOf(
        json['KapasitasSatuan'] ?? json['kapasitasSatuan'],
      ),
      kapasitasMaks: _asNullableDouble(
        json['KapasitasMaks'] ?? json['kapasitasMaks'],
      ),
    );
  }
}

class MappingV2Label {
  const MappingV2Label({
    required this.labelCode,
    required this.dateCreate,
    required this.blok,
    required this.idLokasi,
    required this.prefix,
    required this.kategori,
    required this.namaUOM,
    required this.qty,
    required this.berat,
    required this.idJenis,
    required this.namaJenis,
  });

  final String labelCode;
  final DateTime? dateCreate;
  final String blok;
  final int idLokasi;
  final String prefix;
  final String kategori;
  final String namaUOM;
  final double qty;
  final double berat;
  final int idJenis;
  final String namaJenis;

  static const Set<String> _pcsOnlyKategori = {'furniturewip', 'barangjadi'};

  bool get isPcsOnly => _pcsOnlyKategori.contains(
    kategori.toLowerCase().replaceAll(RegExp(r'[\s-]'), ''),
  );

  /// Teks jumlah untuk kartu label: mengikuti satuan label itu sendiri —
  /// lihat [mappingV2QuantityText].
  String get quantityDisplay => mappingV2QuantityText(
    qty: qty,
    berat: berat,
    uom: namaUOM,
    isPcsOnlyFallback: isPcsOnly,
  );

  factory MappingV2Label.fromJson(Map<String, dynamic> json) {
    return MappingV2Label(
      labelCode: _asString(json['LabelCode']),
      dateCreate: DateTime.tryParse(_asString(json['DateCreate'])),
      blok: _asString(json['Blok']),
      idLokasi: _asInt(json['IdLokasi']),
      prefix: _asString(json['Prefix']),
      kategori: _asString(json['Kategori']),
      namaUOM: _asString(json['NamaUOM']),
      qty: _asDouble(json['Qty']),
      berat: _asDouble(json['Berat']),
      idJenis: _asInt(json['IdJenis']),
      namaJenis: _asString(json['NamaJenis']),
    );
  }
}

class MappingV2LabelPage {
  const MappingV2LabelPage({
    required this.items,
    required this.totalData,
    required this.currentPage,
    required this.totalPages,
    required this.perPage,
  });

  final List<MappingV2Label> items;
  final int totalData;
  final int currentPage;
  final int totalPages;
  final int perPage;

  factory MappingV2LabelPage.fromJson(Map<String, dynamic> json) {
    return MappingV2LabelPage(
      items: _asMapList(json['data']).map(MappingV2Label.fromJson).toList(),
      totalData: _asInt(json['totalData']),
      currentPage: _asInt(json['currentPage'], fallback: 1),
      totalPages: _asInt(json['totalPages'], fallback: 1),
      perPage: _asInt(json['perPage'], fallback: 50),
    );
  }
}

class MappingV2UpdateResult {
  const MappingV2UpdateResult({
    required this.message,
    required this.isNoChange,
    required this.labelCode,
    required this.afterBlok,
    required this.afterIdLokasi,
    this.afterKodeLokasi,
  });

  final String message;
  final bool isNoChange;
  final String labelCode;
  final String afterBlok;
  final int afterIdLokasi;

  /// KodeLokasi tujuan dari backend; null pada backend lama.
  final String? afterKodeLokasi;

  factory MappingV2UpdateResult.fromJson(Map<String, dynamic> json) {
    final updated = json['updated'] is Map
        ? Map<String, dynamic>.from(json['updated'] as Map)
        : <String, dynamic>{};
    final afterKode = _asString(
      updated['afterKodeLokasi'] ?? updated['kodeLokasi'],
    ).trim();
    return MappingV2UpdateResult(
      message: _asString(json['message']),
      isNoChange: _asString(json['code']) == 'NO_CHANGE',
      labelCode: _asString(updated['labelCode']),
      afterBlok: _asString(updated['afterBlok']),
      afterIdLokasi: _asInt(updated['afterIdLokasi']),
      afterKodeLokasi: afterKode.isEmpty ? null : afterKode,
    );
  }
}

/// Teks jumlah gabungan qty + berat mengikuti satuan [uom]:
/// PCS -> qty pcs (+ kg bila ada berat); KG -> berat kg, ditambah
/// jumlah sak bila qty > 1 (pada kategori KG, qty adalah jumlah sak —
/// kecuali kategori seheader yang qty-nya selalu 1). Dipakai bersama
/// kartu label, kartu lokasi, dan header grup (rollup) di Mapping mobile.
String mappingV2QuantityText({
  required double qty,
  required double berat,
  required String uom,
  bool isPcsOnlyFallback = false,
}) {
  final u = uom.trim().toUpperCase();
  final qtyText = qty > 0
      ? '${mappingV2FormatQuantity(qty)} ${u.isEmpty ? 'pcs' : u.toLowerCase()}'
      : '';
  final beratText = berat > 0 ? '${mappingV2FormatQuantity(berat)} kg' : '';
  if (u == 'PCS') {
    if (qtyText.isNotEmpty && beratText.isNotEmpty) {
      return '$qtyText · $beratText';
    }
    return qtyText.isNotEmpty ? qtyText : beratText;
  }
  if (u == 'KG') {
    final sakText = qty > 1 ? '${mappingV2FormatQuantity(qty)} sak' : '';
    if (sakText.isNotEmpty && beratText.isNotEmpty) {
      return '$sakText · $beratText';
    }
    // Tanpa berat, qty pada kategori KG adalah jumlah sak — jangan
    // sampai labelnya menjadi "xx kg" dari qtyText.
    if (sakText.isNotEmpty) return sakText;
    if (beratText.isNotEmpty) return beratText;
    return qtyText;
  }
  if (u.isEmpty) {
    if (isPcsOnlyFallback) return qtyText.isNotEmpty ? qtyText : beratText;
    // Satuan tidak diketahui (mis. jenisList lokasi kosong): infer dari
    // data — tanpa berat berarti qty adalah pcs, dengan berat berarti
    // qty adalah sak di samping beratnya.
    if (beratText.isEmpty) return qtyText;
    final sakText = qty > 1 ? '${mappingV2FormatQuantity(qty)} sak' : '';
    return sakText.isNotEmpty ? '$sakText · $beratText' : beratText;
  }
  return beratText.isNotEmpty ? beratText : qtyText;
}

String mappingV2FormatQuantity(dynamic value) {
  final number = value is num ? value.toDouble() : double.tryParse('$value');
  if (number == null) return '$value';
  if (number == number.roundToDouble()) return number.toInt().toString();
  return number
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Satuan kuota kapasitas yang dikenal backend; selain itu tanpa batasan.
const kMappingV2KapasitasSatuan = ['LABEL', 'PCS', 'KG'];

String? _kapasitasSatuanOf(Object? raw) {
  final satuan = (raw ?? '').toString().trim().toUpperCase();
  return kMappingV2KapasitasSatuan.contains(satuan) ? satuan : null;
}

double? _asNullableDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}');
}

String mappingV2KapasitasSatuanText(String satuan) => switch (satuan) {
  'LABEL' => 'label',
  'PCS' => 'pcs',
  'KG' => 'kg',
  _ => satuan.toLowerCase(),
};

/// Isi vs kuota sebuah lokasi, mis. "18 / 20 label".
/// Null bila lokasi tanpa batasan ([MappingV2Lokasi.kapasitasSatuan] null
/// atau maks kosong/<= 0).
class MappingV2KapasitasInfo {
  final String satuan;
  final double terisi;
  final double maks;

  const MappingV2KapasitasInfo({
    required this.satuan,
    required this.terisi,
    required this.maks,
  });

  double get rasio => maks <= 0 ? 0 : terisi / maks;
  bool get penuh => terisi >= maks;
  bool get lebih => terisi > maks;

  /// 0 = aman (< 80%), 1 = hampir penuh (80–99%), 2 = penuh / lebih.
  int get level => rasio >= 1 ? 2 : (rasio >= 0.8 ? 1 : 0);

  String get text =>
      '${mappingV2FormatQuantity(terisi)} / ${mappingV2FormatQuantity(maks)} '
      '${mappingV2KapasitasSatuanText(satuan)}';
}

/// Kuota [lokasi] dengan total terisi tertentu (default isi lokasi itu
/// sendiri; untuk header grup induk teruskan total rollup sublokasinya).
MappingV2KapasitasInfo? mappingV2KapasitasOf(
  MappingV2Lokasi lokasi, {
  int? totalLabel,
  double? totalQty,
  double? totalBerat,
}) {
  final satuan = lokasi.kapasitasSatuan;
  final maks = lokasi.kapasitasMaks;
  if (satuan == null || maks == null || maks <= 0) return null;
  final terisi = switch (satuan) {
    'LABEL' => (totalLabel ?? lokasi.totalLabel).toDouble(),
    'PCS' => totalQty ?? lokasi.totalQty,
    _ => totalBerat ?? lokasi.totalBerat,
  };
  return MappingV2KapasitasInfo(satuan: satuan, terisi: terisi, maks: maks);
}

int _asInt(dynamic value, {int fallback = 0}) {
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

double _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

bool _asBool(dynamic value) =>
    value == true || value == 1 || '$value'.toLowerCase() == 'true';

String _asString(dynamic value) => value?.toString() ?? '';

String? _asNullableString(dynamic value) {
  final result = _asString(value).trim();
  return result.isEmpty || result.toLowerCase() == 'null' ? null : result;
}

List<Map<String, dynamic>> _asMapList(dynamic value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}
