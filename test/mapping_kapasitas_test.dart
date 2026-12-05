import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pps_tablet/features/master_blok_lokasi/model/master_blok_lokasi_models.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/view/widgets/lokasi_induk_kode_fields.dart';

MappingLokasi lok({
  String? satuan,
  num? maks,
  int label = 0,
  int qty = 0,
  double berat = 0,
}) => MappingLokasi.fromJson({
  'IdLokasi': 1,
  'Blok': 'U',
  'Enable': true,
  'KapasitasSatuan': satuan,
  'KapasitasMaks': maks,
  'TotalLabel': label,
  'TotalQty': qty,
  'TotalBerat': berat,
});

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('tanpa batasan → null', () {
    expect(kapasitasOf(lok()), isNull);
    expect(kapasitasOf(lok(satuan: 'BOX', maks: 5)), isNull);
  });

  test('isi diambil sesuai satuan, level warna mengikuti persentase', () {
    final k = kapasitasOf(lok(satuan: 'LABEL', maks: 20, label: 18))!;
    expect(k.text, '18 / 20 label');
    expect(k.level, 1); // 90% = hampir penuh

    expect(kapasitasOf(lok(satuan: 'PCS', maks: 100, qty: 10))!.level, 0);

    final kg = kapasitasOf(lok(satuan: 'kg', maks: 1500, berat: 1600.5))!;
    expect(kg.text, '1.600,5 / 1.500 kg');
    expect(kg.lebih, isTrue);
    expect(kg.level, 2);
  });

  test('isian batas: format Indonesia & validasi', () {
    expect(parseKapasitasMaks('1.500'), 1500);
    expect(parseKapasitasMaks('1500,5'), 1500.5);
    expect(parseKapasitasMaks(''), isNull);
    expect(kapasitasError(null, ''), isNull);
    expect(kapasitasError('LABEL', '0'), isNotNull);
    expect(kapasitasError('LABEL', '2,5'), contains('bilangan bulat'));
    expect(kapasitasError('KG', '2,5'), isNull);
  });

  test('master: kapasitas dibaca dan ditampilkan', () {
    final row = LokasiRow.fromJson({
      'IdLokasi': 1,
      'Blok': 'U',
      'KapasitasSatuan': 'LABEL',
      'KapasitasMaks': 20,
    });
    expect(row.kapasitasText, 'Maks 20 label');
    expect(row.toMappingLokasi().kapasitasMaks, 20);
    expect(LokasiRow.fromJson({'IdLokasi': 2, 'Blok': 'U'}).kapasitasText, '');
  });

  testWidgets('pilih satuan memunculkan isian batas', (tester) async {
    String? satuan;
    final ctrl = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => KapasitasLokasiField(
              satuan: satuan,
              onSatuanChanged: (v) => setState(() => satuan = v),
              maksController: ctrl,
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('lokasi-kapasitas-maks')), findsNothing);
    expect(find.text('Tanpa batasan'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lokasi-kapasitas-satuan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jumlah label').last);
    await tester.pumpAndSettle();

    expect(satuan, 'LABEL');
    expect(find.byKey(const ValueKey('lokasi-kapasitas-maks')), findsOneWidget);
  });
}
