import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'model/master_blok_lokasi_models.dart';

/// PDF label lokasi (penanda rak) ukuran thermal 80mm: satu lokasi per
/// halaman — QR berisi KodeLokasi dan teks kode besar di bawahnya.
///
/// Isi QR sengaja persis teks KodeLokasi (fallback `Blok+IdLokasi` via
/// [LokasiRow.label] bila kode master kosong) supaya hasil scan cocok
/// apa adanya dengan teks yang tercetak di bawah QR.
Future<Uint8List> buildLokasiLabelPdf(List<LokasiRow> rows) async {
  final doc = pw.Document();
  final mm = PdfPageFormat.mm;
  final format = PdfPageFormat(80 * mm, 55 * mm);

  for (final row in rows) {
    final kode = row.label.trim().isNotEmpty
        ? row.label.trim()
        : '${row.blok}${row.idLokasi}';
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.all(4 * mm),
        build: (_) => pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: kode,
              width: 36 * mm,
              height: 36 * mm,
            ),
            pw.SizedBox(height: 3 * mm),
            pw.Text(
              kode,
              style: pw.TextStyle(
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}
