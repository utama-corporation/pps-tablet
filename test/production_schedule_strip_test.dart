import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/production/shared/widgets/production_schedule_strip.dart';

ScheduleEntryInfo _entry({
  required int machineId,
  required String spk,
  required int start,
  bool published = true,
}) {
  return ScheduleEntryInfo(
    id: start,
    area: 'washing',
    machineId: machineId,
    machineName: 'MESIN $machineId',
    spk: spk,
    product: 'Produk $spk',
    target: 1000,
    startMinute: start,
    endMinute: start + 60,
    date: DateTime.now().add(const Duration(days: 1)),
    unit: 'kg',
    published: published,
  );
}

void main() {
  testWidgets('shows only published schedule of the current machine', (
    tester,
  ) async {
    final pulled = <ScheduleEntryInfo>[];
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductionScheduleStrip(
            area: 'washing',
            machineId: 1,
            date: tomorrow,
            accentColor: Colors.blue,
            onPull: pulled.add,
            loader: (area, date) async => [
              _entry(machineId: 1, spk: 'SPK-1', start: 420),
              _entry(machineId: 1, spk: 'SPK-2', start: 540),
              _entry(machineId: 1, spk: 'SPK-D', start: 660, published: false),
              _entry(machineId: 2, spk: 'SPK-X', start: 420),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('SPK-1'), findsOneWidget);
    expect(find.textContaining('+1 lain'), findsOneWidget);
    expect(find.textContaining('SPK-D'), findsNothing);
    expect(find.textContaining('SPK-X'), findsNothing);

    await tester.tap(find.textContaining('SPK-1'));
    await tester.pumpAndSettle();
    expect(find.text('Jadwal hari ini'), findsOneWidget);
    expect(find.textContaining('SPK-2'), findsWidgets);

    final tarikInDialog = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Tarik'),
    );
    expect(tarikInDialog, findsNWidgets(2));
    await tester.tap(tarikInDialog.first);
    await tester.pumpAndSettle();
    expect(pulled.single.spk, 'SPK-1');
  });
}
