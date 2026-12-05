import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/repository/mapping_repository.dart';
import 'package:pps_tablet/features/mapping/view/widgets/jenis_pair_list_editor.dart';
import 'package:pps_tablet/features/mapping/view/widgets/lokasi_induk_kode_fields.dart';
import 'package:pps_tablet/core/network/api_client.dart';

const Color _primary = Color(0xFF0D47A1);

class AddLokasiDialog extends StatefulWidget {
  final String blok;
  final String? namaWarehouse;
  final Set<int> existingIds;

  /// Semua lokasi di blok ini (pilihan induk & template kode).
  final List<MappingLokasi> lokasiBlok;

  /// Induk awal, mis. dari menu "Tambah Sublokasi" di sel layout.
  final int? initialIdLokasiInduk;

  const AddLokasiDialog({
    super.key,
    required this.blok,
    this.namaWarehouse,
    this.existingIds = const {},
    this.lokasiBlok = const [],
    this.initialIdLokasiInduk,
  });

  @override
  State<AddLokasiDialog> createState() => _AddLokasiDialogState();
}

class _AddLokasiDialogState extends State<AddLokasiDialog> {
  final _repo = MappingRepository(api: ApiClient());
  late final TextEditingController _idCtrl;
  // Kode tidak diisi otomatis: user ketik sendiri atau tekan "Ambil" template.
  final _kodeCtrl = TextEditingController();
  late int? _idInduk = widget.initialIdLokasiInduk;

  // Kapasitas: null = tanpa batasan (default).
  String? _kapSatuan;
  final _kapCtrl = TextEditingController();
  String? get _kapError => _kapCtrl.text.trim().isEmpty && _kapSatuan != null
      ? null // belum diisi: tombol simpan saja yang nonaktif
      : kapasitasError(_kapSatuan, _kapCtrl.text);
  bool get _kapValid => kapasitasError(_kapSatuan, _kapCtrl.text) == null;

  MappingLokasi? get _induk =>
      widget.lokasiBlok.where((l) => l.idLokasi == _idInduk).firstOrNull;
  final _editorKey = GlobalKey<JenisPairListEditorState>();

  bool _saving = false;
  String? _error;
  List<JenisPairValue> _pairs = [];

  @override
  void initState() {
    super.initState();
    final nextId = widget.existingIds.isEmpty
        ? 1
        : widget.existingIds.reduce((a, b) => a > b ? a : b) + 1;
    _idCtrl = TextEditingController(text: '$nextId');
    _kapCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _kodeCtrl.dispose();
    _kapCtrl.dispose();
    super.dispose();
  }

  int? get _parsedId => int.tryParse(_idCtrl.text.trim());

  bool get _isDuplicate =>
      _parsedId != null && widget.existingIds.contains(_parsedId);

  String? get _idErrorText {
    if (_idCtrl.text.trim().isEmpty) return null;
    if (_parsedId == null || _parsedId! <= 0) return 'ID lokasi tidak valid';
    if (_isDuplicate) return 'ID $_parsedId sudah dipakai lokasi lain';
    return null;
  }

  bool get _isValid {
    final id = _parsedId;
    return id != null &&
        id > 0 &&
        !_isDuplicate &&
        _kapValid &&
        (_editorKey.currentState?.isValid ?? false);
  }

  Future<void> _save() async {
    if (!_isValid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.createLokasi(widget.blok, {
        'IdLokasi': _parsedId,
        'JenisList': _pairs.map((p) => p.toJson()).toList(),
        'Enable': true,
        // Kosong = kode default Blok+IdLokasi (diisi server).
        'KodeLokasi': _kodeCtrl.text.trim(),
        if (_idInduk != null) 'IdLokasiInduk': _idInduk,
        if (_kapSatuan != null) ...{
          'KapasitasSatuan': _kapSatuan,
          'KapasitasMaks': parseKapasitasMaks(_kapCtrl.text),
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
              'Blok ${widget.blok}',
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
                Text(
                  _induk == null
                      ? 'Tambah Lokasi'
                      : 'Tambah Sublokasi di ${_induk!.label}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                if (widget.namaWarehouse?.isNotEmpty == true)
                  Text(
                    widget.namaWarehouse!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey.shade500,
                    ),
                    overflow: TextOverflow.ellipsis,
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
                    style:
                        TextStyle(fontSize: 11, color: Colors.red.shade700),
                  ),
                ),
              // ID Lokasi
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'ID Lokasi',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _idCtrl,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        isDense: true,
                        counterText: '',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide:
                              const BorderSide(color: _primary, width: 2),
                        ),
                        errorBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: Colors.red.shade300),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_idErrorText != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _idErrorText!,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: Colors.red.shade600),
                  ),
                ),
              ] else if (widget.existingIds.isNotEmpty) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'ID disarankan otomatis, boleh diubah',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              IndukLokasiDropdown(
                // Satu tingkat: sublokasi tidak bisa dipilih jadi induk.
                options: indukCandidates(widget.lokasiBlok, null),
                value: _idInduk,
                onChanged: _saving ? null : (v) => setState(() => _idInduk = v),
              ),
              const SizedBox(height: 12),
              KodeLokasiField(
                controller: _kodeCtrl,
                enabled: !_saving,
                template: kodeLokasiTemplate(
                  blok: widget.blok,
                  idLokasi: _parsedId,
                  induk: _induk,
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
                // Dari "Tambah Sublokasi": jenis awal ikut induknya.
                initial: _induk?.jenisList ?? const [],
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
          onPressed: (_isValid && !_saving) ? _save : null,
          style: FilledButton.styleFrom(backgroundColor: _primary),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Text('Tambah'),
        ),
      ],
    );
  }
}
