import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/repository/mapping_repository.dart';
import 'package:pps_tablet/features/mapping/view/widgets/jenis_pair_list_editor.dart';
import 'package:pps_tablet/features/mapping/view/widgets/lokasi_induk_kode_fields.dart';
import 'package:pps_tablet/core/network/api_client.dart';

const Color _primary = Color(0xFF0D47A1);

class EditLokasiDialog extends StatefulWidget {
  final String blok;
  final int idLokasi;
  final String lokasiLabel;
  final String initialKodeLokasi;
  final List<LokasiJenis> initialJenisList;

  /// Induk saat ini (null = bukan sublokasi).
  final int? initialIdLokasiInduk;

  /// Semua lokasi di blok ini, untuk pilihan "Induk Lokasi".
  final List<MappingLokasi> lokasiBlok;

  /// Kapasitas saat ini (null = tanpa batasan).
  final String? initialKapasitasSatuan;
  final double? initialKapasitasMaks;

  const EditLokasiDialog({
    super.key,
    required this.blok,
    required this.idLokasi,
    required this.lokasiLabel,
    this.initialKodeLokasi = '',
    this.initialJenisList = const [],
    this.initialIdLokasiInduk,
    this.lokasiBlok = const [],
    this.initialKapasitasSatuan,
    this.initialKapasitasMaks,
  });

  @override
  State<EditLokasiDialog> createState() => _EditLokasiDialogState();
}

class _EditLokasiDialogState extends State<EditLokasiDialog> {
  final _repo = MappingRepository(api: ApiClient());
  final _editorKey = GlobalKey<JenisPairListEditorState>();

  late final _kodeCtrl = TextEditingController(text: widget.initialKodeLokasi);
  late int? _idInduk = widget.initialIdLokasiInduk;

  late String? _kapSatuan = widget.initialKapasitasSatuan;
  late final _kapCtrl = TextEditingController(
    text: widget.initialKapasitasMaks == null
        ? ''
        : NumberFormat('0.##', 'id_ID').format(widget.initialKapasitasMaks),
  )..addListener(() => setState(() {}));
  String? get _kapError => _kapCtrl.text.trim().isEmpty && _kapSatuan != null
      ? null
      : kapasitasError(_kapSatuan, _kapCtrl.text);
  bool get _kapValid => kapasitasError(_kapSatuan, _kapCtrl.text) == null;
  bool get _kapChanged =>
      _kapSatuan != widget.initialKapasitasSatuan ||
      (_kapSatuan != null &&
          parseKapasitasMaks(_kapCtrl.text) != widget.initialKapasitasMaks);

  /// Calon induk (satu tingkat): lokasi lain di blok ini yang bukan sublokasi.
  late final List<MappingLokasi> _indukOptions =
      indukCandidates(widget.lokasiBlok, widget.idLokasi);
  late final int _jumlahSub =
      jumlahSublokasi(widget.lokasiBlok, widget.idLokasi);
  bool _saving = false;
  String? _error;
  List<JenisPairValue> _pairs = [];

  @override
  void dispose() {
    _kodeCtrl.dispose();
    _kapCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.updateLokasi(widget.blok, widget.idLokasi, {
        'JenisList': _pairs.map((p) => p.toJson()).toList(),
        // Kosong = kembali ke kode default Blok+IdLokasi (diisi server).
        'KodeLokasi': _kodeCtrl.text.trim(),
        // Hanya dikirim bila diubah (induk lama yang nonaktif tidak ikut terhapus).
        if (_idInduk != widget.initialIdLokasiInduk) 'IdLokasiInduk': _idInduk,
        // Hanya dikirim bila diubah; null = tanpa batasan.
        if (_kapChanged) ...{
          'KapasitasSatuan': _kapSatuan,
          'KapasitasMaks':
              _kapSatuan == null ? null : parseKapasitasMaks(_kapCtrl.text),
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _error = e is ApiException ? e.friendlyMessage : e.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.lokasiLabel,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: _primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Edit Lokasi',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text(
                  'Blok ${widget.blok} · ID ${widget.idLokasi}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 11, color: Colors.red.shade700),
                  ),
                ),
              if (_jumlahSub > 0)
                Container(
                  key: const ValueKey('lokasi-induk-info'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Lokasi ini induk dari $_jumlahSub sublokasi, jadi tidak bisa punya induk.',
                    style: const TextStyle(fontSize: 12),
                  ),
                )
              else
                IndukLokasiDropdown(
                  options: _indukOptions,
                  value: _idInduk,
                  onChanged:
                      _saving ? null : (v) => setState(() => _idInduk = v),
                ),
              const SizedBox(height: 12),
              KodeLokasiField(
                controller: _kodeCtrl,
                enabled: !_saving,
                template: kodeLokasiTemplate(
                  blok: widget.blok,
                  idLokasi: widget.idLokasi,
                  induk: widget.lokasiBlok
                      .where((l) => l.idLokasi == _idInduk)
                      .firstOrNull,
                  lokasiBlok: widget.lokasiBlok,
                ),
              ),
              const SizedBox(height: 12),
              KapasitasLokasiField(
                satuan: _kapSatuan,
                onSatuanChanged: (v) => setState(() => _kapSatuan = v),
                maksController: _kapCtrl,
                errorText: _kapError,
              ),
              const SizedBox(height: 12),
              JenisPairListEditor(
                key: _editorKey,
                repository: _repo,
                initial: widget.initialJenisList,
                onChanged: (pairs) => setState(() => _pairs = pairs),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: (!_saving &&
                  _kapValid &&
                  (_editorKey.currentState?.isValid ?? false))
              ? _save
              : null,
          style: FilledButton.styleFrom(backgroundColor: _primary),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}
