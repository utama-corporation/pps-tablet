import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/view/widgets/lokasi_induk_kode_fields.dart';

MappingLokasi lok(int id, String kode, {int? induk}) => MappingLokasi.fromJson({
      'IdLokasi': id,
      'Blok': 'PL1',
      'Enable': true,
      'KodeLokasi': kode,
      'IdLokasiInduk': induk,
    });

/// Susunan sama seperti form: Induk Lokasi → Kode Lokasi (template + Ambil).
class _Harness extends StatefulWidget {
  final TextEditingController ctrl;
  const _Harness(this.ctrl);
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final list = [lok(1, 'PL11'), lok(2, 'PL12'), lok(9, 'PL11A', induk: 1)];
  int? induk;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            IndukLokasiDropdown(
              options: list,
              value: induk,
              onChanged: (v) => setState(() => induk = v),
            ),
            KodeLokasiField(
              controller: widget.ctrl,
              template: kodeLokasiTemplate(
                blok: 'PL1',
                idLokasi: 12,
                induk: list.where((l) => l.idLokasi == induk).firstOrNull,
                lokasiBlok: list,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String templateText(WidgetTester t) =>
    (t.widget(find.byKey(const ValueKey('lokasi-kode-template'))) as Text)
        .textSpan!
        .toPlainText();

void main() {
  testWidgets('kode tidak terisi otomatis; Ambil memakai template induk',
      (t) async {
    final ctrl = TextEditingController();
    await t.pumpWidget(_Harness(ctrl));

    // Tanpa induk: template Blok+Id, kode masih kosong.
    expect(ctrl.text, '');
    expect(templateText(t), 'Template: PL112');

    // Pilih induk PL11 → template jadi sublokasi berikutnya (PL11A sudah dipakai).
    await t.tap(find.byKey(const ValueKey('lokasi-induk')));
    await t.pumpAndSettle();
    await t.tap(find.text('PL11').last);
    await t.pumpAndSettle();
    expect(templateText(t), 'Template: PL11B');
    expect(ctrl.text, '');

    await t.tap(find.byKey(const ValueKey('lokasi-kode-ambil-template')));
    await t.pump();
    expect(ctrl.text, 'PL11B');
    expect(find.text('Dipakai'), findsOneWidget);

    // Kode sendiri tetap boleh.
    await t.enterText(find.byKey(const ValueKey('lokasi-kode')), 'RAK-ATAS');
    await t.pump();
    expect(ctrl.text, 'RAK-ATAS');
    expect(find.text('Ambil'), findsOneWidget);
  });
}
