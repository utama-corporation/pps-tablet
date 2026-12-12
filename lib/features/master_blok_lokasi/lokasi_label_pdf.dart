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
    final kode = lokasiLabelKode(row);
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

/// Teks/isi QR satu label lokasi (sama dengan label thermal).
String lokasiLabelKode(LokasiRow row) => row.label.trim().isNotEmpty
    ? row.label.trim()
    : '${row.blok}${row.idLokasi}';

/// Jumlah kolom × baris label per halaman A4 (kertas stiker 21-up, 70×38mm).
const lokasiA4Cols = 3;
const lokasiA4Rows = 7;

/// PDF A4 berisi grid label lokasi ([lokasiA4Cols] × [lokasiA4Rows] per
/// halaman) untuk dicetak di printer kantor / kertas stiker. Isi QR dan teks
/// sama persis dengan label thermal ([lokasiLabelKode]). Tiap sel diberi garis
/// potong tipis supaya tetap rapi kalau dicetak di kertas biasa.
Future<Uint8List> buildLokasiLabelA4Pdf(List<LokasiRow> rows) async {
  final doc = pw.Document();
  final mm = PdfPageFormat.mm;
  const perPage = lokasiA4Cols * lokasiA4Rows;
  final cellW = 70 * mm;
  final cellH = 38 * mm;
  final cut = PdfColor.fromInt(0xFFBDBDBD);

  pw.Widget cell(LokasiRow? row) => pw.Container(
    width: cellW,
    height: cellH,
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: cut, width: 0.3),
    ),
    alignment: pw.Alignment.center,
    child: row == null
        ? null
        : pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: lokasiLabelKode(row),
                width: 30 * mm,
                height: 30 * mm,
              ),
              pw.SizedBox(width: 3 * mm),
              pw.Container(
                width: 32 * mm,
                child: pw.Text(
                  lokasiLabelKode(row),
                  maxLines: 3,
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
  );

  for (var start = 0; start < rows.length; start += perPage) {
    final page = rows.skip(start).take(perPage).toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.symmetric(vertical: 15.5 * mm),
        build: (_) => pw.Column(
          children: [
            for (var r = 0; r < lokasiA4Rows; r++)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  for (var c = 0; c < lokasiA4Cols; c++)
                    cell(
                      r * lokasiA4Cols + c < page.length
                          ? page[r * lokasiA4Cols + c]
                          : null,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}
