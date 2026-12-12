import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/master_blok_lokasi/lokasi_label_pdf.dart';
import 'package:pps_tablet/features/master_blok_lokasi/lokasi_label_tree.dart';
import 'package:pps_tablet/features/master_blok_lokasi/model/master_blok_lokasi_models.dart';
import 'package:pps_tablet/features/master_blok_lokasi/view/lokasi_bulk_print_dialog.dart';

LokasiRow row(int id, String kode, {int? induk}) => LokasiRow(
  idLokasi: id,
  blok: 'A',
  description: '',
  enable: true,
  kodeLokasi: kode,
  idLokasiInduk: induk,
);

void main() {
  // A01 ─┬ A01-2 ── A01-2a
  //      └ A01-1
  // A02 (lain induk), A03 menunjuk induk yang tidak ada
  final a01 = row(1, 'A01');
  final a011 = row(3, 'A01-1', induk: 1);
  final a012 = row(2, 'A01-2', induk: 1);
  final a012a = row(4, 'A01-2a', induk: 2);
  final a02 = row(5, 'A02');
  final a03 = row(6, 'A03', induk: 99);
  final all = [a012a, a02, a012, a01, a03, a011];

  group('lokasiWithDescendants', () {
    test('induk dulu, lalu sublokasi bertingkat urut kode', () {
      expect(
        lokasiWithDescendants(a01, all).map((r) => r.label),
        ['A01', 'A01-1', 'A01-2', 'A01-2a'],
      );
    });

    test('lokasi tanpa sublokasi = hanya dirinya', () {
      expect(lokasiWithDescendants(a02, all).map((r) => r.label), ['A02']);
    });

    test('mulai dari sublokasi hanya mengambil turunannya', () {
      expect(
        lokasiWithDescendants(a012, all).map((r) => r.label),
        ['A01-2', 'A01-2a'],
      );
    });

    test('data siklik tidak membuat loop tak berujung', () {
      final x = row(10, 'X', induk: 11);
      final y = row(11, 'Y', induk: 10);
      expect(lokasiWithDescendants(x, [x, y]).map((r) => r.label), [
        'X',
        'Y',
      ]);
      expect(lokasiDepth(x, [x, y]), 1);
    });
  });

  test('lokasiDepth', () {
    expect(lokasiDepth(a01, all), 0);
    expect(lokasiDepth(a011, all), 1);
    expect(lokasiDepth(a012a, all), 2);
    expect(lokasiDepth(a03, all), 0); // induk tidak ada di blok
  });

  group('buildLokasiLabelA4Pdf', () {
    test('menghasilkan PDF valid', () async {
      final bytes = await buildLokasiLabelA4Pdf([a01, a011]);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('lebih dari 21 label -> halaman kedua', () async {
      final rows = [for (var i = 0; i < 22; i++) row(100 + i, 'L$i')];
      final one = await buildLokasiLabelA4Pdf(rows.take(21).toList());
      final two = await buildLokasiLabelA4Pdf(rows);
      String s(List<int> b) => String.fromCharCodes(b);
      int pages(List<int> b) =>
          RegExp(r'/Type\s*/Page[^s]').allMatches(s(b)).length;
      expect(pages(one), 1);
      expect(pages(two), 2);
    });
  });

  group('LokasiBulkPrintDialog', () {
    Future<LokasiBulkPrintRequest?> open(
      WidgetTester tester,
      Future<void> Function() interact,
    ) async {
      LokasiBulkPrintRequest? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await LokasiBulkPrintDialog.show(
                  ctx,
                  title: 'Cetak label A01 + sublokasi',
                  rows: lokasiWithDescendants(a01, all),
                  depthOf: (r) => lokasiDepth(r, all),
                  thermalPrinterName: 'XP-80 Gudang',
                );
              },
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
      await interact();
      return result;
    }

    testWidgets('default thermal, semua label tercentang', (tester) async {
      final r = await open(tester, () async {
        expect(find.text('Cetak 4 label'), findsOneWidget);
        expect(find.textContaining('XP-80 Gudang'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('lokasi-bulk-submit')));
        await tester.pumpAndSettle();
      });
      expect(r!.output, LokasiPrintOutput.thermal);
      expect(r.rows.map((e) => e.label), [
        'A01',
        'A01-1',
        'A01-2',
        'A01-2a',
      ]);
    });

    testWidgets('lewati satu label + pilih PDF A4', (tester) async {
      final r = await open(tester, () async {
        await tester.tap(find.byKey(const ValueKey('lokasi-bulk-3')));
        await tester.pump();
        await tester.tap(find.text('PDF A4'));
        await tester.pump();
        expect(find.text('Buat PDF (3 label)'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('lokasi-bulk-submit')));
        await tester.pumpAndSettle();
      });
      expect(r!.output, LokasiPrintOutput.a4);
      expect(r.rows.map((e) => e.label), ['A01', 'A01-2', 'A01-2a']);
    });

    testWidgets('semua dikosongkan -> tombol cetak nonaktif', (tester) async {
      await open(tester, () async {
        await tester.tap(find.byKey(const ValueKey('lokasi-bulk-toggle-all')));
        await tester.pump();
        final btn = tester.widget<ButtonStyleButton>(
          find.byKey(const ValueKey('lokasi-bulk-submit')),
        );
        expect(btn.onPressed, isNull);
      });
    });
  });
}
