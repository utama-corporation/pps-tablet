import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_error.dart';
import '../model/permintaan_sparepart.dart';
import '../repository/permintaan_sparepart_repository.dart';

/// Dialog buat permintaan sparepart dari retur DIGANTI, atau perbaiki
/// permintaan yang ditolak ([existing] diisi). Item dan qty diambil dari
/// item retur; qty dibatasi sisa pcs yang belum diminta/dipickup.
/// Mengembalikan permintaan yang tersimpan, atau null bila dibatalkan.
class PermintaanSparepartFormDialog extends StatefulWidget {
  final PermintaanSparepartRepository repository;
  final String noRetur;
  final PermintaanSparepart? existing;

  const PermintaanSparepartFormDialog({
    super.key,
    required this.repository,
    required this.noRetur,
    this.existing,
  });

  static Future<PermintaanSparepart?> show(
    BuildContext context, {
    required PermintaanSparepartRepository repository,
    required String noRetur,
    PermintaanSparepart? existing,
  }) => showDialog<PermintaanSparepart>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PermintaanSparepartFormDialog(
      repository: repository,
      noRetur: noRetur,
      existing: existing,
    ),
  );

  @override
  State<PermintaanSparepartFormDialog> createState() =>
      _PermintaanSparepartFormDialogState();
}

class _PermintaanSparepartFormDialogState
    extends State<PermintaanSparepartFormDialog> {
  final _keterangan = TextEditingController();
  final _search = TextEditingController();
  final Map<int, int> _qty = {};
  final Map<int, TextEditingController> _qtyCtrls = {};
  Map<int, int> _initialQty = const {};
  String _initialKeterangan = '';
  ReturSparepartInfo? _info;
  String _loadError = '';
  String _saveError = '';
  bool _saving = false;
  String _query = '';

  bool get _isEdit => widget.existing != null;

  static bool _sameQty(Map<int, int> a, Map<int, int> b) {
    final keys = {...a.keys, ...b.keys};
    for (final k in keys) {
      if ((a[k] ?? 0) != (b[k] ?? 0)) return false;
    }
    return true;
  }

  bool get _isDirty =>
      _keterangan.text != _initialKeterangan || !_sameQty(_qty, _initialQty);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _keterangan.text = e.keterangan;
      for (final it in e.items) {
        _qty[it.idItem] = it.qty;
      }
    }
    _initialQty = Map.of(_qty);
    _initialKeterangan = _keterangan.text;
    _load();
  }

  @override
  void dispose() {
    _keterangan.dispose();
    _search.dispose();
    for (final ctrl in _qtyCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = '');
    try {
      final info = await widget.repository.retur(widget.noRetur);
      if (!mounted) return;
      setState(() {
        _info = info;
        // qty lama bisa melebihi sisa terkini; potong ke batas item.
        final byId = {for (final i in info.items) i.idItem: i};
        _qty.removeWhere((id, _) => !byId.containsKey(id));
        _qty.updateAll((id, q) => q.clamp(0, maxFor(byId[id]!)));
        // Snapshot awal diambil setelah pemotongan agar batas yang berubah
        // di server tidak dianggap sebagai perubahan pengguna.
        _initialQty = Map.of(_qty);
        _initialKeterangan = _keterangan.text;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = apiErrorMessage(e));
    }
  }

  /// Batas qty item: sisa dari server, ditambah qty milik permintaan ini
  /// sendiri bila masih MENUNGGU (server menghitungnya sebagai terikat).
  int maxFor(ReturSparepartItem item) {
    final e = widget.existing;
    final own = e != null && e.status == SparepartStatus.menunggu
        ? e.items
              .where((i) => i.idItem == item.idItem)
              .fold(0, (s, i) => s + i.qty)
        : 0;
    return item.sisaPcs + own;
  }

  int get _total => _qty.values.fold(0, (s, v) => s + v);
  int get _selectedCount => _qty.values.where((v) => v > 0).length;

  TextEditingController _qtyController(ReturSparepartItem item) {
    return _qtyCtrls.putIfAbsent(
      item.idItem,
      () => TextEditingController(text: '${_qty[item.idItem] ?? 0}'),
    );
  }

  void _setQty(int idItem, int value, int max, {bool sync = true}) {
    final clamped = value.clamp(0, max);
    setState(() => _qty[idItem] = clamped);
    final ctrl = _qtyCtrls[idItem];
    if (sync && ctrl != null && ctrl.text != '$clamped') {
      ctrl.text = '$clamped';
    }
  }

  void _selectAll(ReturSparepartInfo info) {
    setState(() {
      for (final item in info.items) {
        final max = maxFor(item);
        if (max > 0) _qty[item.idItem] = max;
      }
    });
    for (final item in info.items) {
      _qtyCtrls[item.idItem]?.text = '${_qty[item.idItem] ?? 0}';
    }
  }

  void _clearAll() {
    setState(_qty.clear);
    for (final ctrl in _qtyCtrls.values) {
      ctrl.text = '0';
    }
  }

  Future<void> _cancel() async {
    if (_saving) return;
    if (_isDirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: const Text('Buang perubahan?'),
          content: const Text('Perubahan yang belum disimpan akan hilang.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Kembali'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB91C1C),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Buang Perubahan'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = '';
    });
    try {
      final e = widget.existing;
      final saved = e == null
          ? await widget.repository.create(
              noRetur: widget.noRetur,
              qtyByItem: _qty,
              keterangan: _keterangan.text.trim(),
            )
          : await widget.repository.update(
              e.noPermintaan,
              qtyByItem: _qty,
              keterangan: _keterangan.text.trim(),
            );
      if (mounted) Navigator.of(context).pop(saved);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = apiErrorMessage(err);
      });
    }
  }

  InputDecoration _fieldDecoration(String label, {IconData? prefixIcon}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: prefixIcon == null
          ? null
          : Icon(prefixIcon, size: 20, color: const Color(0xFF6B7280)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final catatan = widget.existing?.catatanTolak ?? '';
    final subtitle = info == null
        ? 'Memuat data retur…'
        : [
            'Retur ${info.noRetur}',
            if (info.namaPembeli.isNotEmpty) info.namaPembeli,
            if (info.tanggal.isNotEmpty) info.tanggal,
          ].join(' · ');
    final visibleItems = info == null
        ? const <ReturSparepartItem>[]
        : info.items
              .where(
                (item) =>
                    _query.isEmpty ||
                    '${item.nama} ${item.kategori} ${item.remark}'
                        .toLowerCase()
                        .contains(_query.toLowerCase()),
              )
              .toList();
    final mq = MediaQuery.of(context);
    final isLandscape = mq.orientation == Orientation.landscape;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: isLandscape
          ? const EdgeInsets.symmetric(horizontal: 72, vertical: 12)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isLandscape ? 680 : 600,
          maxHeight: (mq.size.height - 24).clamp(300, isLandscape ? 620 : 740),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _isEdit
                          ? Colors.orange.shade50
                          : Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      _isEdit ? Icons.edit : Icons.build_circle_outlined,
                      color: _isEdit
                          ? Colors.orange.shade700
                          : Colors.teal.shade700,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEdit
                              ? 'Perbaiki ${widget.existing!.noPermintaan}'
                              : 'Buat permintaan sparepart',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                fit: FlexFit.loose,
                child: info == null
                    ? _loadError.isEmpty
                          ? const SizedBox(
                              height: 120,
                              child: Center(child: CircularProgressIndicator()),
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _loadError,
                                  style: const TextStyle(
                                    color: Color(0xFFB91C1C),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Coba lagi'),
                                ),
                              ],
                            )
                    : SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (catatan.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Alasan ditolak: $catatan',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFFB91C1C),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (info.items.length > 8) ...[
                              TextField(
                                key: const ValueKey('sparepart-cari'),
                                controller: _search,
                                onChanged: (v) =>
                                    setState(() => _query = v.trim()),
                                decoration: _fieldDecoration(
                                  'Cari item',
                                  prefixIcon: Icons.search,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (info.items.isNotEmpty)
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: _saving
                                        ? null
                                        : () => _selectAll(info),
                                    icon: const Icon(
                                      Icons.select_all,
                                      size: 18,
                                    ),
                                    label: const Text('Pilih semua sisa'),
                                  ),
                                  TextButton(
                                    onPressed: _saving || _selectedCount == 0
                                        ? null
                                        : _clearAll,
                                    child: const Text('Kosongkan'),
                                  ),
                                ],
                              ),
                            if (info.items.isEmpty)
                              const Text(
                                'Retur ini tidak punya item yang diganti.',
                              )
                            else if (visibleItems.isEmpty)
                              const Text('Tidak ada item yang cocok.')
                            else
                              for (final item in visibleItems) _itemRow(item),
                            const SizedBox(height: 4),
                            Text(
                              'Total dipilih: $_total pcs dari $_selectedCount item',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1F2937),
                              ),
                            ),
                            if (info.permintaan.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              const Text(
                                'Permintaan lain pada retur ini',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1F2937),
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (final req in info.permintaan)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: _statusColor(req.status),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${req.noPermintaan}'
                                          '${req.tanggal.isEmpty ? '' : ' · ${req.tanggal}'}'
                                          ' · ${SparepartStatus.label(req.status)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF6B7280),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                            const SizedBox(height: 12),
                            TextField(
                              key: const ValueKey('sparepart-keterangan'),
                              controller: _keterangan,
                              maxLength: 500,
                              maxLines: 2,
                              decoration: _fieldDecoration(
                                'Keterangan (opsional)',
                              ),
                            ),
                            if (_saveError.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      size: 16,
                                      color: Color(0xFFB91C1C),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _saveError,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFFB91C1C),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : _cancel,
                    child: const Text('BATAL', style: TextStyle(fontSize: 15)),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    key: const ValueKey('sparepart-simpan'),
                    onPressed: info == null || _saving || _total == 0
                        ? null
                        : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: _isEdit
                          ? const Color(0xFFF57C00)
                          : const Color(0xFF00897B),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 14,
                      ),
                    ),
                    child: Text(
                      _saving
                          ? 'MENYIMPAN...'
                          : _isEdit
                          ? 'KIRIM ULANG ($_total PCS)'
                          : 'AJUKAN ($_total PCS)',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _statusColor(String status) => switch (status) {
    SparepartStatus.menunggu => const Color(0xFFB54708),
    SparepartStatus.disetujui => const Color(0xFF1E6FD9),
    SparepartStatus.ditolak => const Color(0xFFB91C1C),
    SparepartStatus.diserahkan => const Color(0xFF0A7349),
    _ => const Color(0xFF64748B),
  };

  Widget _itemRow(ReturSparepartItem item) {
    final max = maxFor(item);
    final qty = (_qty[item.idItem] ?? 0).clamp(0, max);
    final soldOut = max == 0;
    void set(int v) => _setQty(item.idItem, v, max);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: soldOut
            ? const Color(0xFFF8FAFC)
            : qty > 0
            ? const Color(0xFFE0F2F1)
            : Colors.white,
        border: Border.all(
          color: qty > 0 ? const Color(0xFF80CBC4) : const Color(0xFFE2E8F0),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.nama,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: soldOut
                        ? const Color(0xFF6B7280)
                        : const Color(0xFF1F2937),
                  ),
                ),
                Text(
                  [
                    if (item.kategori.isNotEmpty) item.kategori,
                    'diganti ${item.pcs} pcs',
                    if (item.pickupPcs > 0) 'dipickup ${item.pickupPcs}',
                    if (item.dimintaPcs > 0) 'diminta ${item.dimintaPcs}',
                    'sisa $max',
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B7280),
                  ),
                ),
                if (item.remark.isNotEmpty)
                  Text(
                    item.remark,
                    style: const TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                if (soldOut)
                  const Text(
                    'Sisa habis',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('sparepart-minus-${item.idItem}'),
            onPressed: qty > 0 ? () => set(qty - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 56,
            child: TextField(
              key: ValueKey('sparepart-qty-${item.idItem}'),
              controller: _qtyController(item),
              enabled: !soldOut && !_saving,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1F2937),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                _setQty(item.idItem, parsed ?? 0, max, sync: false);
              },
              onEditingComplete: () {
                _qtyCtrls[item.idItem]?.text = '$qty';
              },
            ),
          ),
          IconButton(
            key: ValueKey('sparepart-plus-${item.idItem}'),
            onPressed: qty < max ? () => set(qty + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}
