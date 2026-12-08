import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/api_client.dart';
import '../../../../features/mesin/model/mesin_model.dart';
import '../../../../features/shift/repository/shift_repository.dart';
import '../../broker/view/broker_production_input_screen.dart';
import '../../broker/widgets/broker_production_form_dialog.dart';
import '../../inject/view/inject_production_input_screen_v3.dart';
import '../../inject/widgets/inject_production_form_dialog.dart';
import '../../mixer/view/mixer_production_input_screen.dart';
import '../../mixer/widgets/mixer_production_form_dialog.dart';
import '../../washing/view/washing_production_input_screen.dart';
import '../../washing/widgets/washing_production_form_dialog.dart';
import 'production_schedule_strip.dart';

export 'production_schedule_strip.dart';

/// Jadwal terbit hari ini per mesin untuk badge kartu mesin; hanya yang
/// belum ditarik ke produksi. Kegagalan memuat menghasilkan map kosong.
Future<Map<int, ScheduleEntryInfo>> fetchTodayScheduleByMachine(
  String area,
) async {
  try {
    final now = DateTime.now();
    final date = DateUtils.dateOnly(now);
    final response = await ApiClient().getJson(
      '/api/scheduler/$area',
      query: {'date': DateFormat('yyyy-MM-dd').format(date)},
    );
    final data = response['data'];
    if (data is! Map<String, dynamic>) return {};
    final raw = data['entries'];
    if (raw is! List) return {};
    final unit = scheduleUnitForArea(area);
    final byMachine = <int, List<ScheduleEntryInfo>>{};
    for (final entry in raw.whereType<Map<String, dynamic>>()) {
      final info = ScheduleEntryInfo.fromJson(
        entry,
        area: area,
        date: date,
        unit: unit,
      );
      if (!info.published || info.productionNo.isNotEmpty) continue;
      (byMachine[info.machineId] ??= []).add(info);
    }
    final nowMinute = now.hour * 60 + now.minute;
    return {
      for (final entry in byMachine.entries)
        entry.key: _pickRelevantSchedule(entry.value, nowMinute),
    };
  } catch (_) {
    return {};
  }
}

ScheduleEntryInfo _pickRelevantSchedule(
  List<ScheduleEntryInfo> entries,
  int nowMinute,
) {
  final sorted = [...entries]
    ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
  for (final entry in sorted) {
    if (nowMinute >= entry.startMinute && nowMinute < entry.endMinute) {
      return entry;
    }
  }
  for (final entry in sorted) {
    if (entry.startMinute > nowMinute) return entry;
  }
  return sorted.first;
}

String _hhmm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';

/// Menandai jadwal sudah ditarik ke [productionNo]. Kegagalan hanya
/// memperingatkan pengguna; produksi yang sudah dibuat tidak dibatalkan.
Future<void> _markPulled(
  BuildContext context,
  ScheduleEntryInfo entry,
  String productionNo,
) async {
  if (productionNo.isEmpty) return;
  try {
    await ApiClient().postJson(
      '/api/scheduler/${entry.area}/drafts/${entry.id}/pull',
      query: {'date': DateFormat('yyyy-MM-dd').format(entry.date)},
      body: {'productionNo': productionNo},
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Produksi dibuat, tetapi penandaan jadwal gagal. '
            'Muat ulang Scheduler untuk memeriksa.',
          ),
        ),
      );
    }
  }
}

Future<ActiveShift?> _fetchShiftForArea(String area) => switch (area) {
  'mixer' => ShiftRepository.fetchMixerCurrentShift(),
  'inject' => ShiftRepository.fetchInjectCurrentShift(),
  _ => ShiftRepository.fetchCurrentShift(),
};

/// Membuka form produksi modul terkait, terisi dari [entry] jadwal:
/// mesin, tanggal, dan jam mulai–selesai. Shift hanya diisi bila jadwalnya
/// hari ini (shift yang sedang berjalan); sisanya (operator, jenis, dst.)
/// dilengkapi operator di form seperti biasa.
Future<void> openProductionFromSchedule(
  BuildContext context,
  ScheduleEntryInfo entry,
) async {
  if (!context.mounted) return;
  if (entry.productionNo.isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Jadwal ini sudah ditarik ke produksi ${entry.productionNo}.',
        ),
      ),
    );
    return;
  }
  final mstMesin = MstMesin(
    idMesin: entry.machineId,
    namaMesin: entry.machineName.isEmpty
        ? 'Mesin ${entry.machineId}'
        : entry.machineName,
    bagian: '',
    enable: true,
  );
  final isToday = DateUtils.isSameDay(entry.date, DateTime.now());
  final activeShift = isToday ? await _fetchShiftForArea(entry.area) : null;
  if (!context.mounted) return;
  final start = _hhmm(entry.startMinute);
  final end = _hhmm(entry.endMinute);

  switch (entry.area) {
    case 'washing':
      final created = await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => WashingProductionFormDialog(
          initialMesin: mstMesin,
          initialDate: entry.date,
          initialShift: activeShift?.shift,
          initialHourStart: start,
          initialHourEnd: end,
        ),
      );
      if (created != null && context.mounted) {
        final navigator = Navigator.of(context);
        await _markPulled(context, entry, created.noProduksi);
        await navigator.push(
          MaterialPageRoute(
            builder: (_) =>
                WashingProductionInputScreen(noProduksi: created.noProduksi),
          ),
        );
      }
    case 'broker':
      final created = await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => BrokerProductionFormDialog(
          initialMesin: mstMesin,
          initialDate: entry.date,
          initialShift: activeShift?.shift,
          initialHourStart: start,
          initialHourEnd: end,
        ),
      );
      if (created != null && context.mounted) {
        final navigator = Navigator.of(context);
        await _markPulled(context, entry, created.noProduksi);
        await navigator.push(
          MaterialPageRoute(
            builder: (_) =>
                BrokerProductionInputScreen(noProduksi: created.noProduksi),
          ),
        );
      }
    case 'mixer':
      final created = await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => MixerProductionFormDialog(
          initialMesin: mstMesin,
          initialDate: entry.date,
          initialShift: activeShift?.shift,
          initialHourStart: start,
          initialHourEnd: end,
        ),
      );
      if (created != null && context.mounted) {
        final navigator = Navigator.of(context);
        await _markPulled(context, entry, created.noProduksi);
        await navigator.push(
          MaterialPageRoute(
            builder: (_) =>
                MixerProductionInputScreen(noProduksi: created.noProduksi),
          ),
        );
      }
    case 'inject':
      final created = await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => InjectProductionFormDialog(
          initialMesin: mstMesin,
          initialDate: entry.date,
          initialShift: activeShift?.shift,
          initialHourStart: start,
          initialHourEnd: end,
        ),
      );
      if (created != null && context.mounted) {
        final navigator = Navigator.of(context);
        await _markPulled(context, entry, created.noProduksi);
        await navigator.push(
          MaterialPageRoute(
            builder: (_) =>
                InjectProductionInputScreen(noProduksi: created.noProduksi),
          ),
        );
      }
  }
}
