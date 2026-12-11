import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/mobile/features/mapping_v2/model/mapping_v2_lokasi_tree.dart';
import 'package:pps_tablet/mobile/features/mapping_v2/model/mapping_v2_models.dart';
import 'package:pps_tablet/mobile/features/mapping_v2/view/mapping_v2_scan_screen.dart';

MappingV2Lokasi lok(
  int id, {
  int? induk,
  String kode = '',
  int label = 0,
  double qty = 0,
  double berat = 0,
  String? kapSatuan,
  double? kapMaks,
}) => MappingV2Lokasi(
  idLokasi: id,
  blok: 'U',
  description: null,
  enable: true,
  jenisList: const [],
  totalLabel: label,
  totalQty: qty,
  totalBerat: berat,
  kodeLokasi: kode,
  idLokasiInduk: induk,
  kapasitasSatuan: kapSatuan,
  kapasitasMaks: kapMaks,
);

void main() {
  group('MappingV2Lokasi parse kuota', () {
    MappingV2Lokasi parse(Map<String, dynamic> extra) =>
        MappingV2Lokasi.fromJson({
          'IdLokasi': 36,
          'Blok': 'U',
          'Enable': true,
          'KodeLokasi': 'U1_J',
          'IdLokasiInduk': 1,
          ...extra,
        });

    test('KapasitasSatuan/KapasitasMaks terbaca bersama Blok/IdLokasi', () {
      final l = parse({'KapasitasSatuan': 'LABEL', 'KapasitasMaks': 20});
      expect(l.blok, 'U');
      expect(l.idLokasi, 36);
      expect(l.kodeLokasi, 'U1_J');
      expect(l.kapasitasSatuan, 'LABEL');
      expect(l.kapasitasMaks, 20);
    });

    test('satuan tak dikenal / maks kosong dianggap tanpa batasan', () {
      expect(parse({'KapasitasSatuan': 'DUS', 'KapasitasMaks': 5}).kapasitasSatuan, isNull);
      expect(mappingV2KapasitasOf(parse(const {})), isNull);
      expect(
        mappingV2KapasitasOf(parse({'KapasitasSatuan': 'KG', 'KapasitasMaks': 0})),
        isNull,
      );
    });
  });

  group('mappingV2KapasitasOf', () {
    test('teks & level mengikuti isi per satuan', () {
      final l = lok(1, label: 18, kapSatuan: 'LABEL', kapMaks: 20);
      final k = mappingV2KapasitasOf(l)!;
      expect(k.text, '18 / 20 label');
      expect(k.level, 1); // 90%
      expect(k.penuh, isFalse);
    });

    test('penuh/lebih pada >= 100%', () {
      final penuh = mappingV2KapasitasOf(
        lok(1, label: 20, kapSatuan: 'LABEL', kapMaks: 20),
      )!;
      expect(penuh.level, 2);
      expect(penuh.penuh, isTrue);
      expect(penuh.lebih, isFalse);

      final lebih = mappingV2KapasitasOf(
        lok(1, qty: 25, kapSatuan: 'PCS', kapMaks: 20),
      )!;
      expect(lebih.text, '25 / 20 pcs');
      expect(lebih.lebih, isTrue);
      expect(lebih.rasio, 1.25);
    });

    test('total rollup dipakai untuk kuota header grup', () {
      final l = lok(1, label: 2, kapSatuan: 'LABEL', kapMaks: 60);
      final k = mappingV2KapasitasOf(l, totalLabel: 25)!;
      expect(k.terisi, 25);
      expect(k.text, '25 / 60 label');
      expect(k.level, 0);
    });
  });

  group('flattenMappingV2LokasiTree', () {
    final items = [
      lok(1, kode: 'U1', label: 2, qty: 4, berat: 10),
      lok(2, induk: 1, kode: 'U1_A', label: 3, qty: 6, berat: 15),
      lok(3, induk: 1, kode: 'U1_B', label: 5, qty: 10, berat: 25),
      lok(4, kode: 'U2', label: 7),
      lok(5, induk: 99, kode: 'UX', label: 1),
    ];

    test('header grup, (umum), lalu sublokasi; rollup benar', () {
      final rows = flattenMappingV2LokasiTree(items);
      expect(rows.map((r) => r.lokasi.idLokasi), [1, 1, 2, 3, 4, 5]);
      expect(rows.map((r) => r.depth), [0, 1, 1, 1, 0, 0]);
      expect(rows[0].isGroupHeader, isTrue);
      expect(rows[0].rollupLabel, 10);
      expect(rows[0].rollupQty, 20);
      expect(rows[0].rollupBerat, 50);
      expect(rows[0].descendantCount, 2);
      expect(rows[1].isUmum, isTrue);
      expect(rows[1].rollupLabel, 2); // isi induk sendiri
      expect(rows[2].isGroupHeader, isFalse);
      expect(rows[4].isGroupHeader, isFalse); // tanpa sublokasi = leaf biasa
    });

    test('induk diciutkan: hanya header', () {
      final rows = flattenMappingV2LokasiTree(items, collapsedParentIds: {1});
      expect(rows.map((r) => r.lokasi.idLokasi), [1, 4, 5]);
      expect(rows.first.isGroupHeader, isTrue);
    });

    test('filter pencarian mempertahankan konteks grup', () {
      final all = flattenMappingV2LokasiTree(items);
      final bySub = filterMappingV2LokasiTreeRows(
        all,
        (l) => l.label == 'U1_B',
      );
      expect(bySub.map((r) => r.lokasi.idLokasi), [1, 1, 3]);
      expect(bySub[1].isUmum, isTrue);

      final byParent = filterMappingV2LokasiTreeRows(
        all,
        (l) => l.label == 'U1',
      );
      expect(byParent.map((r) => r.lokasi.idLokasi), [1, 1]);
    });
  });

  group('MappingV2Label.quantityDisplay', () {
    MappingV2Label lab(
      String kategori,
      String uom, {
      double qty = 0,
      double berat = 0,
    }) => MappingV2Label.fromJson({
      'LabelCode': 'X.1',
      'Kategori': kategori,
      'NamaUOM': uom,
      'Qty': qty,
      'Berat': berat,
      'Blok': 'U',
      'IdLokasi': 1,
      'Prefix': 'X',
      'IdJenis': 1,
      'NamaJenis': 'Jenis',
    });

    test('kategori PCS selain Furniture/Barang Jadi tetap tampil pcs', () {
      expect(lab('Barang Dagang', 'PCS', qty: 5).quantityDisplay, '5 pcs');
      expect(lab('Bahan Pendukung', 'PCS', qty: 25).quantityDisplay, '25 pcs');
    });

    test('kategori KG: berat kg + jumlah sak bila Qty > 1', () {
      expect(
        lab('Washing', 'KG', qty: 22, berat: 545).quantityDisplay,
        '22 sak · 545 kg',
      );
      // Qty=1 pada kategori seheader (Gilingan) tidak ditampilkan sebagai sak.
      expect(lab('Gilingan', 'KG', qty: 1, berat: 80).quantityDisplay, '80 kg');
    });

    test('PCS dengan berat ikut ditampilkan keduanya', () {
      expect(
        lab('Furniture WIP', 'PCS', qty: 10, berat: 2.5).quantityDisplay,
        '10 pcs · 2.5 kg',
      );
      expect(lab('Furniture WIP', 'PCS', qty: 100).quantityDisplay, '100 pcs');
    });
  });

  group('mappingV2QuantityText (kartu lokasi & header grup)', () {
    test('lokasi KG: total sak + kg', () {
      expect(
        mappingV2QuantityText(qty: 22, berat: 545, uom: 'KG'),
        '22 sak · 545 kg',
      );
      expect(
        mappingV2QuantityText(qty: 1, berat: 80, uom: 'KG'),
        '80 kg',
      );
    });

    test('lokasi PCS: pcs (+kg bila ada berat)', () {
      expect(mappingV2QuantityText(qty: 100, berat: 0, uom: 'PCS'), '100 pcs');
      expect(
        mappingV2QuantityText(qty: 10, berat: 2.5, uom: 'PCS'),
        '10 pcs · 2.5 kg',
      );
    });

    test('rollup pcs tanpa satuan eksplisit tidak menjadi kg (kasus 22+1 pcs)', () {
      // Jenis induk kosong -> uom '' diinfer dari data: berat 0 berarti pcs.
      expect(mappingV2QuantityText(qty: 23, berat: 0, uom: ''), '23 pcs');
      // Cabang KG tanpa berat pun tidak boleh memakai label kg untuk qty.
      expect(mappingV2QuantityText(qty: 23, berat: 0, uom: 'KG'), '23 sak');
      expect(
        mappingV2QuantityText(qty: 22, berat: 545, uom: ''),
        '22 sak · 545 kg',
      );
    });
  });

  group('mappingV2ScanSuccessMessage', () {
    test('backend lama (pesan Blok+Id): diganti KodeLokasi header scan', () {
      final msg = mappingV2ScanSuccessMessage(
        backendMessage: 'Lokasi label BA.1 berhasil diupdate ke U36',
        afterBlok: 'U',
        afterIdLokasi: 36,
        widgetKodeLokasi: 'U1_J',
      );
      expect(msg, 'Lokasi label BA.1 berhasil diupdate ke U1_J');
    });

    test('backend baru (pesan sudah berkode): tidak berubah', () {
      final msg = mappingV2ScanSuccessMessage(
        backendMessage: 'Lokasi label BA.1 berhasil diupdate ke U1_J',
        afterBlok: 'U',
        afterIdLokasi: 36,
        afterKodeLokasi: 'U1_J',
        widgetKodeLokasi: 'U1_J',
      );
      expect(msg, 'Lokasi label BA.1 berhasil diupdate ke U1_J');
    });

    test('tanpa kode di mana pun: pesan backend apa adanya', () {
      final msg = mappingV2ScanSuccessMessage(
        backendMessage: 'Lokasi label BA.1 berhasil diupdate ke U36',
        afterBlok: 'U',
        afterIdLokasi: 36,
      );
      expect(msg, 'Lokasi label BA.1 berhasil diupdate ke U36');
    });
  });
}
