import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../../core/view_model/permission_view_model.dart';
import '../../production/shared/widgets/production_panel_decoration.dart';
import '../../production/shared/widgets/schedule_pull.dart';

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

const _draftColor = Color(0xFFFFF3DC);
const _publishedColor = Color(0xFFE7F1FF);
const _conflictColor = Color(0xFFFFE9E7);
const _conflictText = Color(0xFFB42318);
const _draftAccent = Color(0xFFB54708);
const _publishedAccent = Color(0xFF175CD3);

String _clock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}.${(minute % 60).toString().padLeft(2, '0')}';

String _formatDuration(int minutes) {
  if (minutes < 60) return '$minutes menit';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '${hours}j' : '${hours}j ${rest}m';
}

num? _targetValue(Object? raw) =>
    raw is num ? raw : num.tryParse('${raw ?? ''}');

String _fmtTarget(Object? raw, String unit) {
  final value = _targetValue(raw);
  if (value == null) return '-';
  final formatted = NumberFormat('#,##0.##', 'id_ID').format(value);
  return unit.isEmpty ? formatted : '$formatted $unit';
}

List<_Json> _sortedEntries(List<_Json> entries) {
  final sorted = [...entries];
  sorted.sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
  return sorted;
}

int _busyMinutes(List<_Json> entries) => entries.fold(
  0,
  (sum, entry) => sum + (entry['end'] as int) - (entry['start'] as int),
);

double _xForMinute(int minute, double width) => minute / 1440 * width;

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

  // Mesin kosong mulai dari keadaan terlipat, mesin berisi mulai terbentang.
  // Ketukan pengguna disimpan di kedua set ini.
  final _openedMachines = <int>{};
  final _closedMachines = <int>{};

  bool get _isToday => DateUtils.isSameDay(_date, DateTime.now());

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

  Future<void> _setDate(DateTime date) async {
    setState(() {
      _date = DateUtils.dateOnly(date);
      _data = null;
    });
    await _load();
  }

  Future<void> _shiftDate(int days) async {
    if (_busy) return;
    await _setDate(DateTime(_date.year, _date.month, _date.day + days));
  }

  Future<void> _goToday() async {
    if (_busy || _isToday) return;
    await _setDate(DateTime.now());
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 2, 12, 31),
    );
    if (!mounted || date == null || date == _date || _busy) return;
    await _setDate(date);
  }

  bool _machineExpanded(int machineId, bool isEmpty) => isEmpty
      ? _openedMachines.contains(machineId)
      : !_closedMachines.contains(machineId);

  void _toggleMachine(int machineId, bool isEmpty) {
    setState(() {
      if (isEmpty) {
        if (!_openedMachines.remove(machineId)) {
          _openedMachines.add(machineId);
        }
      } else {
        if (!_closedMachines.remove(machineId)) {
          _closedMachines.add(machineId);
        }
      }
    });
  }

  Future<void> _edit(List<_Json> machines, [_Json? draft]) {
    return _editWithDefaults(machines, draft);
  }

  Future<void> _editWithDefaults(
    List<_Json> machines,
    _Json? draft, {
    int? initialMachineId,
    int? initialStart,
  }) async {
    final currentEntries = (_data?['entries'] as List? ?? const [])
        .cast<_Json>()
        .toList();
    final body = await showDialog<_Json>(
      context: context,
      builder: (_) => _DraftDialog(
        area: _area,
        machines: machines,
        entries: currentEntries,
        draft: draft,
        initialMachineId: initialMachineId,
        initialStart: initialStart,
      ),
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

  void _addAt(List<_Json> machines, int machineId, int startMinute) {
    _editWithDefaults(
      machines,
      null,
      initialMachineId: machineId,
      initialStart: startMinute,
    );
  }

  void _showEntryDetail(_Json entry, List<_Json> machines) {
    final canEdit =
        _data?['canManage'] == true && entry['published'] != true && !_busy;
    final allEntries = (_data?['entries'] as List? ?? const []).cast<_Json>();
    final siblings = _sortedEntries(
      allEntries.where((e) => e['machineId'] == entry['machineId']).toList(),
    );
    final entryStart = entry['start'] as int;
    final entryEnd = entry['end'] as int;
    final conflicts = <String>[];
    for (final other in siblings) {
      if (other['id'] == entry['id']) continue;
      final otherStart = other['start'] as int;
      final otherEnd = other['end'] as int;
      if (entryStart < otherEnd && otherStart < entryEnd) {
        conflicts.add(
          '${other['spk']} '
          '(${_clock(math.max(entryStart, otherStart))}'
          '–${_clock(math.min(entryEnd, otherEnd))})',
        );
      }
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _EntryDetailDialog(
        entry: entry,
        areaLabel: _area.label,
        unit: _area.unit,
        date: _date,
        conflicts: conflicts,
        siblings: siblings,
        onOpenEntry: (other) {
          Navigator.pop(dialogContext);
          _showEntryDetail(other, machines);
        },
        onEdit: canEdit
            ? () {
                Navigator.pop(dialogContext);
                _editWithDefaults(machines, entry);
              }
            : null,
        onDelete: canEdit
            ? () {
                Navigator.pop(dialogContext);
                _deleteDraft(entry);
              }
            : null,
        onPull:
            entry['published'] == true &&
                (entry['productionNo']?.toString().trim().isEmpty ?? true)
            ? () {
                Navigator.pop(dialogContext);
                openProductionFromSchedule(
                  context,
                  ScheduleEntryInfo(
                    id: (entry['id'] as num?)?.toInt() ?? 0,
                    area: _area.name,
                    machineId: (entry['machineId'] as num?)?.toInt() ?? 0,
                    machineName: entry['machine']?.toString() ?? '',
                    spk: entry['spk']?.toString() ?? '',
                    product: entry['product']?.toString() ?? '',
                    target: entry['target'] is num
                        ? entry['target'] as num
                        : num.tryParse('${entry['target'] ?? ''}'),
                    startMinute: entry['start'] as int,
                    endMinute: entry['end'] as int,
                    date: _date,
                    unit: _area.unit,
                    published: true,
                    productionNo: entry['productionNo']?.toString() ?? '',
                  ),
                );
              }
            : null,
      ),
    );
  }

  Future<void> _deleteDraft(_Json entry) async {
    if (_busy || entry['published'] == true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus draf jadwal'),
        content: Text(
          'Hapus draf ${entry['spk']} '
          '(${_clock(entry['start'] as int)}–${_clock(entry['end'] as int)})? '
          'Draf yang sudah dihapus tidak dapat dikembalikan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _conflictText,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus Draf'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    await _run(() async {
      await _api.deleteJson(
        '$_path/drafts/${Uri.encodeComponent('${entry['id']}')}',
        query: {..._query, 'revision': '${entry['revision']}'},
        body: {'revision': entry['revision']},
      );
      return _api.getJson(_path, query: _query);
    });
    if (mounted && _error == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Draf ${entry['spk']} dihapus.')));
    }
  }

  Future<void> _moveDraft(_Json entry, int newStart) async {
    if (_busy || entry['published'] == true) return;
    final start = entry['start'] as int;
    final duration = (entry['end'] as int) - start;
    final clamped = newStart.clamp(0, 1440 - duration);
    if (clamped == start) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Geser jadwal'),
        content: Text(
          'Geser ${entry['spk']} ke ${_clock(clamped)}'
          '–${_clock(clamped + duration)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Geser'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    await _run(
      () => _api.patchJson(
        '$_path/drafts/${entry['id']}',
        query: _query,
        body: {
          'start': clamped,
          'end': clamped + duration,
          'revision': entry['revision'],
        },
      ),
    );
    if (mounted && _error == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Jadwal ${entry['spk']} digeser ke ${_clock(clamped)}.',
          ),
        ),
      );
    }
  }

  Future<void> _publish(List<_Json> drafts) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terbitkan jadwal'),
        content: Text(
          'Terbitkan ${drafts.length} draf jadwal ${_area.label} '
          'untuk ${DateFormat('d MMM yyyy', 'id_ID').format(_date)}? '
          'Jadwal yang terbit tidak dapat diubah lagi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Terbitkan'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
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
    final publishedCount = entries.length - drafts.length;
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
    final conflictIds = conflicts.cast<int>().toSet();
    final conflictsById = <int, List<String>>{};
    for (final group in groups.values) {
      for (final entry in group) {
        final entryId = entry['id'] as int;
        final list = <String>[];
        for (final other in group) {
          if (entryId == other['id']) continue;
          final start = math.max(entry['start'] as int, other['start'] as int);
          final end = math.min(entry['end'] as int, other['end'] as int);
          if (start < end) {
            list.add('${other['spk']} (${_clock(start)}–${_clock(end)})');
          }
        }
        if (list.isNotEmpty) conflictsById[entryId] = list;
      }
    }
    final now = DateTime.now();
    final nowMinute = _isToday ? now.hour * 60 + now.minute : null;

    return Scaffold(
      backgroundColor: kProductionSurface,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: productionPanelDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: kProductionPrimary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.event_note_outlined,
                            size: 20,
                            color: kProductionPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Jadwal Produksi',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1A1D23),
                                ),
                              ),
                              Text(
                                '${_area.label} · '
                                '${DateFormat('EEEE, d MMM yyyy', 'id_ID').format(_date)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF667085),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                        IconButton(
                          tooltip: 'Muat ulang',
                          onPressed: _busy ? null : _load,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Hari sebelumnya',
                          onPressed: _busy ? null : () => _shiftDate(-1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _pickDate,
                            icon: const Icon(Icons.calendar_month_outlined),
                            label: Text(
                              DateFormat(
                                'EEEE, d MMM yyyy',
                                'id_ID',
                              ).format(_date),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hari berikutnya',
                          onPressed: _busy ? null : () => _shiftDate(1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                        if (!_isToday)
                          TextButton(
                            onPressed: _busy ? null : _goToday,
                            child: const Text('Hari ini'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _SummaryChip(
                          icon: Icons.event_note_outlined,
                          label: 'Total',
                          value: entries.length,
                          color: kProductionPrimary,
                        ),
                        _SummaryChip(
                          icon: Icons.edit_outlined,
                          label: 'Draf',
                          value: drafts.length,
                          color: _draftAccent,
                        ),
                        _SummaryChip(
                          icon: Icons.check_circle_outline,
                          label: 'Terbit',
                          value: publishedCount,
                          color: kProductionOutput,
                        ),
                        _SummaryChip(
                          icon: conflicts.isNotEmpty
                              ? Icons.warning_amber_rounded
                              : Icons.schedule_outlined,
                          label: 'Bentrok',
                          value: conflicts.length,
                          color: conflicts.isNotEmpty
                              ? _conflictText
                              : const Color(0xFF667085),
                        ),
                      ],
                    ),
                    if (manage) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy || machines.isEmpty
                                ? null
                                : () => _edit(machines),
                            icon: const Icon(Icons.add),
                            label: const Text('Tambah draf'),
                          ),
                          const Spacer(),
                          FilledButton(
                            key: const ValueKey('scheduler-publish'),
                            onPressed:
                                _busy ||
                                    _error != null ||
                                    drafts.isEmpty ||
                                    conflicts.isNotEmpty
                                ? null
                                : () => _publish(drafts),
                            child: Text(
                              drafts.isEmpty
                                  ? 'Terbitkan jadwal'
                                  : 'Terbitkan jadwal (${drafts.length})',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Ketuk blok pada garis waktu untuk mengubah jadwal, '
                        'atau ketuk area kosong untuk menambah jadwal baru.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF667085),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _conflictColor,
                    borderRadius: BorderRadius.circular(kProductionRadius),
                    border: Border.all(
                      color: _conflictText.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: _conflictText),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          error,
                          style: const TextStyle(color: _conflictText),
                        ),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _load,
                        child: const Text('Muat ulang'),
                      ),
                    ],
                  ),
                ),
              if (manage && conflicts.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _conflictColor,
                    borderRadius: BorderRadius.circular(kProductionRadius),
                    border: Border.all(
                      color: _conflictText.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: _conflictText),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Masih ada jadwal mesin yang bentrok. '
                          'Geser draf yang ditandai sebelum menerbitkan.',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: _conflictText,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (manage && drafts.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE6F4EA),
                    borderRadius: BorderRadius.circular(kProductionRadius),
                    border: Border.all(
                      color: kProductionOutput.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: kProductionOutput,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Tidak ada bentrok — siap diterbitkan.',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: kProductionOutput,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (data != null && entries.isEmpty && machines.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Center(
                    child: Text(
                      manage
                          ? 'Belum ada jadwal. Tambahkan draf untuk memulai.'
                          : 'Belum ada jadwal terbit untuk tanggal ini.',
                    ),
                  ),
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
                        Row(
                          children: [
                            Expanded(
                              child: productionSectionHeader(
                                Icons.precision_manufacturing_outlined,
                                names[group.key]?.toString() ??
                                    group.value.firstOrNull?['machine']
                                        ?.toString() ??
                                    'Mesin ${group.key}',
                              ),
                            ),
                            if (manage && !_busy && machines.isNotEmpty)
                              IconButton(
                                tooltip: 'Tambah jadwal di mesin ini',
                                onPressed: () => _editWithDefaults(
                                  machines,
                                  null,
                                  initialMachineId: group.key,
                                ),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            IconButton(
                              tooltip:
                                  _machineExpanded(
                                    group.key,
                                    group.value.isEmpty,
                                  )
                                  ? 'Ciutkan'
                                  : 'Bentangkan',
                              onPressed: () => _toggleMachine(
                                group.key,
                                group.value.isEmpty,
                              ),
                              icon: Icon(
                                _machineExpanded(group.key, group.value.isEmpty)
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${group.value.length} jadwal · terpakai '
                              '${_formatDuration(_busyMinutes(group.value))}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF667085),
                              ),
                            ),
                            if (conflictIds.any(
                              (id) =>
                                  group.value.any((entry) => entry['id'] == id),
                            ))
                              const Text(
                                'ada bentrok',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _conflictText,
                                ),
                              ),
                          ],
                        ),
                        if (_machineExpanded(
                          group.key,
                          group.value.isEmpty,
                        )) ...[
                          const SizedBox(height: 12),
                          _DayTimeline(
                            entries: _sortedEntries(group.value),
                            conflictIds: conflictIds,
                            nowMinute: nowMinute,
                            canAdd: manage && !_busy,
                            onTapEntry: _busy
                                ? null
                                : (entry) => _showEntryDetail(entry, machines),
                            onTapSlot: manage && !_busy
                                ? (minute) =>
                                      _addAt(machines, group.key, minute)
                                : null,
                            onMoveEntry: manage && !_busy
                                ? (entry, newStart) =>
                                      _moveDraft(entry, newStart)
                                : null,
                          ),
                          const SizedBox(height: 10),
                          if (group.value.isEmpty)
                            const Text(
                              'Belum dijadwalkan',
                              style: TextStyle(color: Color(0xFF667085)),
                            ),
                          for (final entry in _sortedEntries(group.value))
                            _ScheduleCard(
                              entry: entry,
                              unit: _area.unit,
                              conflicts: conflictsById[entry['id']] ?? const [],
                              onTap: _busy
                                  ? null
                                  : () => _showEntryDetail(entry, machines),
                              onEdit:
                                  manage && !_busy && entry['published'] != true
                                  ? () => _editWithDefaults(machines, entry)
                                  : null,
                              onDelete:
                                  manage && !_busy && entry['published'] != true
                                  ? () => _deleteDraft(entry)
                                  : null,
                            ),
                        ],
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

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            '$label $value',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayTimeline extends StatefulWidget {
  const _DayTimeline({
    required this.entries,
    required this.conflictIds,
    required this.nowMinute,
    required this.canAdd,
    required this.onTapEntry,
    required this.onTapSlot,
    this.onMoveEntry,
  });

  final List<_Json> entries;
  final Set<int> conflictIds;
  final int? nowMinute;
  final bool canAdd;
  final ValueChanged<_Json>? onTapEntry;
  final ValueChanged<int>? onTapSlot;
  final void Function(_Json entry, int newStart)? onMoveEntry;

  @override
  State<_DayTimeline> createState() => _DayTimelineState();
}

class _DayTimelineState extends State<_DayTimeline> {
  _Json? _dragEntry;
  double _dragDx = 0;
  double _dragWidth = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        _dragWidth = width;
        const axisHeight = 18.0;
        const trackTop = 26.0;
        const trackHeight = 44.0;
        return SizedBox(
          height: trackTop + trackHeight + 4,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final hour in const [0, 3, 6, 9, 12, 15, 18, 21, 24])
                Positioned(
                  left: math
                      .min(
                        math.max(_xForMinute(hour * 60, width) - 14, 0.0),
                        width - 28,
                      )
                      .toDouble(),
                  top: 0,
                  width: 28,
                  child: Text(
                    _clock(hour * 60),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF98A2B3),
                    ),
                  ),
                ),
              Positioned(
                top: trackTop,
                left: 0,
                right: 0,
                height: trackHeight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: widget.onTapSlot == null
                      ? null
                      : (details) {
                          final minute =
                              ((details.localPosition.dx / width) * 1440 / 30)
                                  .round() *
                              30;
                          widget.onTapSlot!(minute.clamp(0, 1410).toInt());
                        },
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBFCFD),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: kProductionBorder),
                    ),
                    child: widget.entries.isEmpty
                        ? Center(
                            child: Text(
                              widget.canAdd
                                  ? 'Ketuk untuk menambah jadwal'
                                  : 'Belum dijadwalkan',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF98A2B3),
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              for (var hour = 0; hour <= 24; hour++)
                Positioned(
                  left: _xForMinute(hour * 60, width),
                  top: axisHeight,
                  bottom: 0,
                  child: Container(width: 1, color: kProductionBorder),
                ),
              for (final entry in widget.entries)
                Positioned(
                  left: _xForMinute(entry['start'] as int, width),
                  top: trackTop + 4,
                  width: math.min(
                    width - _xForMinute(entry['start'] as int, width),
                    math.max(
                      24.0,
                      _xForMinute(entry['end'] as int, width) -
                          _xForMinute(entry['start'] as int, width),
                    ),
                  ),
                  height: trackHeight - 8,
                  child: Transform.translate(
                    offset: Offset(_dragEntry == entry ? _dragDx : 0, 0),
                    child: GestureDetector(
                      onHorizontalDragStart:
                          widget.onMoveEntry == null ||
                              entry['published'] == true
                          ? null
                          : (_) => setState(() {
                              _dragEntry = entry;
                              _dragDx = 0;
                            }),
                      onHorizontalDragUpdate: _dragEntry == null
                          ? null
                          : (details) =>
                                setState(() => _dragDx += details.delta.dx),
                      onHorizontalDragEnd: (_) {
                        final dragged = _dragEntry;
                        final dx = _dragDx;
                        setState(() {
                          _dragEntry = null;
                          _dragDx = 0;
                        });
                        if (dragged == null || _dragWidth <= 0) return;
                        final snap = (dx / _dragWidth * 1440 / 15).round() * 15;
                        if (snap != 0) {
                          widget.onMoveEntry?.call(
                            dragged,
                            (dragged['start'] as int) + snap,
                          );
                        }
                      },
                      child: _TimelineBlockContent(
                        entry: entry,
                        conflict: widget.conflictIds.contains(entry['id']),
                        onTap: widget.onTapEntry == null
                            ? null
                            : () => widget.onTapEntry!(entry),
                      ),
                    ),
                  ),
                ),
              if (widget.nowMinute case final minute?)
                Positioned(
                  left: _xForMinute(minute, width),
                  top: axisHeight,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(width: 2, color: const Color(0xFFE5484D)),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TimelineBlockContent extends StatelessWidget {
  const _TimelineBlockContent({
    required this.entry,
    required this.conflict,
    required this.onTap,
  });

  final _Json entry;
  final bool conflict;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final published = entry['published'] == true;
    final background = conflict
        ? _conflictColor
        : published
        ? _publishedColor
        : _draftColor;
    final accent = conflict
        ? _conflictText
        : published
        ? _publishedAccent
        : _draftAccent;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 84;
        return Tooltip(
          message:
              '${entry['spk']} · '
              '${_clock(entry['start'] as int)}–${_clock(entry['end'] as int)}'
              ' · ${entry['product']}',
          child: Material(
            color: background,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: wide
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry['spk'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                          Text(
                            '${_clock(entry['start'] as int)}'
                            '–${_clock(entry['end'] as int)}',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10,
                              color: accent.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      )
                    : Center(
                        child: Text(
                          entry['spk'].toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.published, this.conflict = false});

  final bool published;
  final bool conflict;

  @override
  Widget build(BuildContext context) {
    final color = conflict
        ? _conflictText
        : published
        ? _publishedAccent
        : _draftAccent;
    final background = conflict
        ? _conflictColor
        : published
        ? _publishedColor
        : _draftColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            conflict
                ? Icons.warning_amber_rounded
                : published
                ? Icons.check_circle_outline
                : Icons.edit_outlined,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            conflict
                ? 'Bentrok'
                : published
                ? 'Terbit'
                : 'Draf',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.icon, this.label, this.value, {required this.accent});

  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: accent),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniDayTimeline extends StatelessWidget {
  const _MiniDayTimeline({
    required this.siblings,
    required this.currentId,
    required this.accent,
  });

  final List<_Json> siblings;
  final Object? currentId;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double xOf(int minute) => minute / 1440 * width;
        _Json? current;
        for (final entry in siblings) {
          if (entry['id'] == currentId) current = entry;
        }
        bool overlapsCurrent(_Json entry) {
          if (current == null || entry['id'] == currentId) return false;
          return (entry['start'] as int) < (current['end'] as int) &&
              (current['start'] as int) < (entry['end'] as int);
        }

        return SizedBox(
          height: 46,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final hour in const [0, 6, 12, 18, 24])
                Positioned(
                  left: math
                      .min(math.max(xOf(hour * 60) - 12, 0.0), width - 24)
                      .toDouble(),
                  top: 0,
                  width: 24,
                  child: Text(
                    '${hour.toString().padLeft(2, '0')}.00',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF98A2B3),
                    ),
                  ),
                ),
              Positioned(
                top: 16,
                left: 0,
                right: 0,
                height: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F4F8),
                    border: Border.all(color: kProductionBorder),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final hour in const [6, 12, 18])
                        Positioned(
                          left: xOf(hour * 60),
                          top: 0,
                          bottom: 0,
                          child: Container(width: 1, color: kProductionBorder),
                        ),
                      for (final entry in siblings)
                        Positioned(
                          left: xOf(entry['start'] as int),
                          width: math.max(
                            6.0,
                            xOf(entry['end'] as int) -
                                xOf(entry['start'] as int),
                          ),
                          top: 3,
                          bottom: 3,
                          child: Container(
                            decoration: BoxDecoration(
                              color: entry['id'] == currentId
                                  ? accent
                                  : overlapsCurrent(entry)
                                  ? _conflictColor
                                  : entry['published'] == true
                                  ? _publishedAccent.withValues(alpha: 0.35)
                                  : _draftAccent.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(3),
                              border: overlapsCurrent(entry)
                                  ? Border.all(color: _conflictText)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NeighborChip extends StatelessWidget {
  const _NeighborChip({
    required this.label,
    required this.entry,
    required this.onTap,
  });

  final String label;
  final _Json entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final previous = label == 'Sebelumnya';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kProductionBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              previous ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
              size: 13,
              color: const Color(0xFF667085),
            ),
            const SizedBox(width: 4),
            Text(
              '$label: ${entry['spk']} · '
              '${_clock(entry['start'] as int)}–${_clock(entry['end'] as int)}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryDetailDialog extends StatelessWidget {
  const _EntryDetailDialog({
    required this.entry,
    required this.areaLabel,
    required this.unit,
    required this.date,
    required this.conflicts,
    required this.siblings,
    this.onEdit,
    this.onDelete,
    this.onPull,
    this.onOpenEntry,
  });

  final _Json entry;
  final String areaLabel;
  final String unit;
  final DateTime date;
  final List<String> conflicts;
  final List<_Json> siblings;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onPull;
  final ValueChanged<_Json>? onOpenEntry;

  @override
  Widget build(BuildContext context) {
    final published = entry['published'] == true;
    final start = entry['start'] as int;
    final end = entry['end'] as int;
    final hasConflict = conflicts.isNotEmpty;
    final accent = hasConflict
        ? _conflictText
        : published
        ? _publishedAccent
        : _draftAccent;
    final background = hasConflict
        ? _conflictColor
        : published
        ? _publishedColor
        : _draftColor;
    final currentIndex = siblings.indexWhere((e) => e['id'] == entry['id']);
    final previousEntry = currentIndex > 0 ? siblings[currentIndex - 1] : null;
    final nextEntry = currentIndex >= 0 && currentIndex + 1 < siblings.length
        ? siblings[currentIndex + 1]
        : null;
    final conflictingEntries = [
      for (final other in siblings)
        if (other['id'] != entry['id'] &&
            start < (other['end'] as int) &&
            (other['start'] as int) < end)
          other,
    ];
    return AlertDialog(
      backgroundColor: background,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry['spk'].toString(),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry['product'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF475569),
                  ),
                ),
                Text(
                  '$areaLabel · ${DateFormat('d MMM yyyy', 'id_ID').format(date)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF667085),
                  ),
                ),
              ],
            ),
          ),
          _StatusChip(published: published, conflict: hasConflict),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MiniDayTimeline(
              siblings: siblings,
              currentId: entry['id'],
              accent: accent,
            ),
            const SizedBox(height: 12),
            _DetailRow(
              Icons.precision_manufacturing_outlined,
              'Mesin',
              entry['machine']?.toString() ?? '-',
              accent: accent,
            ),
            _DetailRow(
              Icons.format_list_numbered_rounded,
              'Urutan',
              currentIndex >= 0
                  ? 'Ke-${currentIndex + 1} dari ${siblings.length} hari ini'
                  : '-',
              accent: accent,
            ),
            _DetailRow(
              Icons.schedule_outlined,
              'Jam',
              '${_clock(start)}–${_clock(end)}',
              accent: accent,
            ),
            _DetailRow(
              Icons.timer_outlined,
              'Durasi',
              _formatDuration(end - start),
              accent: accent,
            ),
            _DetailRow(
              Icons.flag_outlined,
              'Target',
              _fmtTarget(entry['target'], unit),
              accent: accent,
            ),
            if (entry['productionNo']?.toString().trim().isNotEmpty ?? false)
              _DetailRow(
                Icons.factory_outlined,
                'Produksi',
                entry['productionNo'].toString(),
                accent: accent,
              ),
            if (previousEntry != null || nextEntry != null) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (previousEntry != null)
                    _NeighborChip(
                      label: 'Sebelumnya',
                      entry: previousEntry,
                      onTap: onOpenEntry == null
                          ? null
                          : () => onOpenEntry!(previousEntry),
                    ),
                  if (nextEntry != null)
                    _NeighborChip(
                      label: 'Berikutnya',
                      entry: nextEntry,
                      onTap: onOpenEntry == null
                          ? null
                          : () => onOpenEntry!(nextEntry),
                    ),
                ],
              ),
            ],
            if (conflictingEntries.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'Bentrok dengan',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _conflictText,
                ),
              ),
              const SizedBox(height: 6),
              for (final other in conflictingEntries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: onOpenEntry == null
                        ? null
                        : () => onOpenEntry!(other),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _conflictText.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: _conflictText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${other['spk']} · '
                              '${_clock(other['start'] as int)}'
                              '–${_clock(other['end'] as int)} · '
                              '${other['product'] ?? ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _conflictText,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: _conflictText,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        if (onDelete != null)
          TextButton.icon(
            onPressed: onDelete,
            style: TextButton.styleFrom(foregroundColor: _conflictText),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Hapus Draf'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
        if (onPull != null)
          FilledButton.tonalIcon(
            onPressed: onPull,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Tarik ke Produksi'),
          ),
        if (onEdit != null)
          FilledButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Ubah jadwal'),
          ),
      ],
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.entry,
    required this.unit,
    required this.conflicts,
    this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final _Json entry;
  final String unit;
  final List<String> conflicts;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final published = entry['published'] == true;
    final color = conflicts.isNotEmpty
        ? _conflictColor
        : published
        ? _publishedColor
        : _draftColor;
    final accent = conflicts.isNotEmpty
        ? _conflictText
        : published
        ? _publishedAccent
        : _draftAccent;
    final start = entry['start'] as int;
    final end = entry['end'] as int;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: accent, width: 4)),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_clock(start)}–${_clock(end)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      _formatDuration(end - start),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF667085),
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry['spk'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${entry['product']} · Target '
                      '${_fmtTarget(entry['target'], unit)}',
                    ),
                    if (conflicts.isNotEmpty)
                      Text(
                        'Bentrok dengan ${conflicts.join(', ')}',
                        style: const TextStyle(color: Color(0xFF9E2318)),
                      ),
                  ],
                ),
                _StatusChip(
                  published: published,
                  conflict: conflicts.isNotEmpty,
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Ubah jadwal'),
                  ),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Hapus draf',
                    onPressed: onDelete,
                    icon: const Icon(
                      Icons.delete_outline,
                      color: _conflictText,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftDialog extends StatefulWidget {
  const _DraftDialog({
    required this.area,
    required this.machines,
    required this.entries,
    this.draft,
    this.initialMachineId,
    this.initialStart,
  });

  final _Area area;

  final List<_Json> machines;

  /// Semua jadwal pada tanggal terpilih, untuk peringatan bentrok langsung.
  final List<_Json> entries;
  final _Json? draft;
  final int? initialMachineId;
  final int? initialStart;

  @override
  State<_DraftDialog> createState() => _DraftDialogState();
}

class _DraftDialogState extends State<_DraftDialog> {
  final _form = GlobalKey<FormState>();
  late final _spk = TextEditingController(
    text: widget.draft?['spk']?.toString() ?? '',
  );
  late final _product = TextEditingController(
    text: widget.draft?['product']?.toString() ?? '',
  );
  late final _target = TextEditingController(
    text: widget.draft?['target']?.toString() ?? '',
  );
  late final _start = TextEditingController(
    text: _clock(widget.draft?['start'] ?? widget.initialStart ?? 420),
  );
  late final _end = TextEditingController(
    text: _clock(
      widget.draft?['end'] ??
          (widget.initialStart != null
              ? math.min(widget.initialStart! + 120, 1440)
              : 540),
    ),
  );
  int? _machine;

  int? get _fixedDuration {
    final draft = widget.draft;
    if (draft == null) return null;
    return (draft['end'] as int) - (draft['start'] as int);
  }

  @override
  void initState() {
    super.initState();
    _machine =
        (widget.draft?['machineId'] as num?)?.toInt() ??
        widget.initialMachineId;
  }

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

  void _onStartChanged(String value) {
    final duration = _fixedDuration;
    final start = _parse(value);
    if (duration != null && start != null) {
      _end.text = _clock(math.min(start + duration, 1440));
    }
    setState(() {});
  }

  Future<void> _pickTime(bool isStart) async {
    final current = _parse(isStart ? _start.text : _end.text) ?? 420;
    final initial = current >= 1440
        ? const TimeOfDay(hour: 23, minute: 59)
        : TimeOfDay(hour: current ~/ 60, minute: current % 60);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final minute = picked.hour * 60 + picked.minute;
    if (isStart) {
      _onStartChanged(_clock(minute));
      _start.text = _clock(minute);
    } else {
      _end.text = _clock(minute);
      setState(() {});
    }
  }

  Widget _timeField({
    required TextEditingController controller,
    required String label,
    required bool isStart,
    required String? Function(String?) validator,
    bool readOnly = false,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: readOnly
            ? null
            : IconButton(
                tooltip: 'Pilih jam',
                icon: const Icon(Icons.schedule_outlined),
                onPressed: () => _pickTime(isStart),
              ),
      ),
      onChanged: onChanged,
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final startMinute = _parse(_start.text);
    final endMinute = _parse(_end.text);
    final conflictWarnings = <String>[];
    final conflictMachineId = draft != null
        ? draft['machineId'] as int?
        : _machine;
    if (conflictMachineId != null &&
        startMinute != null &&
        endMinute != null &&
        endMinute > startMinute) {
      for (final other in widget.entries) {
        if (other['machineId'] != conflictMachineId) continue;
        if (draft != null && other['id'] == draft['id']) continue;
        final otherStart = other['start'] as int;
        final otherEnd = other['end'] as int;
        if (startMinute < otherEnd && otherStart < endMinute) {
          conflictWarnings.add(
            '${other['spk']} '
            '(${_clock(math.max(startMinute, otherStart))}'
            '–${_clock(math.min(endMinute, otherEnd))})',
          );
        }
      }
    }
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
                DropdownButtonFormField<int>(
                  initialValue: _machine,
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
                  onChanged: (value) => setState(() => _machine = value),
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
                _timeField(
                  controller: _start,
                  label: 'Mulai (JJ.MM)',
                  isStart: true,
                  onChanged: _onStartChanged,
                  validator: (value) {
                    final start = _parse(value);
                    return start == null || start >= 1440
                        ? 'Masukkan jam mulai yang valid'
                        : null;
                  },
                ),
                _timeField(
                  controller: _end,
                  label: 'Selesai (JJ.MM)',
                  isStart: false,
                  onChanged: (_) => setState(() {}),
                  validator: (value) {
                    final end = _parse(value);
                    return end == null || end <= (_parse(_start.text) ?? 1440)
                        ? 'Jam selesai harus setelah jam mulai, maksimal 24.00'
                        : null;
                  },
                ),
                if (startMinute != null &&
                    endMinute != null &&
                    endMinute > startMinute)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Durasi ${_formatDuration(endMinute - startMinute)}',
                      style: const TextStyle(color: Color(0xFF667085)),
                    ),
                  ),
                if (conflictWarnings.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _conflictColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: _conflictText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bentrok dengan ${conflictWarnings.join(', ')}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _conflictText,
                            ),
                          ),
                        ),
                      ],
                    ),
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
              'machineId': _machine,
              'spk': _spk.text.trim(),
              'product': _product.text.trim(),
              'target': double.parse(_target.text.trim().replaceAll(',', '.')),
            });
          },
          child: const Text('Simpan draf'),
        ),
      ],
    );
  }
}
