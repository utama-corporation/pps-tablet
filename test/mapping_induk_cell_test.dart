import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pps_tablet/core/network/api_client.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/repository/mapping_repository.dart';
import 'package:pps_tablet/features/mapping/view/mapping_lokasi_screen.dart';

MappingLokasi lok(int id, String kode, {int? induk, int label = 0, String? satuan, num? maks}) =>
    MappingLokasi.fromJson({
      'IdLokasi': id,
      'Blok': 'U',
      'Enable': true,
      'KodeLokasi': kode,
      'IdLokasiInduk': induk,
      'TotalLabel': label,
      'KapasitasSatuan': satuan,
      'KapasitasMaks': maks,
    });

class FakeMappingRepo extends MappingRepository {
  FakeMappingRepo(this.lokasi, this.cells) : super(api: ApiClient());
  final List<MappingLokasi> lokasi;
  final List<Map<String, dynamic>> cells;

  @override
  Future<List<MappingLokasi>> fetchLokasiByBlok(String blok) async => lokasi;

  @override
  Future<Map<String, dynamic>?> fetchLayout(String blok) async =>
      {'rows': 4, 'cols': 6, 'cells': cells};
}

Map<String, dynamic> cell(int row, int col, int id, {int rs = 1, int cs = 1}) => {
      'row': row,
      'col': col,
      'cellType': 'lokasi',
      'idLokasi': id,
      'rowSpan': rs,
      'colSpan': cs,
    };

Future<void> pumpMap(WidgetTester tester, FakeMappingRepo repo) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: MappingLokasiScreen(blok: 'U', namaWarehouse: 'WH', repository: repo),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('jumlah kolom/baris kotak sublokasi mengikuti ukuran', () {
    expect(sublokasiGridColumns(190), 3);
    expect(sublokasiGridColumns(40), 1);
    expect(sublokasiGridRows(70), 2);
    expect(sublokasiGridColumns(60, mini: true), 2);
    expect(sublokasiGridRows(32, mini: true), 2);
  });

  final list = [
    lok(1, 'U1', label: 2, satuan: 'LABEL', maks: 60),
    lok(83, 'U1_A', induk: 1, label: 18, satuan: 'LABEL', maks: 20),
    lok(84, 'U1_B', induk: 1, label: 5),
    lok(2, 'U2', label: 3),
  ];

  testWidgets('induk besar: kode jadi judul, sublokasi di bawahnya', (tester) async {
    await pumpMap(tester, FakeMappingRepo(list, [cell(0, 0, 1, rs: 3, cs: 3), cell(0, 4, 2)]));

    expect(find.byKey(const ValueKey('induk-cell-1')), findsOneWidget);
    expect(find.text('U1'), findsOneWidget);
    expect(find.text('· 2 sub'), findsOneWidget);
    expect(find.text('25 label'), findsOneWidget); // 2 + 18 + 5
    expect(find.byKey(const ValueKey('sub-tile-1')), findsOneWidget); // umum
    expect(find.text('U1 (umum)'), findsOneWidget);
    expect(find.byKey(const ValueKey('sub-tile-83')), findsOneWidget);
    expect(find.text('18 / 20 label'), findsOneWidget);
    expect(find.byKey(const ValueKey('sub-tile-84')), findsOneWidget);
    // Lokasi biasa tetap tampilan lama.
    expect(find.byKey(const ValueKey('induk-cell-2')), findsNothing);
    expect(find.text('U2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('induk 1×1: judul ringkas + chip sublokasi', (tester) async {
    await pumpMap(tester, FakeMappingRepo(list, [cell(0, 0, 1)]));
    expect(find.byKey(const ValueKey('induk-cell-1')), findsOneWidget);
    expect(find.text('U1'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    // Kotak 1×1 hanya muat satu chip: chip pertama + "+N".
    expect(find.byKey(const ValueKey('sub-tile-more-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sublokasi tidak muat → "+N lainnya"', (tester) async {
    final many = [
      lok(1, 'U1'),
      for (var i = 0; i < 12; i++) lok(100 + i, 'U1_$i', induk: 1, label: 1),
    ];
    await pumpMap(tester, FakeMappingRepo(many, [cell(0, 0, 1, rs: 2, cs: 2)]));
    expect(find.byKey(const ValueKey('induk-cell-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('sub-tile-more-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
