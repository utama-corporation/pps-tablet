class Lokasi {
  final String idLokasi; // simpan sebagai string agar '01' tetap '01' kalau perlu
  final String blok;
  final bool enable;

  /// Kode tampilan lokasi (MstLokasi.KodeLokasi), default "Blok+IdLokasi"
  /// dan bisa diubah dari menu Mapping. Kosong pada backend lama.
  final String kodeLokasi;

  const Lokasi({
    required this.idLokasi,
    required this.blok,
    required this.enable,
    this.kodeLokasi = '',
  });

  /// Normalisasi dari backend:
  /// - IdLokasi: 0/null -> '' (kosong)
  /// - Blok: null -> ''
  factory Lokasi.fromJson(Map<String, dynamic> json) {
    final rawId = json['IdLokasi'];
    final id = (rawId == null || rawId.toString() == '0') ? '' : rawId.toString();
    final blok = (json['Blok'] ?? '').toString();
    final enable = (json['Enable'] ?? 0) == 1 || json['Enable'] == true;
    final kode = (json['KodeLokasi'] ?? '').toString().trim();

    return Lokasi(idLokasi: id, blok: blok, enable: enable, kodeLokasi: kode);
  }

  Map<String, dynamic> toJson() => {
    "IdLokasi": (idLokasi.isEmpty ? 0 : idLokasi),
    "Blok": blok,
    "Enable": enable ? 1 : 0,
    "KodeLokasi": kodeLokasi,
  };

  /// Label untuk ditampilkan: KodeLokasi bila ada, selain itu gabungan
  /// Blok+IdLokasi (mis. "A01" atau hanya "A" jika id kosong).
  String get displayText {
    if (kodeLokasi.isNotEmpty) return kodeLokasi;
    return (blok.isEmpty && idLokasi.isEmpty)
        ? '-'
        : (idLokasi.isEmpty ? blok : '$blok$idLokasi');
  }

  /// Key untuk pencarian (lowercase + tanpa spasi/dash) — ikut sertakan
  /// KodeLokasi supaya pencarian dengan kode tetap menemukan lokasi ini.
  String get searchKey =>
      ('$kodeLokasi$blok$idLokasi').toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');

  /// Bantu dropdown/filter: banyak widgets pakai toString() saat search
  @override
  String toString() => displayText;

  /// Equality penting agar selected value di dropdown tepat (F31 ≠ B31)
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is Lokasi &&
              runtimeType == other.runtimeType &&
              blok == other.blok &&
              idLokasi == other.idLokasi &&
              enable == other.enable;

  @override
  int get hashCode => Object.hash(blok, idLokasi, enable);

  Lokasi copyWith({String? idLokasi, String? blok, bool? enable, String? kodeLokasi}) => Lokasi(
    idLokasi: idLokasi ?? this.idLokasi,
    blok: blok ?? this.blok,
    enable: enable ?? this.enable,
    kodeLokasi: kodeLokasi ?? this.kodeLokasi,
  );

  factory Lokasi.empty() => const Lokasi(idLokasi: '', blok: '', enable: false);

  /// Opsi "Semua" yang konsisten (hindari magic string di banyak tempat)
  factory Lokasi.semua() => const Lokasi(idLokasi: '', blok: '', enable: true);
}
