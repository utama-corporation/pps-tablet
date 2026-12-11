import 'mapping_v2_models.dart';

/// Satu baris tampilan hierarki lokasi di Mapping mobile: lokasi asli
/// (atau baris "(umum)" milik induk) beserta kedalamannya untuk indentasi.
///
/// Baris header grup ([isGroupHeader]) hanya menampilkan ringkasan
/// (rollup) induknya dan berfungsi expand/collapse; isi induk sendiri
/// tetap bisa dibuka lewat baris "(umum)" ([isUmum]) yang menjorok
/// sejajar sublokasi langsungnya — sama seperti tile "KODE (umum)" di
/// peta Mapping tablet.
class MappingV2LokasiTreeRow {
  final MappingV2Lokasi lokasi;

  /// Kedalaman untuk indentasi: 0 = induk/lokasi biasa, 1 = sublokasi
  /// langsung (termasuk baris "(umum)"), 2 = di bawahnya, dst.
  final int depth;

  /// Baris ini mewakili isi induk sendiri ([lokasi]) di bawah header grupnya.
  final bool isUmum;

  /// Header grup: lokasi ini punya sublokasi, jadi tap baris ini
  /// expand/collapse — label miliknya dibuka dari baris [isUmum].
  final bool isGroupHeader;

  /// Total isi lokasi ini ditambah seluruh sublokasi di bawahnya
  /// (untuk leaf dan baris "(umum)" nilainya isi lokasi itu sendiri).
  final int rollupLabel;
  final double rollupQty;
  final double rollupBerat;

  /// Jumlah seluruh sublokasi di bawah baris ini (0 untuk leaf).
  final int descendantCount;

  const MappingV2LokasiTreeRow({
    required this.lokasi,
    required this.depth,
    this.isUmum = false,
    this.isGroupHeader = false,
    required this.rollupLabel,
    required this.rollupQty,
    required this.rollupBerat,
    this.descendantCount = 0,
  });
}

/// Ubah daftar lokasi datar (satu blok) menjadi baris-baris hierarki
/// induk → sublokasi. Data master hanya satu tingkat (sublokasi tidak
/// bisa jadi induk), tetapi flattening-nya rekursif generik sehingga
/// data bertingkat pun tetap tampil rapi dan tidak hilang. Lokasi yang
/// induknya tidak ada di daftar diperlakukan sebagai lokasi biasa.
///
/// Urutan mengikuti daftar input (view-model sudah mengurutkan natural
/// per kode); anak dikelompokkan di bawah induknya masing-masing.
List<MappingV2LokasiTreeRow> flattenMappingV2LokasiTree(
  List<MappingV2Lokasi> items, {
  Set<int> collapsedParentIds = const {},
}) {
  final byId = <int, MappingV2Lokasi>{
    for (final l in items) l.idLokasi: l,
  };

  bool hasValidInduk(MappingV2Lokasi l) {
    final induk = l.idLokasiInduk;
    return induk != null && induk != l.idLokasi && byId.containsKey(induk);
  }

  final childrenByInduk = <int, List<MappingV2Lokasi>>{};
  for (final l in items) {
    if (!hasValidInduk(l)) continue;
    childrenByInduk.putIfAbsent(l.idLokasiInduk!, () => []).add(l);
  }

  // Rollup per lokasi = isi sendiri + seluruh keturunannya (aman siklus).
  final rollup = <int, ({int label, double qty, double berat, int keturunan})>{};
  ({int label, double qty, double berat, int keturunan}) sum(
    int id,
    Set<int> path,
  ) {
    final cached = rollup[id];
    if (cached != null) return cached;
    final self = byId[id]!;
    var label = self.totalLabel;
    var qty = self.totalQty;
    var berat = self.totalBerat;
    var keturunan = 0;
    for (final c in childrenByInduk[id] ?? const <MappingV2Lokasi>[]) {
      if (!path.add(c.idLokasi)) continue; // jaga-jaga data berputar
      keturunan++;
      final t = sum(c.idLokasi, path);
      label += t.label;
      qty += t.qty;
      berat += t.berat;
      keturunan += t.keturunan;
    }
    return rollup[id] = (
      label: label,
      qty: qty,
      berat: berat,
      keturunan: keturunan,
    );
  }

  final rows = <MappingV2LokasiTreeRow>[];
  final visited = <int>{};

  void markSubtree(MappingV2Lokasi node) {
    if (!visited.add(node.idLokasi)) return;
    for (final c in childrenByInduk[node.idLokasi] ??
        const <MappingV2Lokasi>[]) {
      markSubtree(c);
    }
  }

  void emit(MappingV2Lokasi l, int depth) {
    if (!visited.add(l.idLokasi)) return;
    final children = childrenByInduk[l.idLokasi] ?? const <MappingV2Lokasi>[];
    final isGroup = children.isNotEmpty;
    final totals = sum(l.idLokasi, {l.idLokasi});
    rows.add(
      MappingV2LokasiTreeRow(
        lokasi: l,
        depth: depth,
        isGroupHeader: isGroup,
        rollupLabel: totals.label,
        rollupQty: totals.qty,
        rollupBerat: totals.berat,
        descendantCount: totals.keturunan,
      ),
    );
    if (!isGroup) return;
    if (collapsedParentIds.contains(l.idLokasi)) {
      // Tandai seluruh keturunan selesai supaya tidak muncul lagi di
      // sweep "sisa siklus" di bawah.
      for (final c in children) {
        markSubtree(c);
      }
      return;
    }
    // Baris "(umum)": isi induk sendiri, sejajar sublokasi langsungnya.
    rows.add(
      MappingV2LokasiTreeRow(
        lokasi: l,
        depth: depth + 1,
        isUmum: true,
        rollupLabel: l.totalLabel,
        rollupQty: l.totalQty,
        rollupBerat: l.totalBerat,
      ),
    );
    for (final c in children) {
      emit(c, depth + 1);
    }
  }

  for (final root in items.where((l) => !hasValidInduk(l))) {
    emit(root, 0);
  }
  // Sisa siklus induk berputar (tidak punya level atas) tetap ditampilkan.
  for (final l in items) {
    if (!visited.contains(l.idLokasi)) emit(l, 0);
  }
  return rows;
}

/// Saring baris hierarki untuk pencarian: grup induk dipertahankan
/// (selalu terbuka konteksnya) bila induk atau salah satu keturunannya
/// cocok dengan [matches]; baris "(umum)" mengikuti grupnya; leaf hanya
/// yang cocok.
List<MappingV2LokasiTreeRow> filterMappingV2LokasiTreeRows(
  List<MappingV2LokasiTreeRow> rows,
  bool Function(MappingV2Lokasi lokasi) matches,
) {
  final keep = List<bool>.filled(rows.length, false);
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.isGroupHeader) {
      // Grup tampil bila induknya cocok atau ada keturunan yang cocok.
      var show = matches(row.lokasi);
      for (var j = i + 1; j < rows.length && rows[j].depth > row.depth; j++) {
        if (!rows[j].isUmum && matches(rows[j].lokasi)) show = true;
      }
      keep[i] = show;
    } else if (row.isUmum) {
      // "(umum)" tampil mengikuti header grupnya (yang sudah diputuskan).
      keep[i] = i > 0 && keep[i - 1];
    } else {
      keep[i] = matches(row.lokasi);
    }
  }
  return [for (var i = 0; i < rows.length; i++) if (keep[i]) rows[i]];
}
