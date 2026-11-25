import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/utils/bt_print_service.dart';

void main() {
  test('raster bands cover the whole image without overlap', () {
    final bands = BtPrintService.rasterBands(300, bandHeight: 128);
    expect(bands.map((b) => [b.start, b.height]).toList(), [
      [0, 128],
      [128, 128],
      [256, 44],
    ]);
    expect(bands.fold<int>(0, (s, b) => s + b.height), 300);
    expect(BtPrintService.rasterBands(128, bandHeight: 128).length, 1);
    expect(BtPrintService.rasterBands(0), isEmpty);
  });

  test('a typical label is split into many small GS v 0 bands', () {
    // Label ±1000 dot tinggi -> 8 pita, bukan satu perintah raksasa.
    expect(BtPrintService.rasterBands(1000).length, 8);
    expect(
      BtPrintService.rasterBands(1000).every(
        (b) => b.height <= BtPrintService.rasterBandHeight,
      ),
      isTrue,
    );
  });

  test('chunks keep byte order and respect the size limit', () {
    final bytes = List<int>.generate(2500, (i) => i % 256);
    final parts = BtPrintService.chunks(bytes, size: 1024);
    expect(parts.map((p) => p.length).toList(), [1024, 1024, 452]);
    expect(parts.expand((p) => p).toList(), bytes);
    expect(BtPrintService.chunks(const []), isEmpty);
  });
}
