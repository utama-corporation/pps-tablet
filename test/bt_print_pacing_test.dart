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

  List<bool> rows(int h, {Set<int> blank = const {}}) =>
      [for (var y = 0; y < h; y++) blank.contains(y)];

  test('without blank rows bands fall back to the target height', () {
    final bands = BtPrintService.rasterBands(rows(250), target: 96);
    expect(bands.map((b) => b.start), [0, 96, 192]);
    expect(bands.map((b) => b.height), [96, 96, 58]);
    expect(BtPrintService.rasterBands(const []), isEmpty);
  });

  test('bands are cut between blank rows, nearest below the target', () {
    // Baris kosong 70–75 dan 150–151: potong di 75 (bukan 96).
    final blank = {for (var y = 70; y <= 75; y++) y, 150, 151};
    final bands = BtPrintService.rasterBands(
      rows(260, blank: blank),
      target: 96,
    );
    expect(bands.first, (start: 0, height: 75));
    // Dari 75: sasaran 171, kosong terdekat di bawahnya 151.
    expect(bands[1], (start: 75, height: 76));
    expect(bands.fold<int>(0, (s, b) => s + b.height), 260);
  });

  test('a tall printed block (QR) is kept whole up to the max height', () {
    // Tidak ada baris kosong 0–199, lalu kosong di 200–201.
    final bands = BtPrintService.rasterBands(
      rows(300, blank: {200, 201}),
      target: 96,
      max: 256,
    );
    expect(bands.first, (start: 0, height: 201));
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
