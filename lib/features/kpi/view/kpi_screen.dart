import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../production/shared/widgets/production_panel_decoration.dart';
import '../model/kpi.dart';
import '../repository/kpi_repository.dart';

/// Workspace & Analytics > KPI & Ratio: rendemen, waste, dan reject per
/// proses & mesin untuk bulan berjalan s.d. tanggal terpilih.
class KpiScreen extends StatefulWidget {
  final KpiRepository? repository;

  /// Tanggal awal (default hari ini); untuk test.
  final DateTime? initialDate;
  const KpiScreen({super.key, this.repository, this.initialDate});

  @override
  State<KpiScreen> createState() => _KpiScreenState();
}

/// Catatan sumber/keterbatasan data per KPI, tampil di bawah tabel.
const Map<String, String> _kNotes = {
  'washing': 'Sumber: laporan Produktivitas Washing. Waste = bahan tenggelam.',
  'broker': 'Sumber: laporan Produktivitas Broker.',
  'mixer':
      'Sumber: Dashboard Produktifitas. Rendemen di atas 100% berarti output tercatat lebih besar dari input (mis. bahan tambahan yang tidak tercatat sebagai input).',
  'inject':
      'Berat label hasil inject tidak dicatat, jadi reject dihitung sebagai kg reject per 1.000 pcs hasil. Perbandingan antar mesin bersifat kasar karena berat produk tiap mesin berbeda.',
};

class _KpiScreenState extends State<KpiScreen> {
  late final KpiRepository _repo =
      widget.repository ?? KpiRepository(api: ApiClient());
  late DateTime _date = _dateOnly(widget.initialDate ?? DateTime.now());
  KpiResult? _result;

  /// Periode pembanding: bulan lalu di tanggal yang sama (jumlah hari sama).
  KpiResult? _previous;
  String _error = '';
  bool _loading = false;
  int _request = 0;
  String? _selectedKpiKey;
  bool _customRange = false;
  DateTime? _customFrom;
  DateTime? _customTo;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  static String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  @override
  void initState() {
    super.initState();
    _load();
  }

  ({DateTime from, DateTime to}) _currentRange() {
    if (_customRange && _customFrom != null && _customTo != null) {
      return (from: _dateOnly(_customFrom!), to: _dateOnly(_customTo!));
    }
    return (from: DateTime(_date.year, _date.month, 1), to: _dateOnly(_date));
  }

  static DateTime _previousMonthSameDay(DateTime d) {
    final year = d.month == 1 ? d.year - 1 : d.year;
    final month = d.month == 1 ? 12 : d.month - 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, math.min(d.day, lastDay));
  }

  ({DateTime from, DateTime to}) _previousRangeFor(
    ({DateTime from, DateTime to}) current,
  ) {
    if (!_customRange) {
      // Mode MTD: pembandingnya bulan lalu di tanggal yang sama (jumlah
      // hari sama), bukan akhir bulan lalu.
      final prevTo = _previousMonthSameDay(current.to);
      return (from: DateTime(prevTo.year, prevTo.month, 1), to: prevTo);
    }
    final length = current.to.difference(current.from).inDays + 1;
    final prevTo = current.from.subtract(const Duration(days: 1));
    return (from: prevTo.subtract(Duration(days: length - 1)), to: prevTo);
  }

  Future<KpiResult> _fetchRange(DateTime from, DateTime to, bool custom) {
    return custom
        ? _repo.loadRange(_ymd(from), _ymd(to))
        : _repo.load(_ymd(to));
  }

  Future<KpiResult?> _loadPreviousRange(
    DateTime from,
    DateTime to,
    bool custom,
  ) async {
    try {
      return await _fetchRange(from, to, custom);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    final custom = _customRange && _customFrom != null && _customTo != null;
    final current = _currentRange();
    final previousRange = _previousRangeFor(current);
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final currentFuture = _fetchRange(current.from, current.to, custom);
      final previousFuture = _loadPreviousRange(
        previousRange.from,
        previousRange.to,
        custom,
      );
      final r = await currentFuture;
      final previous = await previousFuture;
      if (!mounted || request != _request) return;
      setState(() {
        _result = r;
        _previous = previous;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 3),
      lastDate: _dateOnly(now),
      helpText: 'KPI bulan berjalan s.d. tanggal',
    );
    if (picked == null || picked == _date) return;
    if (!mounted) return;
    setState(() {
      _date = picked;
      _customRange = false;
      _result = null;
    });
    await _load();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final current = _currentRange();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: current.from, end: current.to),
      firstDate: DateTime(now.year - 3),
      lastDate: _dateOnly(now),
      helpText: 'Pilih rentang KPI',
      saveText: 'Pakai Rentang',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customRange = true;
      _customFrom = picked.start;
      _customTo = picked.end;
    });
    await _load();
  }

  int _selectedIndex(KpiResult r) {
    final index = r.kpis.indexWhere((k) => k.key == _selectedKpiKey);
    return index >= 0 ? index : 0;
  }

  Widget _processTabs(KpiResult r) {
    final selected = _selectedIndex(r);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (i, k) in r.kpis.indexed)
          ChoiceChip(
            key: ValueKey('kpi-tab-${k.key}'),
            label: Text(k.label.isEmpty ? k.key : k.label),
            selected: i == selected,
            selectedColor: kProductionPrimary.withValues(alpha: 0.15),
            labelStyle: TextStyle(
              fontWeight: FontWeight.w700,
              color: i == selected
                  ? kProductionPrimary
                  : const Color(0xFF475569),
            ),
            onSelected: (_) => setState(() => _selectedKpiKey = k.key),
          ),
      ],
    );
  }

  KpiBlock? _previousBlock(String key) =>
      _previous?.kpis.where((k) => k.key == key).firstOrNull;

  Widget _selectedCard(KpiResult r) {
    final k = r.kpis[_selectedIndex(r)];
    return _KpiCard(
      key: ValueKey('kpi-card-${k.key}'),
      block: k,
      previous: _previousBlock(k.key),
      note: _kNotes[k.key],
    );
  }

  String _rangeText(String from, String to) {
    if (from.isEmpty) return '';
    final f = DateTime.tryParse(from);
    final t = DateTime.tryParse(to);
    if (f == null || t == null) return '$from – $to';
    final fmt = DateFormat('d MMM yyyy');
    return '${DateFormat('d').format(f)} – ${fmt.format(t)}';
  }

  String _periodLabel() {
    final r = _result;
    if (r == null) return '';
    final main = _rangeText(r.from, r.to);
    if (main.isEmpty) return '';
    final previous = _previous;
    if (previous == null) return main;
    final compared = _rangeText(previous.from, previous.to);
    return compared.isEmpty ? main : '$main · dibandingkan $compared';
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              _header(),
              const SizedBox(height: 16),
              if (r == null && _loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error.isNotEmpty)
                _Panel(
                  child: _Message(
                    icon: Icons.cloud_off_outlined,
                    title: 'KPI belum dapat dimuat',
                    body: _error,
                    action: TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba lagi'),
                    ),
                  ),
                )
              else if (r != null && r.kpis.isEmpty)
                const _Panel(
                  child: _Message(
                    icon: Icons.lock_outline,
                    title: 'Belum ada KPI untuk Anda',
                    body:
                        'KPI tampil untuk proses produksi yang Anda punya aksesnya.',
                  ),
                )
              else if (r != null)
                Opacity(opacity: _loading ? 0.5 : 1, child: _selectedCard(r)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final period = _periodLabel();
    final result = _result;
    final title = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: kProductionPrimary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.analytics_outlined,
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
                'KPI & Ratio',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                period.isEmpty ? 'Bulan berjalan' : period,
                key: const ValueKey('kpi-period'),
                style: const TextStyle(fontSize: 14, color: Color(0xFF475569)),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('kpi-date'),
          onPressed: _pickDate,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          icon: const Icon(Icons.calendar_month_outlined, size: 18),
          label: Text(DateFormat('d MMM yyyy').format(_date)),
        ),
        OutlinedButton.icon(
          key: const ValueKey('kpi-range'),
          onPressed: _loading ? null : _pickRange,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          icon: const Icon(Icons.date_range_outlined, size: 18),
          label: Text(
            _customRange && _customFrom != null && _customTo != null
                ? '${DateFormat('d MMM').format(_customFrom!)} – '
                      '${DateFormat('d MMM yyyy').format(_customTo!)}'
                : 'Rentang',
          ),
        ),
        IconButton.outlined(
          tooltip: 'Muat ulang',
          onPressed: _loading ? null : _load,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          icon: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kProductionPrimary,
                  ),
                )
              : const Icon(Icons.refresh),
        ),
      ],
    );
    return _Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 540 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 16), actions],
                );
              }
              return Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 16),
                  actions,
                ],
              );
            },
          ),
          if (result != null && result.kpis.isNotEmpty) ...[
            const SizedBox(height: 12),
            _processTabs(result),
          ],
        ],
      ),
    );
  }
}

// ---------------- kartu per KPI ----------------

final _fmt = NumberFormat('#,##0.##', 'en_US');
String _n(num? v) => v == null ? '-' : _fmt.format(v);
String _withUnit(num? v, String unit) {
  if (v == null) return '-';
  return unit == '%' ? '${_n(v)}%' : '${_n(v)} $unit';
}

String _primaryMetricKey(KpiBlock block) => switch (block.key) {
  'inject' => 'reject_per_1000',
  'mixer' => 'output',
  _ => 'rendemen',
};

List<String> _availableChartMetrics(KpiBlock block) {
  if (block.key == 'inject') {
    return block.rows.any((r) => r.rejectPer1000 != null)
        ? const ['reject_per_1000']
        : const [];
  }
  if (block.key == 'mixer') {
    return block.rows.any((r) => r.output != null)
        ? const ['output']
        : const [];
  }
  return [
    if (block.rows.any((r) => r.rendemen != null)) 'rendemen',
    if (block.rows.any((r) => r.waste != null)) 'waste',
  ];
}

num? _rowValue(KpiRow row, String metricKey) => switch (metricKey) {
  'rendemen' => row.rendemen,
  'waste' => row.waste,
  'reject_per_1000' => row.rejectPer1000,
  _ => row.output,
};

Object? _rowSortValue(KpiRow row, String blockKey, int column) =>
    switch (blockKey) {
      'inject' => switch (column) {
        0 => row.mesin,
        1 => row.pcs,
        2 => row.reject,
        3 => row.rejectPer1000,
        _ => row.dokumen,
      },
      'mixer' => column == 0 ? row.mesin : row.output,
      _ => switch (column) {
        0 => row.mesin,
        1 => row.input,
        2 => row.output,
        3 => row.rendemen,
        4 => row.waste,
        _ => row.dokumen,
      },
    };

List<String> _detailLabels(String blockKey) => switch (blockKey) {
  'inject' => const [
    'Mesin',
    'Hasil (pcs)',
    'Reject (kg)',
    'Reject / 1.000 pcs (kg)',
    'Dokumen',
  ],
  'mixer' => const ['Mesin', 'Output (kg)'],
  _ => const [
    'Mesin',
    'Input (kg)',
    'Output (kg)',
    'Rendemen',
    'Waste',
    'Dokumen',
  ],
};

bool _columnGoodHigh(String blockKey, int column) => switch (blockKey) {
  'inject' => column != 2 && column != 3,
  'mixer' => true,
  _ => column != 4,
};

String _detailSubtitle(KpiBlock block, KpiRow row, int column) {
  final value = _rowSortValue(row, block.key, column) as num?;
  if (value == null) return '';
  final goodHigh = _columnGoodHigh(block.key, column);
  final entries = <(String, num)>[
    for (final r in block.rows)
      if (_rowSortValue(r, block.key, column) case final v?)
        (r.mesin, v as num),
  ];
  final sorted = [...entries]
    ..sort((a, b) => goodHigh ? b.$2.compareTo(a.$2) : a.$2.compareTo(b.$2));
  final rank = sorted.indexWhere((e) => e.$1 == row.mesin) + 1;
  final parts = <String>['Peringkat $rank/${entries.length}'];
  final best = _extremeMesin(
    block.rows,
    (r) => _rowSortValue(r, block.key, column) as num?,
    wantMax: goodHigh,
  );
  final worst = _extremeMesin(
    block.rows,
    (r) => _rowSortValue(r, block.key, column) as num?,
    wantMax: !goodHigh,
  );
  if (row.mesin == best) parts.add('Terbaik');
  if (row.mesin == worst) parts.add('Terburuk');
  final isShareColumn =
      (block.key == 'inject' && column == 1) ||
      (block.key == 'mixer' && column == 1) ||
      (block.key != 'inject' &&
          block.key != 'mixer' &&
          (column == 1 || column == 2));
  if (isShareColumn) {
    final total = entries.fold<num>(0, (sum, e) => sum + e.$2);
    if (total > 0) {
      final share = value / total * 100;
      parts.add(
        '${NumberFormat('#,##0.#', 'id_ID').format(share)}% dari total',
      );
    }
  }
  return parts.join(' · ');
}

typedef _DeltaInfo = ({String text, Color color, bool up});

_DeltaInfo? _deltaInfo(KpiMetric metric, num? current, num? previous) {
  if (current == null || previous == null) return null;
  final delta = current - previous;
  final isTotal = metric.key == 'input' || metric.key == 'output';
  final bool? good = isTotal
      ? null
      : (metric.good == 'low' ? delta <= 0 : delta >= 0);
  final color = good == null
      ? const Color(0xFF64748B)
      : good
      ? kProductionOutput
      : const Color(0xFFB42318);
  final sign = delta > 0
      ? '+'
      : delta < 0
      ? '-'
      : '';
  final magnitude = _n(delta.abs());
  final text = metric.unit == '%'
      ? '$sign$magnitude pts'
      : metric.unit.isEmpty
      ? '$sign$magnitude'
      : '$sign$magnitude ${metric.unit}';
  return (text: text, color: color, up: delta > 0);
}

String _chartMetricLabel(String metricKey) => switch (metricKey) {
  'rendemen' => 'Rendemen',
  'waste' => 'Waste',
  'reject_per_1000' => 'Reject / 1.000 pcs',
  _ => 'Output',
};

String _chartMetricUnit(KpiBlock block, String metricKey) =>
    switch (metricKey) {
      'rendemen' || 'waste' => '%',
      'reject_per_1000' => 'kg',
      _ => block.unit,
    };

bool _chartMetricGoodHigh(String metricKey) =>
    metricKey != 'waste' && metricKey != 'reject_per_1000';

String? _extremeMesin(
  List<KpiRow> rows,
  num? Function(KpiRow row) pick, {
  required bool wantMax,
}) {
  String? extremeMesin;
  num? extremeValue;
  num? minValue;
  num? maxValue;
  for (final row in rows) {
    final value = pick(row);
    if (value == null) continue;
    minValue = minValue == null || value < minValue ? value : minValue;
    maxValue = maxValue == null || value > maxValue ? value : maxValue;
    if (extremeValue == null ||
        (wantMax ? value > extremeValue : value < extremeValue)) {
      extremeValue = value;
      extremeMesin = row.mesin;
    }
  }
  if (extremeMesin == null || minValue == maxValue) return null;
  return extremeMesin;
}

class _KpiCard extends StatefulWidget {
  final KpiBlock block;

  /// Blok yang sama pada periode pembanding (bulan lalu), bila tersedia.
  final KpiBlock? previous;
  final String? note;
  const _KpiCard({super.key, required this.block, this.previous, this.note});

  @override
  State<_KpiCard> createState() => _KpiCardState();
}

class _KpiCardState extends State<_KpiCard> {
  String? _metricKey;
  String? _highlightedMesin;
  int? _sortColumn;
  bool _sortAscending = true;

  @override
  void initState() {
    super.initState();
    _metricKey = _primaryMetricKey(widget.block);
  }

  void _toggleHighlight(String mesin) {
    setState(() {
      _highlightedMesin = _highlightedMesin == mesin ? null : mesin;
    });
  }

  void _showMachineDetail(String mesin) {
    final matches = widget.block.rows.where((r) => r.mesin == mesin);
    if (matches.isEmpty) return;
    final row = matches.first;
    showDialog<void>(
      context: context,
      builder: (_) => _MachineDetailDialog(block: widget.block, row: row),
    );
  }

  void _onSortColumn(int column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final note = widget.note;
    final chartMetrics = _availableChartMetrics(block);
    final selectedMetric = chartMetrics.contains(_metricKey)
        ? _metricKey!
        : (chartMetrics.isEmpty ? null : chartMetrics.first);
    return _Panel(
      child: Column(
        key: ValueKey('kpi-${block.key}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            block.label,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (block.error.isNotEmpty)
            Text(block.error, style: const TextStyle(color: Color(0xFFB91C1C)))
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                // Landscape: grid 4 item selebar kartu. Portrait: 2 item
                // per baris agar angka tetap terbaca.
                final isPortrait =
                    MediaQuery.orientationOf(context) == Orientation.portrait;
                final columns = isPortrait ? 2 : 4;
                final tileWidth =
                    (constraints.maxWidth - 12 * (columns - 1)) / columns;
                // Semua tile sama lebar & tinggi; baris terakhir yang tidak
                // penuh tetap memakai ukuran slot yang sama.
                final tileHeight = 66 + 54 * scale;
                final previous = widget.previous;
                num? previousMetricValue(String key) => previous?.metrics
                    .where((m) => m.key == key)
                    .firstOrNull
                    ?.value;
                String? targetTextOf(KpiMetric m) => m.target == null
                    ? null
                    : 'Target ${m.good == 'low' ? '≤' : '≥'} '
                          '${_withUnit(m.target, m.unit)}';
                final inputMetric = block.input == null
                    ? null
                    : KpiMetric(
                        key: 'input',
                        label: 'Total input',
                        value: block.input,
                        unit: block.unit,
                        good: '',
                      );
                final outputMetric =
                    block.output == null || block.key == 'inject'
                    ? null
                    : KpiMetric(
                        key: 'output',
                        label: 'Total output',
                        value: block.output,
                        unit: block.unit,
                        good: '',
                      );
                final tiles = <Widget>[
                  for (final m in block.metrics)
                    _MetricTile(
                      metric: m,
                      width: tileWidth,
                      height: tileHeight,
                      delta: _deltaInfo(m, m.value, previousMetricValue(m.key)),
                      targetText: targetTextOf(m),
                    ),
                  if (inputMetric != null)
                    _MetricTile(
                      width: tileWidth,
                      height: tileHeight,
                      metric: inputMetric,
                      delta: _deltaInfo(
                        inputMetric,
                        inputMetric.value,
                        previous?.input,
                      ),
                      targetText: targetTextOf(inputMetric),
                    ),
                  if (outputMetric != null)
                    _MetricTile(
                      width: tileWidth,
                      height: tileHeight,
                      metric: outputMetric,
                      delta: _deltaInfo(
                        outputMetric,
                        outputMetric.value,
                        previous?.output,
                      ),
                      targetText: targetTextOf(outputMetric),
                    ),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var start = 0; start < tiles.length; start += columns)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: start + columns < tiles.length ? 12 : 0,
                        ),
                        child: Row(
                          children: [
                            for (
                              var i = start;
                              i < math.min(start + columns, tiles.length);
                              i++
                            ) ...[
                              tiles[i],
                              if (i + 1 <
                                  math.min(start + columns, tiles.length))
                                const SizedBox(width: 12),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            if (selectedMetric != null) ...[
              const Padding(
                padding: EdgeInsets.only(top: 20, bottom: 8),
                child: Text(
                  'Perbandingan per mesin',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              if (chartMetrics.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final metricKey in chartMetrics)
                        ChoiceChip(
                          label: Text(_chartMetricLabel(metricKey)),
                          selected: metricKey == selectedMetric,
                          onSelected: (_) =>
                              setState(() => _metricKey = metricKey),
                        ),
                    ],
                  ),
                ),
              _MachineBars(
                block: block,
                metricKey: selectedMetric,
                highlightedMesin: _highlightedMesin,
                onBarTap: _toggleHighlight,
              ),
            ],
            if (block.rows.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 20, bottom: 8),
                child: Text(
                  'Rincian per mesin',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              if (block.key != 'mixer')
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Badge hijau = terbaik, merah = terburuk pada periode ini.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Ketuk judul kolom untuk mengurutkan, ketuk baris untuk '
                  'detail mesin.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                ),
              ),
              _MesinTable(
                block: block,
                highlightedMesin: _highlightedMesin,
                onRowTap: _showMachineDetail,
                sortColumn: _sortColumn,
                sortAscending: _sortAscending,
                onSortColumn: _onSortColumn,
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Belum ada produksi pada periode ini.',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
          ],
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(
              note,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ],
      ),
    );
  }
}

IconData _metricIcon(KpiMetric metric) => switch (metric.key) {
  'rendemen' => Icons.percent_rounded,
  'waste' => Icons.delete_outline,
  'reject_per_1000' => Icons.report_problem_outlined,
  'input' => Icons.arrow_downward_rounded,
  'output' => Icons.arrow_upward_rounded,
  _ => metric.unit == '%' ? Icons.percent_rounded : Icons.analytics_outlined,
};

class _MetricTile extends StatelessWidget {
  final KpiMetric metric;
  final double width;
  final double height;
  final _DeltaInfo? delta;
  final String? targetText;
  const _MetricTile({
    required this.metric,
    required this.width,
    required this.height,
    this.delta,
    this.targetText,
  });

  @override
  Widget build(BuildContext context) {
    final primary = metric.unit == '%' || metric.key == 'reject_per_1000';
    final delta = this.delta;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primary ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: primary
                      ? kProductionPrimary.withValues(alpha: 0.12)
                      : const Color(0xFFEFF2F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  _metricIcon(metric),
                  size: 16,
                  color: primary ? kProductionPrimary : const Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  metric.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _withUnit(metric.value, metric.unit),
              maxLines: 1,
              style: TextStyle(
                fontSize: primary ? 25 : 20,
                color: primary
                    ? const Color(0xFF17417A)
                    : const Color(0xFF0F172A),
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (delta != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  delta.up
                      ? Icons.arrow_upward_rounded
                      : delta.text.startsWith('-')
                      ? Icons.arrow_downward_rounded
                      : Icons.trending_flat_rounded,
                  size: 12,
                  color: delta.color,
                ),
                const SizedBox(width: 3),
                Text(
                  delta.text,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: delta.color,
                  ),
                ),
                const SizedBox(width: 4),
                const Text(
                  'vs bln lalu',
                  style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                ),
                if (targetText != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      targetText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MachineBars extends StatelessWidget {
  final KpiBlock block;
  final String metricKey;
  final String? highlightedMesin;
  final ValueChanged<String>? onBarTap;
  const _MachineBars({
    required this.block,
    required this.metricKey,
    this.highlightedMesin,
    this.onBarTap,
  });

  @override
  Widget build(BuildContext context) {
    final entries = <(String, num)>[
      for (final row in block.rows)
        if (_rowValue(row, metricKey) case final value?) (row.mesin, value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (entries.isEmpty) return const SizedBox.shrink();
    final goodHigh = _chartMetricGoodHigh(metricKey);
    final bestMesin = _extremeMesin(
      block.rows,
      (r) => _rowValue(r, metricKey),
      wantMax: goodHigh,
    );
    final worstMesin = _extremeMesin(
      block.rows,
      (r) => _rowValue(r, metricKey),
      wantMax: !goodHigh,
    );
    final maxValue = entries.first.$2.toDouble();
    final visible = entries.take(10).toList();
    final unit = _chartMetricUnit(block, metricKey);
    final baseColor = goodHigh ? kProductionPrimary : const Color(0xFFDC6803);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (mesin, value) in visible)
          InkWell(
            onTap: onBarTap == null ? null : () => onBarTap!(mesin),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: mesin == highlightedMesin
                    ? const Color(0xFFEFF6FF)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: mesin == highlightedMesin
                      ? kProductionPrimary
                      : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 150,
                    child: Text(
                      mesin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: mesin == highlightedMesin
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: maxValue == 0
                            ? 0
                            : (value.toDouble() / maxValue).clamp(0.02, 1.0),
                        child: Container(
                          height: 16,
                          decoration: BoxDecoration(
                            color: mesin == bestMesin
                                ? kProductionOutput
                                : mesin == worstMesin
                                ? const Color(0xFFB42318)
                                : baseColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 88,
                    child: Text(
                      _withUnit(value, unit),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 13,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            _LegendDot(color: kProductionOutput, label: 'Terbaik'),
            _LegendDot(color: const Color(0xFFB42318), label: 'Terburuk'),
            _LegendDot(color: baseColor, label: _chartMetricLabel(metricKey)),
          ],
        ),
        if (entries.length > visible.length)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '+${entries.length - visible.length} mesin lain ada di tabel '
              'di bawah.',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
        ),
      ],
    );
  }
}

class _CellText extends StatelessWidget {
  final String text;

  /// null = biasa, 'best' = terbaik, 'worst' = terburuk.
  final String? kind;
  const _CellText({required this.text, this.kind});

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 13,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    if (kind == null) {
      return Text(
        text,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final best = kind == 'best';
    final color = best ? kProductionOutput : const Color(0xFFB42318);
    final background = best ? const Color(0xFFE6F4EA) : const Color(0xFFFFE9E7);
    return Tooltip(
      message: best ? 'Terbaik pada periode ini' : 'Terburuk pada periode ini',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              best ? Icons.check_circle_outline : Icons.warning_amber_rounded,
              size: 14,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              text,
              style: style.copyWith(fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _MachineDetailDialog extends StatelessWidget {
  final KpiBlock block;
  final KpiRow row;
  const _MachineDetailDialog({required this.block, required this.row});

  @override
  Widget build(BuildContext context) {
    final labels = _detailLabels(block.key);
    final cellTexts = switch (block.key) {
      'inject' => [
        row.mesin,
        _n(row.pcs),
        _n(row.reject),
        _n(row.rejectPer1000),
        _n(row.dokumen),
      ],
      'mixer' => [row.mesin, _n(row.output)],
      _ => [
        row.mesin,
        _n(row.input),
        _n(row.output),
        _withUnit(row.rendemen, '%'),
        _withUnit(row.waste, '%'),
        _n(row.dokumen),
      ],
    };
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.mesin),
          const SizedBox(height: 2),
          Text(
            block.label,
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 1; i < labels.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              labels[i],
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _detailSubtitle(block, row, i),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        cellTexts[i],
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < labels.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _MesinTable extends StatelessWidget {
  final KpiBlock block;
  final String? highlightedMesin;
  final ValueChanged<String>? onRowTap;
  final int? sortColumn;
  final bool sortAscending;
  final ValueChanged<int>? onSortColumn;
  const _MesinTable({
    required this.block,
    this.highlightedMesin,
    this.onRowTap,
    this.sortColumn,
    this.sortAscending = true,
    this.onSortColumn,
  });

  @override
  Widget build(BuildContext context) {
    final (cols, cells) = switch (block.key) {
      'inject' => (
        [
          'Mesin',
          'Hasil (pcs)',
          'Reject (kg)',
          'Reject / 1.000 pcs (kg)',
          'Dokumen',
        ],
        (KpiRow r) => [
          r.mesin,
          _n(r.pcs),
          _n(r.reject),
          _n(r.rejectPer1000),
          _n(r.dokumen),
        ],
      ),
      'mixer' => (
        ['Mesin', 'Output (kg)'],
        (KpiRow r) => [r.mesin, _n(r.output)],
      ),
      _ => (
        ['Mesin', 'Input (kg)', 'Output (kg)', 'Rendemen', 'Waste', 'Dokumen'],
        (KpiRow r) => [
          r.mesin,
          _n(r.input),
          _n(r.output),
          _withUnit(r.rendemen, '%'),
          _withUnit(r.waste, '%'),
          _n(r.dokumen),
        ],
      ),
    };
    final badges = <String, Map<int, String>>{};
    void mark(String? mesin, int column, String kind) {
      if (mesin == null) return;
      badges.putIfAbsent(mesin, () => {})[column] = kind;
    }

    if (block.key == 'inject') {
      mark(
        _extremeMesin(block.rows, (r) => r.rejectPer1000, wantMax: false),
        3,
        'best',
      );
      mark(
        _extremeMesin(block.rows, (r) => r.rejectPer1000, wantMax: true),
        3,
        'worst',
      );
    } else if (block.key != 'mixer') {
      mark(
        _extremeMesin(block.rows, (r) => r.rendemen, wantMax: true),
        3,
        'best',
      );
      mark(
        _extremeMesin(block.rows, (r) => r.rendemen, wantMax: false),
        3,
        'worst',
      );
      mark(
        _extremeMesin(block.rows, (r) => r.waste, wantMax: false),
        4,
        'best',
      );
      mark(
        _extremeMesin(block.rows, (r) => r.waste, wantMax: true),
        4,
        'worst',
      );
    }
    final displayRows = [...block.rows];
    if (sortColumn != null) {
      final column = sortColumn!;
      displayRows.sort((a, b) {
        final av = _rowSortValue(a, block.key, column);
        final bv = _rowSortValue(b, block.key, column);
        if (av == null && bv == null) return 0;
        if (av == null) return 1;
        if (bv == null) return -1;
        final cmp = av is num && bv is num
            ? av.compareTo(bv)
            : av.toString().toLowerCase().compareTo(
                bv.toString().toLowerCase(),
              );
        return sortAscending ? cmp : -cmp;
      });
    }
    final flexes = <int>[
      for (var i = 0; i < cols.length; i++)
        i == 0 ? 3 : (i == cols.length - 1 ? 1 : 2),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        // Tabel selebar kartu; di layar sempit lebar minimum dipertahankan
        // dan tabel bisa di-scroll horizontal.
        final tableWidth = math.max(constraints.maxWidth, 620.0);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: kProductionBorder),
                borderRadius: BorderRadius.circular(8),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: const Color(0xFFEFF4FA),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        for (final (i, label) in cols.indexed)
                          Expanded(
                            flex: flexes[i],
                            child: InkWell(
                              onTap: onSortColumn == null
                                  ? null
                                  : () => onSortColumn!(i),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisAlignment: i == 0
                                      ? MainAxisAlignment.start
                                      : MainAxisAlignment.end,
                                  children: [
                                    if (sortColumn == i) ...[
                                      Icon(
                                        sortAscending
                                            ? Icons.arrow_upward_rounded
                                            : Icons.arrow_downward_rounded,
                                        size: 14,
                                        color: kProductionPrimary,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: i == 0
                                            ? TextAlign.left
                                            : TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF334155),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final (index, r) in displayRows.indexed)
                    InkWell(
                      onTap: onRowTap == null ? null : () => onRowTap!(r.mesin),
                      child: Container(
                        decoration: BoxDecoration(
                          color: r.mesin == highlightedMesin
                              ? const Color(0xFFEFF6FF)
                              : index.isOdd
                              ? const Color(0xFFF8FAFC)
                              : Colors.white,
                          border: const Border(
                            top: BorderSide(color: kProductionBorder),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            for (final (column, c) in cells(r).indexed)
                              Expanded(
                                flex: flexes[column],
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: column == 0
                                      ? _CellText(
                                          text: c,
                                          kind: badges[r.mesin]?[column],
                                        )
                                      : Align(
                                          alignment: Alignment.centerRight,
                                          child: _CellText(
                                            text: c,
                                            kind: badges[r.mesin]?[column],
                                          ),
                                        ),
                                ),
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
      },
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _Panel({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: productionPanelDecoration(),
    child: child,
  );
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final Widget? action;
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        Icon(icon, size: 32, color: const Color(0xFF94A3B8)),
        const SizedBox(height: 10),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        if (action != null) ...[const SizedBox(height: 8), action!],
      ],
    ),
  );
}
