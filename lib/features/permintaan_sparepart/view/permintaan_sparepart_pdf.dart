import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../model/permintaan_sparepart.dart';

String _tgl(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : DateFormat('dd/MM/yyyy').format(d);
}

/// PDF "Form Permintaan Sparepart Kabinet" (A5 landscape), mengikuti form
/// kertas: kepala dokumen, tabel barang, dan tiga kolom tanda tangan
/// (Dibuat oleh Admin Gudang, Diserahkan Stock Controller, Diterima).
Future<Uint8List> buildPermintaanSparepartPdf(PermintaanSparepart p) async {
  final doc = pw.Document(title: p.noPermintaan);
  const small = pw.TextStyle(fontSize: 9);
  final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

  pw.Widget field(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Row(
      children: [
        pw.SizedBox(width: 70, child: pw.Text(label, style: small)),
        pw.Text(': ', style: small),
        pw.Expanded(child: pw.Text(value.isEmpty ? '-' : value, style: bold)),
      ],
    ),
  );

  pw.Widget cell(String t, {bool head = false, pw.TextAlign? align}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(t, style: head ? bold : small, textAlign: align),
      );

  pw.Widget sign(String title, String role, String name) => pw.Expanded(
    child: pw.Column(
      children: [
        pw.Text(title, style: small),
        pw.SizedBox(height: 36),
        pw.Text(name.isEmpty ? '(..................)' : name, style: bold),
        pw.Container(width: 100, height: 0.5, color: PdfColors.black),
        pw.SizedBox(height: 2),
        pw.Text(role, style: small),
      ],
    ),
  );

  final status = switch (p.status) {
    SparepartStatus.menunggu => 'BELUM DISETUJUI',
    SparepartStatus.ditolak => 'DITOLAK',
    _ => '',
  };

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  'FORM PERMINTAAN SPAREPART KABINET',
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              if (status.isNotEmpty)
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.red, width: 1),
                  ),
                  child: pw.Text(
                    status,
                    style: pw.TextStyle(
                      fontSize: 9,
                      color: PdfColors.red,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  children: [
                    field('No', p.noPermintaan),
                    field('Tanggal', _tgl(p.tanggal)),
                    field('Customer', p.namaPembeli),
                  ],
                ),
              ),
              pw.SizedBox(width: 16),
              pw.Expanded(
                child: pw.Column(
                  children: [
                    field('Keperluan', 'RETUR'),
                    field('No retur', p.noRetur),
                    field('Keterangan', p.keterangan),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(width: 0.5),
            columnWidths: const {
              0: pw.FixedColumnWidth(24),
              1: pw.FlexColumnWidth(4),
              2: pw.FixedColumnWidth(36),
              3: pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell('No', head: true, align: pw.TextAlign.center),
                  cell('Nama barang', head: true),
                  cell('Qty', head: true, align: pw.TextAlign.center),
                  cell('Keterangan', head: true),
                ],
              ),
              for (final (i, it) in p.items.indexed)
                pw.TableRow(
                  children: [
                    cell('${i + 1}', align: pw.TextAlign.center),
                    cell(it.nama),
                    cell('${it.qty}', align: pw.TextAlign.center),
                    cell(it.remark),
                  ],
                ),
            ],
          ),
          pw.Spacer(),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              sign('Dibuat oleh', 'Admin Gudang', p.createBy),
              sign('Diserahkan', 'Stock Controller', p.diserahkanBy),
              sign('Diterima', 'Penerima', p.namaPenerima),
            ],
          ),
          if (p.approvedBy.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text('Disetujui sistem oleh ${p.approvedBy}', style: small),
          ],
        ],
      ),
    ),
  );
  return doc.save();
}
