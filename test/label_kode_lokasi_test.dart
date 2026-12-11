import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/label/bahan_baku/model/bahan_baku_pallet.dart';
import 'package:pps_tablet/features/label/bahan_pend_support/model/bahan_pend_support_header_model.dart';
import 'package:pps_tablet/features/label/barang_dagang/model/barang_dagang_label.dart';
import 'package:pps_tablet/features/label/packing/model/packing_header_model.dart';
import 'package:pps_tablet/features/stock_opname/model/label_detail_model.dart';

void main() {
  group('PackingHeader (template model label)', () {
    PackingHeader parse(Map<String, dynamic> extra) =>
        PackingHeader.fromJson({
          'NoBJ': 'BA.1',
          'DateCreate': '2026-01-01',
          ...extra,
        });

    test('Blok + IdLokasi + KodeLokasi diseleksi bersamaan dari backend', () {
      final h = parse({'Blok': 'U', 'IdLokasi': '83', 'KodeLokasi': 'U1_A'});
      expect(h.blok, 'U');
      expect(h.idLokasi, '83');
      expect(h.kodeLokasi, 'U1_A');
      expect(h.lokasiDisplay, 'U1_A');
      // toJson mempertahankan ketiganya
      final json = h.toJson();
      expect(json['Blok'], 'U');
      expect(json['IdLokasi'], '83');
      expect(json['KodeLokasi'], 'U1_A');
    });

    test('key kodeLokasi huruf kecil juga diterima', () {
      expect(parse({'kodeLokasi': 'U1_A'}).kodeLokasi, 'U1_A');
    });

    test('tanpa KodeLokasi: fallback gabungan Blok+IdLokasi seperti sebelumnya', () {
      final h = parse({'Blok': 'K', 'IdLokasi': '16'});
      expect(h.kodeLokasi, isNull);
      expect(h.lokasiDisplay, 'K16');
    });

    test('lokasi kosong: "-"', () {
      expect(parse(const {}).lokasiDisplay, '-');
    });

    test('copyWith mempertahankan kodeLokasi', () {
      final h = parse({'Blok': 'U', 'IdLokasi': '1', 'KodeLokasi': 'U1'});
      expect(h.copyWith(hasBeenPrinted: 2).kodeLokasi, 'U1');
    });
  });

  group('BarangDagangLabel', () {
    BarangDagangLabel parse(Map<String, dynamic> extra) =>
        BarangDagangLabel.fromJson({
          'NoBarangDagang': 'BD.1',
          'Qty': 10,
          ...extra,
        });

    test('location & lokasiDisplay memprioritaskan KodeLokasi', () {
      final l = parse({'Blok': 'U', 'IdLokasi': '83', 'KodeLokasi': 'U1_A'});
      expect(l.blok, 'U');
      expect(l.idLokasi, '83');
      expect(l.kodeLokasi, 'U1_A');
      expect(l.location, 'U1_A');
      expect(l.lokasiDisplay, 'U1_A');
    });

    test('fallback Blok+IdLokasi, dan "-" bila kosong', () {
      expect(parse({'Blok': 'U', 'IdLokasi': '83'}).lokasiDisplay, 'U83');
      expect(parse(const {}).lokasiDisplay, '-');
      expect(parse(const {}).location, '');
    });
  });

  group('BahanPendukungHeader', () {
    test('getter lokasi memprioritaskan KodeLokasi', () {
      final h = BahanPendukungHeader.fromJson({
        'NoBahanPendukung': 'BP.1',
        'Blok': 'U',
        'IdLokasi': 83,
        'KodeLokasi': 'U1_A',
      });
      expect(h.blok, 'U');
      expect(h.idLokasi, 83);
      expect(h.kodeLokasi, 'U1_A');
      expect(h.lokasi, 'U1_A');
      expect(h.lokasiDisplay, 'U1_A');
    });

    test('tanpa KodeLokasi: fallback seperti sebelumnya', () {
      final h = BahanPendukungHeader.fromJson({
        'NoBahanPendukung': 'BP.1',
        'Blok': 'U',
        'IdLokasi': 83,
      });
      expect(h.lokasi, 'U83');
      expect(BahanPendukungHeader.fromJson(const {}).lokasi, '-');
    });
  });

  group('BahanBakuPallet', () {
    BahanBakuPallet parse(Map<String, dynamic> extra) =>
        BahanBakuPallet.fromJson({...extra});

    test('KodeLokasi tampil, Blok/IdLokasi tetap terisi', () {
      final p = parse({'Blok': 'U', 'IdLokasi': 83, 'KodeLokasi': 'U1_A'});
      expect(p.blok, 'U');
      expect(p.idLokasi, 83);
      expect(p.kodeLokasi, 'U1_A');
      expect(p.lokasiDisplay, 'U1_A');
    });

    test('aturan lama pallet: IdLokasi 0 tanpa blok tetap "-"', () {
      expect(parse({'IdLokasi': 0}).lokasiDisplay, '-');
      expect(parse({'Blok': 'K', 'IdLokasi': 16}).lokasiDisplay, 'K16');
    });
  });

  group('LabelDetailModel (SO lama, tooltip detail)', () {
    test('KodeLokasi menggantikan Blok+IdLokasi di tampilan', () {
      final d = LabelDetailModel.fromJson({
        'Blok': 'U',
        'IdLokasi': 36,
        'KodeLokasi': 'U1_J',
      });
      expect(d.blok, 'U');
      expect(d.idLokasi, '36');
      expect(d.kodeLokasi, 'U1_J');
      expect(d.lokasiDisplay, 'U1_J');
    });

    test('fallback bertahap: Blok+Id, lalu Id saja, lalu "-"', () {
      expect(
        LabelDetailModel.fromJson({'Blok': 'U', 'IdLokasi': 36}).lokasiDisplay,
        'U36',
      );
      // Respons endpoint detail saat ini: hanya IdLokasi.
      expect(LabelDetailModel.fromJson({'IdLokasi': 36}).lokasiDisplay, '36');
      expect(LabelDetailModel.fromJson(const {}).lokasiDisplay, '-');
    });
  });
}
