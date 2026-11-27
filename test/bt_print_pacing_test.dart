import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/utils/bt_print_service.dart';

void main() {
  test('print wait scales with label height at a conservative speed', () {
    // 280 baris/detik (35 mm/s @ 8 dot/mm) + margin 700 ms.
    expect(BtPrintService.estimatedPrintTime(0).inMilliseconds, 700);
    expect(BtPrintService.estimatedPrintTime(280).inMilliseconds, 1700);
    // Label ±1000 baris (125 mm): ±3,6 s + margin.
    expect(BtPrintService.estimatedPrintTime(1000).inMilliseconds, 4271);
  });

  test('a taller label waits longer before the next copy', () {
    expect(
      BtPrintService.estimatedPrintTime(1400) >
          BtPrintService.estimatedPrintTime(1000),
      isTrue,
    );
  });
}
