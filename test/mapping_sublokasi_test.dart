import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/mobile/features/mapping_v2/model/mapping_v2_models.dart';

MappingLokasi lok(
  int id, {
  int? induk,
  String? kode,
  int label = 0,
  int qty = 0,
  double berat = 0,
}) =>
    MappingLokasi.fromJson({
      'IdLokasi': id,
      'Blok': 'PL1',
      'Enable': true,
      if (kode != null) 'KodeLokasi': kode,
      'IdLokasiInduk': induk,
      'TotalLabel': label,
      'TotalQty': qty,
      'TotalBerat': berat,
    });

void main() {
  test('IdLokasiInduk dibaca dari API, kosong = null', () {
    expect(lok(2, induk: 1).idLokasiInduk, 1);
    expect(lok(1).idLokasiInduk, isNull);
    expect(lok(3, induk: 0).idLokasiInduk, 0); // IdLokasi 0 dipakai (A0)
  });

  test('sublokasi dikelompokkan per induk, induk hilang = lokasi biasa', () {
    final list = [lok(1), lok(2, induk: 1), lok(3, induk: 1), lok(4, induk: 99)];
    final map = sublokasiByInduk(list);
    expect(map[1]!.map((l) => l.idLokasi), [2, 3]);
    expect(map.containsKey(99), isFalse);
  });

  test('total induk = isi sendiri + semua sublokasi (bertingkat)', () {
    final list = [
      lok(1, label: 2, berat: 100),
      lok(2, induk: 1, label: 3, berat: 50.5),
      lok(3, induk: 2, label: 1, berat: 10),
      lok(4, label: 7, qty: 7),
    ];
    final t = rollupLokasiTotals(list);
    expect(t[1]!.totalLabel, 6);
    expect(t[1]!.totalBerat, closeTo(160.5, 1e-9));
    expect(t[2]!.totalLabel, 4);
    expect(t[3]!.totalLabel, 1);
    expect(t[4]!.totalQty, 7);
  });

  test('data induk berputar tidak membuat hang', () {
    final t = rollupLokasiTotals([
      lok(1, induk: 2, label: 1),
      lok(2, induk: 1, label: 1),
    ]);
    expect(t.length, 2);
  });

  test('satu tingkat: sublokasi bukan calon induk, induk tidak punya induk', () {
    final list = [lok(1), lok(2, induk: 1), lok(4), lok(5)];
    // Lokasi 1 punya sublokasi → tidak bisa diberi induk.
    expect(indukCandidates(list, 1), isEmpty);
    expect(jumlahSublokasi(list, 1), 1);
    // Sublokasi 2 boleh pindah ke induk lain, tapi bukan ke sublokasi.
    expect(indukCandidates(list, 2).map((l) => l.idLokasi), [1, 4, 5]);
    // Lokasi baru: semua lokasi yang bukan sublokasi.
    expect(indukCandidates(list, null).map((l) => l.idLokasi), [1, 4, 5]);
  });

  test('teks posisi asli Blok · ID', () {
    expect(blokIdText(lok(12, kode: 'PL11A', induk: 1)), 'Blok PL1 · ID 12');
  });

  test('saran kode sublokasi tanpa strip: PL11A, lalu huruf berikutnya', () {
    final induk = lok(1, kode: 'PL11');
    expect(suggestSublokasiKode(induk, [induk]), 'PL11A');
    expect(
      suggestSublokasiKode(induk, [induk, lok(9, kode: 'PL11A', induk: 1)]),
      'PL11B',
    );
  });

  test('template kode: induk → sublokasi berikutnya, tanpa induk → Blok+Id', () {
    final induk = lok(1, kode: 'PL11');
    final sub = lok(9, kode: 'PL11A', induk: 1);
    final list = [induk, sub];
    expect(
      kodeLokasiTemplate(blok: 'PL1', idLokasi: 12, induk: induk, lokasiBlok: list),
      'PL11B',
    );
    // Saat mengedit PL11A sendiri, kodenya tidak dihitung terpakai.
    expect(
      kodeLokasiTemplate(blok: 'PL1', idLokasi: 9, induk: induk, lokasiBlok: list),
      'PL11A',
    );
    expect(
      kodeLokasiTemplate(blok: 'PL1', idLokasi: 12, induk: null, lokasiBlok: list),
      'PL112',
    );
    expect(
      kodeLokasiTemplate(blok: 'PL1', idLokasi: null, induk: null, lokasiBlok: list),
      '',
    );
  });

  test('HP Mapping v2 membaca IdLokasiInduk', () {
    final sub = MappingV2Lokasi.fromJson({
      'IdLokasi': 5,
      'Blok': 'PL1',
      'Enable': true,
      'IdLokasiInduk': 1,
    });
    final biasa = MappingV2Lokasi.fromJson({
      'IdLokasi': 1,
      'Blok': 'PL1',
      'Enable': true,
    });
    expect(sub.idLokasiInduk, 1);
    expect(biasa.idLokasiInduk, isNull);
  });
}
