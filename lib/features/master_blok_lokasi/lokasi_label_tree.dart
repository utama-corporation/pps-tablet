import 'model/master_blok_lokasi_models.dart';

/// [root] beserta semua turunannya (sublokasi, sub-sublokasi, …) dari [all],
/// urut induk dulu lalu anak-anaknya (depth-first, anak diurutkan per kode).
/// Aman terhadap data siklik (induk menunjuk balik) — tiap lokasi sekali saja.
List<LokasiRow> lokasiWithDescendants(LokasiRow root, List<LokasiRow> all) {
  final children = <int, List<LokasiRow>>{};
  for (final l in all) {
    final p = l.idLokasiInduk;
    if (p != null && p != l.idLokasi) {
      (children[p] ??= []).add(l);
    }
  }
  for (final list in children.values) {
    list.sort((a, b) => a.label.compareTo(b.label));
  }
  final out = <LokasiRow>[];
  final seen = <int>{};
  void visit(LokasiRow l) {
    if (!seen.add(l.idLokasi)) return;
    out.add(l);
    for (final c in children[l.idLokasi] ?? const <LokasiRow>[]) {
      visit(c);
    }
  }

  visit(root);
  return out;
}

/// Kedalaman [row] di bawah induk teratasnya (0 = bukan sublokasi), untuk
/// indentasi daftar. Berhenti di data siklik / induk yang tidak ada.
int lokasiDepth(LokasiRow row, List<LokasiRow> all) {
  final byId = {for (final l in all) l.idLokasi: l};
  var depth = 0;
  final seen = <int>{row.idLokasi};
  var cur = row.idLokasiInduk;
  while (cur != null && seen.add(cur)) {
    final parent = byId[cur];
    if (parent == null) break;
    depth++;
    cur = parent.idLokasiInduk;
  }
  return depth;
}
