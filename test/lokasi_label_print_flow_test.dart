import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/printing/printer_target.dart';
import 'package:pps_tablet/features/master_blok_lokasi/lokasi_label_print_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _btA = BtPrinterTarget(mac: 'AA:BB:CC:DD:EE:01', name: 'Printer A');
const _btB = BtPrinterTarget(mac: 'AA:BB:CC:DD:EE:02', name: 'Printer B');
const _net = NetworkPrinterTarget(host: '192.168.11.97', name: 'LAN');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('loadSavedLokasiPrinterTarget', () {
    test('target terakhir (jaringan) diutamakan', () async {
      SharedPreferences.setMockInitialValues({
        'last_printer_target_v1': _net.encode(),
        'device_printer_id': '1',
        'device_printer_mac': 'AA:BB:CC:DD:EE:01',
      });
      final t = await loadSavedLokasiPrinterTarget();
      expect(t, isA<NetworkPrinterTarget>());
      expect(t!.identifier, '192.168.11.97');
    });

    test('fallback ke default MAC lalu MAC lama', () async {
      SharedPreferences.setMockInitialValues({
        'device_printer_id': '1',
        'device_printer_mac': 'AA:BB:CC:DD:EE:01',
        'device_printer_name': 'Printer A',
      });
      expect((await loadSavedLokasiPrinterTarget())!.identifier,
          'AA:BB:CC:DD:EE:01');

      SharedPreferences.setMockInitialValues({
        'bt_printer_mac': 'AA:BB:CC:DD:EE:02',
        'bt_printer_name': 'Printer B',
      });
      final legacy = await loadSavedLokasiPrinterTarget();
      expect(legacy, isA<BtPrinterTarget>());
      expect(legacy!.identifier, 'AA:BB:CC:DD:EE:02');
    });

    test('default berisi IP (bukan MAC) diabaikan', () async {
      SharedPreferences.setMockInitialValues({
        'device_printer_id': '1',
        'device_printer_mac': '192.168.11.97',
      });
      expect(await loadSavedLokasiPrinterTarget(), isNull);
    });
  });

  group('LokasiLabelPrintFlow', () {
    test('berhasil langsung ke printer tersimpan tanpa membuka selector',
        () async {
      var picks = 0;
      final sent = <PrinterTarget>[];
      final r = await LokasiLabelPrintFlow(
        loadSaved: () async => _btA,
        pickPrinter: (_) async {
          picks++;
          return _btB;
        },
        send: (t) async {
          sent.add(t);
          return null;
        },
        offerOtherPrinter: (_, _) async => fail('tidak boleh ditanya'),
      ).run();
      expect(r, isA<LokasiPrintSuccess>());
      expect(sent, [_btA]);
      expect(picks, 0);
    });

    test('gagal terhubung -> pilih printer lain -> dicoba ulang ke printer baru',
        () async {
      PrinterTarget? pickedFrom;
      final sent = <PrinterTarget>[];
      final r = await LokasiLabelPrintFlow(
        loadSaved: () async => _btA,
        pickPrinter: (current) async {
          pickedFrom = current;
          return _btB;
        },
        send: (t) async {
          sent.add(t);
          return identical(t, _btA) ? 'Gagal terhubung ke printer.' : null;
        },
        offerOtherPrinter: (err, failed) async {
          expect(err, contains('Gagal terhubung'));
          expect(failed, same(_btA));
          return true;
        },
      ).run();
      expect(r, isA<LokasiPrintSuccess>());
      expect((r as LokasiPrintSuccess).target, same(_btB));
      expect(sent, [_btA, _btB]);
      expect(pickedFrom, same(_btA));
    });

    test('gagal lalu operator menutup dialog -> Failed dengan pesan error',
        () async {
      final r = await LokasiLabelPrintFlow(
        loadSaved: () async => _btA,
        pickPrinter: (_) async => fail('tidak boleh membuka selector'),
        send: (_) async => 'Gagal terhubung ke printer.',
        offerOtherPrinter: (_, _) async => false,
      ).run();
      expect(r, isA<LokasiPrintFailed>());
      expect((r as LokasiPrintFailed).error, contains('Gagal terhubung'));
    });

    test('gagal lalu selector dibatalkan -> Failed', () async {
      final r = await LokasiLabelPrintFlow(
        loadSaved: () async => _btA,
        pickPrinter: (_) async => null,
        send: (_) async => 'x',
        offerOtherPrinter: (_, _) async => true,
      ).run();
      expect(r, isA<LokasiPrintFailed>());
    });

    test('belum ada printer tersimpan -> selector; batal -> Cancelled',
        () async {
      final r = await LokasiLabelPrintFlow(
        loadSaved: () async => null,
        pickPrinter: (_) async => null,
        send: (_) async => fail('tidak boleh mengirim'),
        offerOtherPrinter: (_, _) async => false,
      ).run();
      expect(r, isA<LokasiPrintCancelled>());
    });
  });
}
