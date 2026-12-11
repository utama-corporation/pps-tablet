import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/stock_opname_v2/model/so_v2_lokasi.dart';

SoV2Lokasi lok(
  int id, {
  int? induk,
  String kode = '',
  int label = 0,
  int scanned = 0,
}) => SoV2Lokasi(
  locationId: id,
  blok: 'U',
  kodeLokasi: kode,
  idLokasiInduk: induk,
  description: '',
  labelCount: label,
  scannedCount: scanned,
  totalWeight: 0,
);

void main() {
  group('SoV2Lokasi parsing IdLokasiInduk', () {
    SoV2Lokasi fromJson(Map<String, dynamic> extra) => SoV2Lokasi.fromJson({
      'locationId': 2,
      'blok': 'U',
      'description': '',
      'labelCount': 0,
      'scannedCount': 0,
      ...extra,
    });

    test('membaca idLokasiInduk/IdLokasiInduk, kosong = null, 0 sah', () {
      expect(fromJson({'idLokasiInduk': 1}).idLokasiInduk, 1);
      expect(fromJson({'IdLokasiInduk': 1}).idLokasiInduk, 1);
      expect(fromJson({'idLokasiInduk': 0}).idLokasiInduk, 0);
      expect(fromJson(const {}).idLokasiInduk, isNull);
    });

    test('copyWith mempertahankan induk (patch realtime)', () {
      final patched = lok(2, induk: 1).copyWith(scannedCount: 3);
      expect(patched.idLokasiInduk, 1);
      expect(patched.scannedCount, 3);
    });
  });

  group('flattenSoV2LokasiTree', () {
    test('induk dengan sublokasi: header, (umum), lalu sublokasi menjorok',
        () {
      final rows = flattenSoV2LokasiTree([
        lok(1, kode: 'U1', label: 2, scanned: 1),
        lok(2, induk: 1, kode: 'U1_A', label: 3, scanned: 3),
        lok(3, induk: 1, kode: 'U1_B', label: 5, scanned: 0),
        lok(4, kode: 'U2', label: 7, scanned: 2),
      ]);

      expect(rows.map((r) => r.lokasi.locationId), [1, 1, 2, 3, 4]);
      expect(rows.map((r) => r.depth), [0, 1, 1, 1, 0]);
      expect(rows[0].isGroupHeader, isTrue);
      expect(rows[0].isUmum, isFalse);
      // Rollup header = isi induk sendiri + semua sublokasi.
      expect(rows[0].rollupLabelCount, 10);
      expect(rows[0].rollupScannedCount, 4);
      expect(rows[0].descendantCount, 2);
      // Baris (umum) = isi induk sendiri, sejajar sublokasi langsung.
      expect(rows[1].isUmum, isTrue);
      expect(rows[1].isGroupHeader, isFalse);
      expect(rows[1].rollupLabelCount, 2);
      expect(rows[1].rollupScannedCount, 1);
      // Sublokasi biasa tetap leaf yang bisa dibuka.
      expect(rows[2].isGroupHeader, isFalse);
      expect(rows[2].isUmum, isFalse);
      expect(rows[3].isGroupHeader, isFalse);
      // Lokasi tanpa sublokasi tetap baris leaf biasa di level atas.
      expect(rows[4].isGroupHeader, isFalse);
    });

    test('induk diciutkan: hanya header, (umum) dan sublokasi disembunyikan',
        () {
      final rows = flattenSoV2LokasiTree(
        [
          lok(1, kode: 'U1', label: 2),
          lok(2, induk: 1, kode: 'U1_A', label: 3),
        ],
        collapsedParentIds: {1},
      );
      expect(rows.map((r) => r.lokasi.locationId), [1]);
      expect(rows.single.isGroupHeader, isTrue);
      expect(rows.single.rollupLabelCount, 5);
    });

    test('tanpa data induk: datar seperti sebelumnya, tidak diketahui terakhir',
        () {
      final rows = flattenSoV2LokasiTree([
        lok(1, kode: 'U1', label: 2),
        lok(0, label: 1),
        lok(2, kode: 'U2', label: 3),
      ]);
      expect(rows.map((r) => r.lokasi.locationId), [1, 2, 0]);
      expect(rows.every((r) => r.depth == 0 && !r.isUmum && !r.isGroupHeader),
          isTrue);
    });

    test('induk hilang dari daftar: sublokasi tampil sebagai lokasi biasa',
        () {
      final rows = flattenSoV2LokasiTree([
        lok(1, kode: 'U1'),
        lok(2, induk: 99, kode: 'UX'),
      ]);
      expect(rows.map((r) => r.lokasi.locationId), [1, 2]);
      expect(rows.every((r) => !r.isGroupHeader && !r.isUmum), isTrue);
    });

    test('data induk berputar tidak hang dan semua lokasi tetap tampil', () {
      final rows = flattenSoV2LokasiTree([
        lok(1, induk: 2),
        lok(2, induk: 1),
      ]);
      expect(rows.map((r) => r.lokasi.locationId).toSet(), {1, 2});
    });
  });

  group('withSoV2LokasiInduk (enrichment dari master Mapping)', () {
    test('melengkapi induk yang kosong, tidak menimpa yang sudah ada', () {
      final enriched = withSoV2LokasiInduk(
        [
          lok(1, kode: 'U1'),
          lok(2, kode: 'U1_A'),
          lok(3, induk: 99, kode: 'UX'),
          lok(0),
        ],
        {1: 0, 2: 1, 3: 1},
      );
      expect(enriched[0].idLokasiInduk, 0); // U1 induknya master 0? tetap terisi
      expect(enriched[1].idLokasiInduk, 1);
      expect(enriched[2].idLokasiInduk, 99); // nilai existing menang
      expect(enriched[3].idLokasiInduk, isNull); // tidak diketahui dilewati
    });

    test('peta kosong mengembalikan daftar yang sama', () {
      final items = [lok(1), lok(2, induk: 1)];
      expect(identical(withSoV2LokasiInduk(items, const {}), items), isTrue);
    });

    test('hasil enrichment langsung bisa di-flatten menjadi hierarki', () {
      final enriched = withSoV2LokasiInduk(
        [
          lok(1, kode: 'U1', label: 2, scanned: 1),
          lok(2, kode: 'U1_A', label: 3, scanned: 3),
        ],
        {2: 1},
      );
      final rows = flattenSoV2LokasiTree(enriched);
      expect(rows.map((r) => r.lokasi.locationId), [1, 1, 2]);
      expect(rows.first.isGroupHeader, isTrue);
      expect(rows[1].isUmum, isTrue);
    });
  });
}
