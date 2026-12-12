import 'package:flutter/material.dart';

import '../lokasi_label_pdf.dart';
import '../model/master_blok_lokasi_models.dart';

/// Tujuan cetak massal label lokasi.
enum LokasiPrintOutput {
  /// Satu stiker per label lewat printer label (Bluetooth / jaringan).
  thermal,

  /// PDF A4 grid label, dibuka di dialog cetak Android.
  a4,
}

/// Pilihan operator dari [LokasiBulkPrintDialog].
class LokasiBulkPrintRequest {
  const LokasiBulkPrintRequest(this.rows, this.output);
  final List<LokasiRow> rows;
  final LokasiPrintOutput output;
}

/// Dialog cetak label lokasi massal: daftar label (bisa dicentang/dilewati,
/// sublokasi diindentasi di bawah induknya) + pilihan Thermal / PDF A4.
class LokasiBulkPrintDialog extends StatefulWidget {
  const LokasiBulkPrintDialog({
    super.key,
    required this.title,
    required this.rows,
    this.depthOf,
    this.thermalPrinterName,
  });

  final String title;

  /// Urutan cetak (induk dulu, lalu sublokasi).
  final List<LokasiRow> rows;

  /// Kedalaman sublokasi untuk indentasi; null = rata.
  final int Function(LokasiRow row)? depthOf;

  /// Printer thermal tersimpan di device (null = akan diminta memilih).
  final String? thermalPrinterName;

  static Future<LokasiBulkPrintRequest?> show(
    BuildContext context, {
    required String title,
    required List<LokasiRow> rows,
    int Function(LokasiRow row)? depthOf,
    String? thermalPrinterName,
  }) => showDialog<LokasiBulkPrintRequest>(
    context: context,
    builder: (_) => LokasiBulkPrintDialog(
      title: title,
      rows: rows,
      depthOf: depthOf,
      thermalPrinterName: thermalPrinterName,
    ),
  );

  @override
  State<LokasiBulkPrintDialog> createState() => _LokasiBulkPrintDialogState();
}

class _LokasiBulkPrintDialogState extends State<LokasiBulkPrintDialog> {
  late final Set<int> _checked = {for (final r in widget.rows) r.idLokasi};
  LokasiPrintOutput _output = LokasiPrintOutput.thermal;

  List<LokasiRow> get _selected =>
      widget.rows.where((r) => _checked.contains(r.idLokasi)).toList();

  @override
  Widget build(BuildContext context) {
    final n = _selected.length;
    final allChecked = n == widget.rows.length;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$n dari ${widget.rows.length} label dipilih',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: const ValueKey('lokasi-bulk-toggle-all'),
                  onPressed: () => setState(() {
                    if (allChecked) {
                      _checked.clear();
                    } else {
                      _checked.addAll(widget.rows.map((r) => r.idLokasi));
                    }
                  }),
                  child: Text(allChecked ? 'Kosongkan' : 'Pilih semua'),
                ),
              ],
            ),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 300),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in widget.rows)
                      CheckboxListTile(
                        key: ValueKey('lokasi-bulk-${r.idLokasi}'),
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.only(
                          left: 8 + 20.0 * (widget.depthOf?.call(r) ?? 0),
                          right: 8,
                        ),
                        value: _checked.contains(r.idLokasi),
                        onChanged: (v) => setState(() {
                          v == true
                              ? _checked.add(r.idLokasi)
                              : _checked.remove(r.idLokasi);
                        }),
                        title: Text(
                          lokasiLabelKode(r),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: r.description.isEmpty
                            ? null
                            : Text(r.description, maxLines: 1),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Cetak ke', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<LokasiPrintOutput>(
              segments: const [
                ButtonSegment(
                  value: LokasiPrintOutput.thermal,
                  icon: Icon(Icons.print_outlined),
                  label: Text('Thermal'),
                ),
                ButtonSegment(
                  value: LokasiPrintOutput.a4,
                  icon: Icon(Icons.picture_as_pdf_outlined),
                  label: Text('PDF A4'),
                ),
              ],
              selected: {_output},
              onSelectionChanged: (s) => setState(() => _output = s.first),
            ),
            const SizedBox(height: 8),
            Text(
              _output == LokasiPrintOutput.thermal
                  ? (widget.thermalPrinterName == null
                        ? 'Satu stiker per label. Printer dipilih saat cetak.'
                        : 'Satu stiker per label ke ${widget.thermalPrinterName}. '
                              'Kalau gagal, bisa pilih printer lain.')
                  : 'Grid $lokasiA4Cols×$lokasiA4Rows per halaman A4 '
                        '(${(n / (lokasiA4Cols * lokasiA4Rows)).ceil()} halaman). '
                        'Bisa dicetak ke printer kantor atau disimpan sebagai PDF.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton.icon(
          key: const ValueKey('lokasi-bulk-submit'),
          onPressed: n == 0
              ? null
              : () => Navigator.pop(
                  context,
                  LokasiBulkPrintRequest(_selected, _output),
                ),
          icon: Icon(
            _output == LokasiPrintOutput.thermal
                ? Icons.print
                : Icons.picture_as_pdf,
          ),
          label: Text(
            _output == LokasiPrintOutput.thermal
                ? 'Cetak $n label'
                : 'Buat PDF ($n label)',
          ),
        ),
      ],
    );
  }
}
