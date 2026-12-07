import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../../core/view_model/permission_view_model.dart';
import '../../production/shared/widgets/production_panel_decoration.dart';

enum _Area {
  washing('Washing', 'produksi_washing:read', 'kg'),
  broker('Broker', 'produksi_broker:read', 'kg'),
  mixer('Mixer', 'produksi_mixer:read', 'kg'),
  inject('Inject', 'injectproduksi:read', 'pcs');

  const _Area(this.label, this.readPermission, this.unit);
  final String label;
  final String readPermission;
  final String unit;

  bool allowed(PermissionViewModel permissions) =>
      permissions.can(readPermission) ||
      permissions.can('scheduler_$name:manage');
}

typedef _Json = Map<String, dynamic>;

String _clock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}.${(minute % 60).toString().padLeft(2, '0')}';

class ProductionSchedulerScreen extends StatefulWidget {
  const ProductionSchedulerScreen({super.key});

  @override
  State<ProductionSchedulerScreen> createState() =>
      _ProductionSchedulerScreenState();
}

class _ProductionSchedulerScreenState extends State<ProductionSchedulerScreen> {
  final _api = ApiClient();
  late final List<_Area> _areas;
  _Area? _selectedArea;

  _Area get _area => _selectedArea!;
  String get _path => '/api/scheduler/${_area.name}';
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  _Json? _data;
  String? _error;
  bool _busy = false;

  Map<String, String> get _query => {
    'date': DateFormat('yyyy-MM-dd').format(_date),
  };

  @override
  void initState() {
    super.initState();
    final permissions = context.read<PermissionViewModel>();
    _areas = _Area.values.where((area) => area.allowed(permissions)).toList();
    _selectedArea = _areas.firstOrNull;
    if (_selectedArea != null) _load();
  }

  Future<void> _run(Future<_Json> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await action();
      if (!mounted) return;
      setState(() {
        _data = {...?_data, ...response['data'] as _Json};
      });
    } catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() => _api.getJson(_path, query: _query));

  Future<void> _pickArea(_Area? area) async {
    if (area == null || area == _selectedArea || _busy) return;
    setState(() {
      _selectedArea = area;
      _data = null;
    });
    await _load();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 2, 12, 31),
    );
    if (!mounted || date == null || date == _date || _busy) return;
    setState(() {
      _date = date;
      _data = null;
    });
    await _load();
  }

  Future<void> _edit(List<_Json> machines, [_Json? draft]) async {
    final body = await showDialog<_Json>(
      context: context,
      builder: (_) =>
          _DraftDialog(area: _area, machines: machines, draft: draft),
    );
    if (!mounted || body == null) return;
    await _run(
      () => draft == null
          ? _api.postJson('$_path/drafts', query: _query, body: body)
          : _api.patchJson(
              '$_path/drafts/${draft['id']}',
              query: _query,
              body: {...body, 'revision': draft['revision']},
            ),
    );
  }

  Future<void> _publish(List<_Json> drafts) async {
    await _run(
      () => _api.postJson(
        '$_path/publish',
        query: _query,
        body: {
          'drafts': [
            for (final draft in drafts)
              {'id': draft['id'], 'revision': draft['revision']},
          ],
        },
      ),
    );
    if (mounted && _error == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Jadwal ${_area.label} diterbitkan.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedArea == null) {
      return const Scaffold(
        body: Center(child: Text('Anda tidak punya akses jadwal produksi.')),
      );
    }
    final data = _data;
    final entries = (data?['entries'] as List? ?? []).cast<_Json>();
    final machines = (data?['machines'] as List? ?? []).cast<_Json>();
    final conflicts = (data?['conflicts'] as List? ?? []).toSet();
    final drafts = entries
        .where((entry) => entry['published'] != true)
        .toList();
    final manage = data?['canManage'] == true;
    final groups = <int, List<_Json>>{
      for (final machine in machines) machine['id'] as int: [],
    };
    for (final entry in entries) {
      groups.putIfAbsent(entry['machineId'] as int, () => []).add(entry);
    }
    final names = {
      for (final machine in machines) machine['id']: machine['name'],
    };

    return Scaffold(
      backgroundColor: kProductionSurface,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownMenu<_Area>(
                    key: const ValueKey('scheduler-area'),
                    initialSelection: _area,
                    enabled: !_busy,
                    label: const Text('Area'),
                    dropdownMenuEntries: [
                      for (final area in _areas)
                        DropdownMenuEntry(value: area, label: area.label),
                    ],
                    onSelected: _pickArea,
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickDate,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      DateFormat('d MMM yyyy', 'id_ID').format(_date),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Muat ulang',
                    onPressed: _busy ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                  if (manage) ...[
                    OutlinedButton.icon(
                      onPressed: _busy || machines.isEmpty
                          ? null
                          : () => _edit(machines),
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah draf'),
                    ),
                    FilledButton(
                      key: const ValueKey('scheduler-publish'),
                      onPressed:
                          _busy ||
                              _error != null ||
                              drafts.isEmpty ||
                              conflicts.isNotEmpty
                          ? null
                          : () => _publish(drafts),
                      child: const Text('Terbitkan jadwal'),
                    ),
                  ],
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?)
                ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(error),
                  trailing: TextButton(
                    onPressed: _busy ? null : _load,
                    child: const Text('Muat ulang'),
                  ),
                ),
              if (manage && conflicts.isNotEmpty)
                const ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFB42318),
                  ),
                  title: Text('Masih ada jadwal mesin yang bentrok'),
                  subtitle: Text(
                    'Geser draf yang ditandai sebelum menerbitkan.',
                  ),
                )
              else if (manage && drafts.isNotEmpty)
                const ListTile(
                  leading: Icon(
                    Icons.check_circle_outline,
                    color: kProductionOutput,
                  ),
                  title: Text('Tidak ada bentrok'),
                ),
              const SizedBox(height: 12),
              if (data != null && entries.isEmpty)
                Text(
                  manage
                      ? 'Belum ada jadwal. Tambahkan draf untuk memulai.'
                      : 'Belum ada jadwal terbit untuk tanggal ini.',
                ),
              for (final group in groups.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: productionPanelDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        productionSectionHeader(
                          Icons.precision_manufacturing_outlined,
                          names[group.key]?.toString() ??
                              group.value.firstOrNull?['machine']?.toString() ??
                              'Mesin ${group.key}',
                        ),
                        const SizedBox(height: 12),
                        if (group.value.isEmpty)
                          const Text('Belum dijadwalkan'),
                        for (final entry in group.value)
                          _ScheduleCard(
                            entry: entry,
                            unit: _area.unit,
                            conflicts: [
                              for (final other in group.value)
                                if (entry['id'] != other['id'] &&
                                    (entry['start'] as int) <
                                        (other['end'] as int) &&
                                    (other['start'] as int) <
                                        (entry['end'] as int))
                                  '${other['spk']} (${_clock(math.max(entry['start'] as int, other['start'] as int))}–${_clock(math.min(entry['end'] as int, other['end'] as int))})',
                            ],
                            onEdit:
                                manage && !_busy && entry['published'] != true
                                ? () => _edit(machines, entry)
                                : null,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.entry,
    required this.unit,
    required this.conflicts,
    this.onEdit,
  });

  final _Json entry;
  final String unit;
  final List<String> conflicts;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final published = entry['published'] == true;
    final color = conflicts.isNotEmpty
        ? const Color(0xFFFFE9E7)
        : published
        ? const Color(0xFFE7F1FF)
        : const Color(0xFFFFF3DC);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${_clock(entry['start'])}–${_clock(entry['end'])}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${entry['spk']} · ${published ? 'Terbit' : 'Draf'}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text('${entry['product']} · Target ${entry['target']} $unit'),
              if (conflicts.isNotEmpty)
                Text(
                  'Bentrok dengan ${conflicts.join(', ')}',
                  style: const TextStyle(color: Color(0xFF9E2318)),
                ),
            ],
          ),
          if (onEdit != null)
            TextButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Ubah jadwal'),
            ),
        ],
      ),
    );
  }
}

class _DraftDialog extends StatefulWidget {
  const _DraftDialog({required this.area, required this.machines, this.draft});

  final _Area area;

  final List<_Json> machines;
  final _Json? draft;

  @override
  State<_DraftDialog> createState() => _DraftDialogState();
}

class _DraftDialogState extends State<_DraftDialog> {
  final _form = GlobalKey<FormState>();
  final _spk = TextEditingController();
  final _product = TextEditingController();
  final _target = TextEditingController();
  late final _start = TextEditingController(
    text: _clock(widget.draft?['start'] ?? 420),
  );
  late final _end = TextEditingController(
    text: _clock(widget.draft?['end'] ?? 540),
  );
  int? _machine;

  @override
  void dispose() {
    for (final controller in [_spk, _product, _target, _start, _end]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _parse(String? value) {
    final match = RegExp(
      r'^(\d{1,2})[.:](\d{2})$',
    ).firstMatch(value?.trim() ?? '');
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (minute >= 60 || hour > 24 || (hour == 24 && minute != 0)) return null;
    return hour * 60 + minute;
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final int? duration = draft == null
        ? null
        : (draft['end'] as int) - (draft['start'] as int);
    return AlertDialog(
      title: Text(
        draft == null
            ? 'Tambah draf ${widget.area.label}'
            : 'Ubah jadwal ${draft['spk']}',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (draft == null) ...[
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Mesin ${widget.area.label}',
                    ),
                    items: [
                      for (final machine in widget.machines)
                        DropdownMenuItem(
                          value: machine['id'] as int,
                          child: Text(machine['name'].toString()),
                        ),
                    ],
                    onChanged: (value) => _machine = value,
                    validator: (value) => value == null ? 'Pilih mesin' : null,
                  ),
                  TextFormField(
                    controller: _spk,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Nomor SPK'),
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Masukkan nomor SPK' : null,
                  ),
                  TextFormField(
                    controller: _product,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Produk'),
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Masukkan produk' : null,
                  ),
                  TextFormField(
                    controller: _target,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Target (${widget.area.unit})',
                    ),
                    validator: (value) {
                      final target = double.tryParse(
                        value!.trim().replaceAll(',', '.'),
                      );
                      return target == null ||
                              !target.isFinite ||
                              target < 0.01 ||
                              target > 9999999999.99 ||
                              (widget.area.unit == 'pcs' &&
                                  target != target.truncateToDouble())
                          ? 'Masukkan target yang valid'
                          : null;
                    },
                  ),
                ] else
                  Text(
                    draft['machine']?.toString() ??
                        'Mesin ${widget.area.label}',
                  ),
                TextFormField(
                  controller: _start,
                  decoration: const InputDecoration(labelText: 'Mulai (JJ.MM)'),
                  onChanged: (value) {
                    final start = _parse(value);
                    if (duration != null && start != null) {
                      _end.text = _clock(start + duration);
                    }
                  },
                  validator: (value) {
                    final start = _parse(value);
                    return start == null || start >= 1440
                        ? 'Masukkan jam mulai yang valid'
                        : null;
                  },
                ),
                TextFormField(
                  controller: _end,
                  readOnly: duration != null,
                  decoration: const InputDecoration(
                    labelText: 'Selesai (JJ.MM)',
                  ),
                  validator: (value) {
                    final end = _parse(value);
                    return end == null || end <= (_parse(_start.text) ?? 1440)
                        ? 'Jam selesai harus setelah jam mulai, maksimal 24.00'
                        : null;
                  },
                ),
                if (duration != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Durasi tetap $duration menit'),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, <String, dynamic>{
              'start': _parse(_start.text),
              'end': _parse(_end.text),
              if (draft == null) ...{
                'machineId': _machine,
                'spk': _spk.text.trim(),
                'product': _product.text.trim(),
                'target': double.parse(
                  _target.text.trim().replaceAll(',', '.'),
                ),
              },
            });
          },
          child: const Text('Simpan draf'),
        ),
      ],
    );
  }
}
