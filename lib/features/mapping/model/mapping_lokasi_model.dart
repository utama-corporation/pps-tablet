import 'package:intl/intl.dart';

class LokasiJenis {
  final int idKategori;
  final int idJenis;
  final String kodeKategori;
  final String namaKategori;
  final String namaJenis;
  final int? idUOM;
  final String namaUOM;

  LokasiJenis({
    required this.idKategori,
    required this.idJenis,
    this.kodeKategori = '',
    this.namaKategori = '',
    this.namaJenis = '',
    this.idUOM,
    this.namaUOM = '',
  });

  factory LokasiJenis.fromJson(Map<String, dynamic> json) => LokasiJenis(
        idKategori: (json['IdKategori'] as num?)?.toInt() ?? 0,
        idJenis: (json['IdJenis'] as num?)?.toInt() ?? 0,
        kodeKategori: (json['KodeKategori'] ?? '').toString(),
        namaKategori: (json['NamaKategori'] ?? '').toString(),
        namaJenis: (json['NamaJenis'] ?? '').toString(),
        idUOM: (json['IdUOM'] as num?)?.toInt(),
        namaUOM: (json['NamaUOM'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'IdKategori': idKategori,
        'IdJenis': idJenis,
      };
}

/// Bandingkan teks "alami": bagian angka dibandingkan sebagai angka,
/// jadi PL1-2 < PL1-10 < PL2-1 (bukan urutan huruf biasa).
int compareNatural(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toUpperCase()).map((m) => m.group(0)!).toList();
  final pb = re.allMatches(b.toUpperCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

class MappingLokasi {
  final int idLokasi;
  final String blok;
  final String description;
  final bool enable;

  /// Kode tampilan lokasi (MstLokasi.KodeLokasi), default "Blok+IdLokasi"
  /// dan bisa diubah dari menu Mapping. Kosong pada backend lama.
  final String kodeLokasi;

  /// Teks lokasi di menu Mapping: KodeLokasi, atau Blok+IdLokasi bila kosong.
  final String label;

  /// MstLokasi.IdLokasiInduk: IdLokasi induk di blok yang sama bila lokasi ini
  /// sublokasi; null = lokasi biasa / induk.
  final int? idLokasiInduk;

  /// Batas isi lokasi: satuan LABEL / PCS / KG; null = tanpa batasan.
  final String? kapasitasSatuan;
  final double? kapasitasMaks;
  final List<LokasiJenis> jenisList;
  final int totalLabel;
  final int totalQty;
  final double totalBerat;

  MappingLokasi({
    required this.idLokasi,
    required this.blok,
    required this.description,
    required this.enable,
    this.kodeLokasi = '',
    required this.label,
    this.idLokasiInduk,
    this.kapasitasSatuan,
    this.kapasitasMaks,
    this.jenisList = const [],
    this.totalLabel = 0,
    this.totalQty = 0,
    this.totalBerat = 0,
  });

  // Ringkasan nama jenis untuk tampilan singkat (gabungan semua jenis).
  String get namaJenis =>
      jenisList.map((j) => j.namaJenis).where((s) => s.isNotEmpty).join(', ');

  // UOM ditampilkan dari entry pertama yang punya nilai (lokasi bisa punya beberapa jenis dgn UOM berbeda).
  String get namaUOM => jenisList.firstWhere(
        (j) => j.namaUOM.isNotEmpty,
        orElse: () => LokasiJenis(idKategori: 0, idJenis: 0),
      ).namaUOM;

  factory MappingLokasi.fromJson(Map<String, dynamic> json) {
    final rawId = json['IdLokasi'];
    final rawEnable = json['Enable'];
    final rawJenisList = json['JenisList'];
    final kode = (json['KodeLokasi'] ?? '').toString().trim();

    return MappingLokasi(
      idLokasi: rawId is num
          ? rawId.toInt()
          : int.tryParse(rawId?.toString() ?? '') ?? 0,
      blok: (json['Blok'] ?? '').toString(),
      description: (json['Description'] ?? '').toString(),
      enable: rawEnable is bool
          ? rawEnable
          : rawEnable?.toString().toLowerCase() == 'true',
      kodeLokasi: kode,
      label: kode.isNotEmpty
          ? kode
          : '${(json['Blok'] ?? '').toString()}${rawId is num ? rawId.toInt() : int.tryParse(rawId?.toString() ?? '') ?? 0}',
      idLokasiInduk: (json['IdLokasiInduk'] as num?)?.toInt(),
      kapasitasSatuan: _kapasitasSatuanOf(json['KapasitasSatuan']),
      kapasitasMaks: (json['KapasitasMaks'] as num?)?.toDouble(),
      jenisList: rawJenisList is List
          ? rawJenisList
              .map((e) => LokasiJenis.fromJson(e as Map<String, dynamic>))
              .toList()
          : const [],
      totalLabel: (json['TotalLabel'] as num?)?.toInt() ?? 0,
      totalQty: (json['TotalQty'] as num?)?.toInt() ?? 0,
      totalBerat: (json['TotalBerat'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Satuan kapasitas yang dikenal backend; selain itu dianggap tanpa batasan.
const kKapasitasSatuan = ['LABEL', 'PCS', 'KG'];

String? _kapasitasSatuanOf(Object? raw) {
  final s = (raw ?? '').toString().trim().toUpperCase();
  return kKapasitasSatuan.contains(s) ? s : null;
}

/// Nama satuan untuk tampilan.
String kapasitasSatuanText(String satuan) => switch (satuan) {
      'LABEL' => 'label',
      'PCS' => 'pcs',
      'KG' => 'kg',
      _ => satuan.toLowerCase(),
    };

/// Isi vs batas sebuah lokasi (total sudah termasuk sublokasi bila [l] hasil
/// rollup). Null = lokasi tanpa batasan.
class KapasitasInfo {
  final String satuan;
  final double terisi;
  final double maks;

  const KapasitasInfo(this.satuan, this.terisi, this.maks);

  double get rasio => maks <= 0 ? 0 : terisi / maks;
  bool get penuh => terisi >= maks;
  bool get lebih => terisi > maks;
  double get sisa => maks - terisi;

  /// 0 = aman (< 80%), 1 = hampir penuh (80–99%), 2 = penuh / lebih.
  int get level => rasio >= 1 ? 2 : (rasio >= 0.8 ? 1 : 0);

  /// Mis. "18 / 20 label" atau "1.250,5 / 1.500 kg".
  String get text =>
      '${_fmtKapasitas(terisi)} / ${_fmtKapasitas(maks)} ${kapasitasSatuanText(satuan)}';
}

String _fmtKapasitas(double v) => NumberFormat('#,##0.#', 'id_ID').format(v);

KapasitasInfo? kapasitasOf(MappingLokasi l) {
  final satuan = l.kapasitasSatuan;
  final maks = l.kapasitasMaks;
  if (satuan == null || maks == null || maks <= 0) return null;
  final terisi = switch (satuan) {
    'LABEL' => l.totalLabel.toDouble(),
    'PCS' => l.totalQty.toDouble(),
    _ => l.totalBerat,
  };
  return KapasitasInfo(satuan, terisi, maks);
}

/// Total label / qty / berat sebuah lokasi.
class LokasiTotals {
  final int totalLabel;
  final int totalQty;
  final double totalBerat;

  const LokasiTotals(this.totalLabel, this.totalQty, this.totalBerat);
}

/// Sublokasi langsung per IdLokasi induk (urutan mengikuti [list]).
Map<int, List<MappingLokasi>> sublokasiByInduk(List<MappingLokasi> list) {
  final ids = list.map((l) => l.idLokasi).toSet();
  final map = <int, List<MappingLokasi>>{};
  for (final l in list) {
    final induk = l.idLokasiInduk;
    // Induk yang tidak ada di daftar (nonaktif/terhapus) → tampil sebagai lokasi biasa.
    if (induk == null || induk == l.idLokasi || !ids.contains(induk)) continue;
    map.putIfAbsent(induk, () => []).add(l);
  }
  return map;
}

/// Total tiap lokasi = isinya sendiri + seluruh sublokasi di bawahnya.
Map<int, LokasiTotals> rollupLokasiTotals(List<MappingLokasi> list) {
  final byId = {for (final l in list) l.idLokasi: l};
  final children = sublokasiByInduk(list);
  final result = <int, LokasiTotals>{};

  LokasiTotals sum(int id, Set<int> path) {
    final cached = result[id];
    if (cached != null) return cached;
    final self = byId[id]!;
    var label = self.totalLabel;
    var qty = self.totalQty;
    var berat = self.totalBerat;
    for (final c in children[id] ?? const <MappingLokasi>[]) {
      if (!path.add(c.idLokasi)) continue; // jaga-jaga data berputar
      final t = sum(c.idLokasi, path);
      label += t.totalLabel;
      qty += t.totalQty;
      berat += t.totalBerat;
    }
    return result[id] = LokasiTotals(label, qty, berat);
  }

  for (final l in list) {
    sum(l.idLokasi, {l.idLokasi});
  }
  return result;
}

/// Calon induk untuk [idLokasi] (null = lokasi baru). Satu tingkat saja:
/// - sublokasi tidak bisa jadi induk,
/// - lokasi yang punya sublokasi tidak bisa punya induk (hasil: kosong).
List<MappingLokasi> indukCandidates(
  List<MappingLokasi> lokasiBlok,
  int? idLokasi,
) {
  if (idLokasi != null && jumlahSublokasi(lokasiBlok, idLokasi) > 0) {
    return const [];
  }
  return lokasiBlok
      .where((l) => l.idLokasi != idLokasi && l.idLokasiInduk == null)
      .toList();
}

/// Jumlah sublokasi langsung milik [idLokasi].
int jumlahSublokasi(List<MappingLokasi> lokasiBlok, int idLokasi) =>
    lokasiBlok.where((l) => l.idLokasiInduk == idLokasi).length;

/// Posisi asli lokasi di database, mis. "Blok PL1 · ID 12".
String blokIdText(MappingLokasi l) => 'Blok ${l.blok} · ID ${l.idLokasi}';

/// Saran kode sublokasi berikutnya: KODEINDUK+A, +B, ... tanpa strip, sama
/// seperti kode lokasi yang sudah ada (mis. PL11 → PL11A, PL11B).
String suggestSublokasiKode(MappingLokasi induk, List<MappingLokasi> list) {
  final used = list.map((l) => l.label.toUpperCase()).toSet();
  for (var i = 0; i < 26 * 27; i++) {
    final suffix = i < 26
        ? String.fromCharCode(65 + i)
        : String.fromCharCode(64 + i ~/ 26) + String.fromCharCode(65 + i % 26);
    final kode = '${induk.label}$suffix'.toUpperCase();
    if (!used.contains(kode)) return kode;
  }
  return '';
}

/// Template kode lokasi yang bisa diambil user (tombol "Ambil") di form
/// Tambah/Edit Lokasi:
/// - punya induk → kode sublokasi berikutnya (KODEINDUK+A, +B, ...)
/// - tanpa induk → kode default Blok+IdLokasi.
/// [idLokasi] = lokasi yang sedang diisi; kodenya sendiri tidak dihitung terpakai.
String kodeLokasiTemplate({
  required String blok,
  required int? idLokasi,
  required MappingLokasi? induk,
  required List<MappingLokasi> lokasiBlok,
}) {
  if (induk != null) {
    return suggestSublokasiKode(
      induk,
      lokasiBlok.where((l) => l.idLokasi != idLokasi).toList(),
    );
  }
  return idLokasi == null ? '' : '$blok$idLokasi';
}

class MasterKategori {
  final int idKategori;
  final String namaKategori;

  MasterKategori({required this.idKategori, required this.namaKategori});

  factory MasterKategori.fromJson(Map<String, dynamic> json) => MasterKategori(
        idKategori: (json['IdKategori'] as num).toInt(),
        namaKategori: (json['NamaKategori'] ?? '').toString(),
      );
}

class MasterJenis {
  final int idJenis;
  final String namaJenis;

  MasterJenis({required this.idJenis, required this.namaJenis});

  factory MasterJenis.fromJson(Map<String, dynamic> json) => MasterJenis(
        idJenis: (json['IdJenis'] as num).toInt(),
        namaJenis: (json['NamaJenis'] ?? '').toString(),
      );
}
