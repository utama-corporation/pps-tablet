class LokasiModel {
  final String idLokasi;
  final String blok;
  final bool enable;

  /// Kode tampilan lokasi (MstLokasi.KodeLokasi); kosong pada backend lama.
  final String kodeLokasi;

  LokasiModel({
    required this.idLokasi,
    required this.blok,
    required this.enable,
    this.kodeLokasi = '',
  });

  /// Teks lokasi: KodeLokasi bila ada, selain itu Blok+IdLokasi.
  String get displayText =>
      kodeLokasi.isNotEmpty ? kodeLokasi : '$blok$idLokasi';

  factory LokasiModel.fromJson(Map<String, dynamic> json) {
    return LokasiModel(
      idLokasi: json['IdLokasi'] ?? '',
      blok: json['Blok'] ?? '',
      enable: json['Enable'] == 1,
      kodeLokasi: (json['KodeLokasi'] ?? '').toString().trim(),
    );
  }
}
