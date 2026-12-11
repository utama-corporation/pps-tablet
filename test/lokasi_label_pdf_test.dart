import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/master_blok_lokasi/lokasi_label_pdf.dart';
import 'package:pps_tablet/features/master_blok_lokasi/model/master_blok_lokasi_models.dart';

LokasiRow row(int id, String blok, {String kode = ''}) => LokasiRow(
  idLokasi: id,
  blok: blok,
  description: '',
  enable: true,
  kodeLokasi: kode,
);

void main() {
  test('menghasilkan PDF valid untuk label lokasi', () async {
    final bytes = await buildLokasiLabelPdf([row(41, 'U', kode: 'U40_A')]);
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('label massal (multi-halaman) lebih besar dari satu label', () async {
    final single = await buildLokasiLabelPdf([row(41, 'U', kode: 'U40_A')]);
    final multi = await buildLokasiLabelPdf([
      row(41, 'U', kode: 'U40_A'),
      row(16, 'K'), // kode kosong -> fallback Blok+Id pada label
    ]);
    expect(multi.length, greaterThan(single.length));
  });
}
