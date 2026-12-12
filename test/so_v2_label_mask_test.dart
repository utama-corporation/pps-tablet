import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/mobile/features/stock_opname_v2/model/so_v2_models.dart';
import 'package:pps_tablet/mobile/features/stock_opname_v2/view/so_v2_detail_screen.dart';

SoV2LabelRow row(Map<String, dynamic> json) => SoV2LabelRow.fromJson(json);

void main() {
  group('maskSoV2LabelNo', () {
    test('awalan jenis dan 3 digit terakhir tetap terlihat', () {
      expect(maskSoV2LabelNo('B.0000013157'), 'B.•••••••157');
      expect(maskSoV2LabelNo('BF.0000000042'), 'BF.•••••••042');
    });

    test('akhiran pallet dipertahankan', () {
      expect(maskSoV2LabelNo('A.0000002753-7'), 'A.•••••••753-7');
    });

    test('tanpa titik dan nomor pendek', () {
      expect(maskSoV2LabelNo('12345678'), '•••••678');
      expect(maskSoV2LabelNo('B.12'), 'B.•2');
      expect(maskSoV2LabelNo(''), '');
    });
  });

  test('displayValue: belum discan disensor, sudah discan lengkap', () {
    final belum = row({'NoBroker': 'D.0000001234', 'isScanned': false});
    final sudah = row({'NoBroker': 'D.0000005678', 'isScanned': true});
    final palet = row({'NoBahanBaku': 'A.0000002753', 'NoPallet': 7, 'isScanned': 0});
    expect(belum.displayValue, 'D.•••••••234');
    expect(sudah.displayValue, 'D.0000005678');
    expect(palet.displayValue, 'A.•••••••753-7');
    // nomor asli tetap tersedia untuk pencocokan scan
    expect(belum.primaryValue, 'D.0000001234');
  });

  test('saat mencari hanya label sudah discan yang tampil', () {
    final groups = [
      SoV2LabelGroup(
        typeId: 1,
        typeName: 'PP',
        labelCount: 3,
        totalQuantity: 30,
        labels: [
          row({'NoBroker': 'D.1', 'isScanned': true}),
          row({'NoBroker': 'D.2', 'isScanned': false}),
        ],
      ),
      SoV2LabelGroup(
        typeId: 2,
        typeName: 'PE',
        labelCount: 1,
        totalQuantity: 5,
        labels: [row({'NoBroker': 'D.3', 'isScanned': false})],
      ),
    ];
    final visible = soV2SearchVisibleGroups(groups);
    expect(visible.map((g) => g.typeName), ['PP']);
    expect(visible.single.labels.map((l) => l.primaryValue), ['D.1']);
    expect(visible.single.labelCount, 3);
  });
}
