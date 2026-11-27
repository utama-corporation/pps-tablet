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

  test('label is split into complete raster bands', () {
    final bands = BtPrintService.rasterBands(250, bandHeight: 96);
    expect(bands.map((b) => b.start), [0, 96, 192]);
    expect(bands.map((b) => b.height), [96, 96, 58]);
    expect(BtPrintService.rasterBands(0), isEmpty);
  });

  test('bands stay at most the lead ahead of the print position', () {
    // reset, 4 pita × 96 baris, feed+cut.
    final offsets = BtPrintService.sendOffsets(
      [0, 96, 96, 96, 96, 0],
      linesPerSecond: 360,
      leadLines: 192,
    );
    expect(offsets.map((d) => d.inMilliseconds), [0, 0, 0, 0, 267, 533]);
    // Tidak pernah mundur.
    for (var i = 1; i < offsets.length; i++) {
      expect(offsets[i] >= offsets[i - 1], isTrue);
    }
  });
}
