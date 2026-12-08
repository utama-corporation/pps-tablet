import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/api_client.dart';
import 'production_panel_decoration.dart';

String _hhmm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}.'
    '${(minute % 60).toString().padLeft(2, '0')}';

String scheduleUnitForArea(String area) => area == 'inject' ? 'pcs' : 'kg';

String _fmtNum(num value) => NumberFormat('#,##0.##', 'id_ID').format(value);

/// Satu jadwal terbit dari Scheduler (`/api/scheduler/{area}`) yang relevan
/// untuk ditarik menjadi produksi.
class ScheduleEntryInfo {
  final int id;
  final String area;
  final int machineId;
  final String machineName;
  final String spk;
  final String product;
  final num? target;
  final int startMinute;
  final int endMinute;
  final DateTime date;
  final String unit;
  final bool published;

  /// Nomor produksi hasil tarikan jadwal ini; kosong bila belum ditarik.
  final String productionNo;

  const ScheduleEntryInfo({
    required this.id,
    required this.area,
    required this.machineId,
    required this.machineName,
    required this.spk,
    required this.product,
    required this.target,
    required this.startMinute,
    required this.endMinute,
    required this.date,
    required this.unit,
    required this.published,
    this.productionNo = '',
  });

  factory ScheduleEntryInfo.fromJson(
    Map<String, dynamic> json, {
    required String area,
    required DateTime date,
    required String unit,
  }) {
    int parseInt(Object? v) =>
        v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    num? parseNum(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');
    return ScheduleEntryInfo(
      id: parseInt(json['id']),
      area: area,
      machineId: parseInt(json['machineId']),
      machineName: '${json['machine'] ?? ''}',
      spk: '${json['spk'] ?? ''}',
      product: '${json['product'] ?? ''}',
      target: parseNum(json['target']),
      startMinute: parseInt(json['start']),
      endMinute: parseInt(json['end']),
      date: date,
      unit: unit,
      published: json['published'] == true,
      productionNo: '${json['productionNo'] ?? ''}',
    );
  }

  String get timeRange => '${_hhmm(startMinute)}–${_hhmm(endMinute)}';

  String get targetText => target == null
      ? '-'
      : '${_fmtNum(target!)}${unit.isEmpty ? '' : ' $unit'}';
}

typedef ScheduleLoader =
    Future<List<ScheduleEntryInfo>> Function(String area, DateTime date);

/// Strip jadwal hari ini milik mesin yang sedang dibuka, untuk ditempel di
/// header produksi. Senyap (tidak tampil) bila mesin belum dipilih, tidak
/// ada jadwal terbit, atau data gagal dimuat — header produksi tidak boleh
/// terganggu oleh masalah jadwal.
class ProductionScheduleStrip extends StatefulWidget {
  final String area;
  final int? machineId;
  final DateTime? date;
  final Color accentColor;
  final ValueChanged<ScheduleEntryInfo>? onPull;
  final ScheduleLoader? loader;

  const ProductionScheduleStrip({
    super.key,
    required this.area,
    this.machineId,
    this.date,
    required this.accentColor,
    this.onPull,
    this.loader,
  });

  @override
  State<ProductionScheduleStrip> createState() =>
      _ProductionScheduleStripState();
}

class _ProductionScheduleStripState extends State<ProductionScheduleStrip> {
  List<ScheduleEntryInfo> _entries = const [];
  int _generation = 0;

  DateTime get _effectiveDate =>
      DateUtils.dateOnly(widget.date ?? DateTime.now());

  bool get _isToday => DateUtils.isSameDay(_effectiveDate, DateTime.now());

  int get _nowMinute {
    final now = DateTime.now();
    return now.hour * 60 + now.minute;
  }

  bool _isCurrent(ScheduleEntryInfo entry) =>
      _isToday &&
      _nowMinute >= entry.startMinute &&
      _nowMinute < entry.endMinute;

  ScheduleEntryInfo? get _selected {
    if (_entries.isEmpty) return null;
    if (!_isToday) return _entries.first;
    final now = _nowMinute;
    for (final entry in _entries) {
      if (now >= entry.startMinute && now < entry.endMinute) return entry;
    }
    for (final entry in _entries) {
      if (entry.startMinute > now) return entry;
    }
    return _entries.last;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ProductionScheduleStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.area != widget.area ||
        oldWidget.machineId != widget.machineId ||
        oldWidget.date != widget.date) {
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<List<ScheduleEntryInfo>> _fetch(String area, DateTime date) async {
    final response = await ApiClient().getJson(
      '/api/scheduler/$area',
      query: {'date': DateFormat('yyyy-MM-dd').format(date)},
    );
    final data = response['data'];
    if (data is! Map<String, dynamic>) return const [];
    final raw = data['entries'];
    if (raw is! List) return const [];
    final unit = scheduleUnitForArea(area);
    return [
      for (final entry in raw.whereType<Map<String, dynamic>>())
        ScheduleEntryInfo.fromJson(entry, area: area, date: date, unit: unit),
    ];
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final machineId = widget.machineId;
    if (machineId == null) {
      if (mounted) setState(() => _entries = const []);
      return;
    }
    try {
      final loader = widget.loader ?? _fetch;
      final all = await loader(widget.area, _effectiveDate);
      if (!mounted || generation != _generation) return;
      final filtered = [
        for (final entry in all)
          if (entry.machineId == machineId && entry.published) entry,
      ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));
      setState(() => _entries = filtered);
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _entries = const []);
      }
    }
  }

  void _showList() {
    final accent = widget.accentColor;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Jadwal hari ini'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in _entries)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isCurrent(entry)
                        ? accent.withValues(alpha: 0.08)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kProductionBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.spk,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${entry.product} · ${entry.timeRange} · '
                              'Target ${entry.targetText}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF667085),
                              ),
                            ),
                            if (_isCurrent(entry))
                              const Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Text(
                                  'Sedang berlangsung',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: kProductionOutput,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (widget.onPull != null)
                        TextButton(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            widget.onPull!(entry);
                          },
                          child: const Text('Tarik'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    if (selected == null) return const SizedBox.shrink();
    final accent = widget.accentColor;
    final others = _entries.length - 1;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: _showList,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.event_note_outlined, size: 16, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Jadwal: ${selected.spk} · ${selected.timeRange} · '
                    'Target ${selected.targetText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1D23),
                    ),
                  ),
                ),
                if (others > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '+$others lain',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF667085),
                      ),
                    ),
                  ),
                if (widget.onPull != null) ...[
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: () => widget.onPull!(selected),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Tarik'),
                  ),
                ],
                const Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: Color(0xFF98A2B3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
