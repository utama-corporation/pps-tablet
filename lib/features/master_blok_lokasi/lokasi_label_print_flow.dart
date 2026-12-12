import '../../core/printing/printer_target.dart';
import '../../core/utils/bt_print_service.dart';
import '../../core/utils/device_printer_service.dart';

final _macRe = RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$');

/// Printer default device untuk label lokasi — urutan sama dengan
/// [PdfViewerScreen] / `LabelPrinterTargetMixin` (jalur label barang):
/// target terakhir lengkap (BT/jaringan) -> default tersimpan (MAC) -> MAC
/// lama `BtPrintService`. Null = device belum pernah memilih printer.
Future<PrinterTarget?> loadSavedLokasiPrinterTarget() async {
  final last = await DevicePrinterService.loadLastTarget();
  if (last != null) return last.target;
  final saved = await DevicePrinterService.loadDefaultPrinter();
  if (saved != null && _macRe.hasMatch(saved.mac)) {
    return BtPrinterTarget(mac: saved.mac, name: saved.name);
  }
  final legacy = await BtPrintService.loadSavedPrinter();
  if (legacy != null && _macRe.hasMatch(legacy.mac)) {
    return BtPrinterTarget(mac: legacy.mac, name: legacy.name);
  }
  return null;
}

/// Hasil akhir [LokasiLabelPrintFlow.run].
sealed class LokasiPrintResult {
  const LokasiPrintResult();
}

/// Terkirim ke [target].
class LokasiPrintSuccess extends LokasiPrintResult {
  final PrinterTarget target;
  const LokasiPrintSuccess(this.target);
}

/// Gagal dan operator tidak memilih printer lain. [error] = pesan terakhir.
class LokasiPrintFailed extends LokasiPrintResult {
  final String error;
  const LokasiPrintFailed(this.error);
}

/// Operator belum/tidak memilih printer sama sekali.
class LokasiPrintCancelled extends LokasiPrintResult {
  const LokasiPrintCancelled();
}

/// Alur cetak label lokasi tanpa layar preview.
///
/// Label barang dicetak lewat [PdfViewerScreen] yang menampilkan printer
/// terpilih dan tombol ganti printer. Cetak lokasi langsung mengirim ke
/// printer terakhir device; dulu, kalau printer itu mati / di luar jangkauan
/// / beda stasiun, operator hanya mendapat "Gagal terhubung ke printer" tanpa
/// cara memilih printer lain dari layar ini. Alur ini menawarkan ganti
/// printer setiap kali cetak gagal, lalu mencoba lagi ke printer baru.
class LokasiLabelPrintFlow {
  LokasiLabelPrintFlow({
    required this.loadSaved,
    required this.pickPrinter,
    required this.send,
    required this.offerOtherPrinter,
  });

  /// Printer default device (lihat [loadSavedLokasiPrinterTarget]).
  final Future<PrinterTarget?> Function() loadSaved;

  /// Buka pemilih printer; [current] = printer yang sedang/terakhir dipakai.
  /// Null = operator membatalkan.
  final Future<PrinterTarget?> Function(PrinterTarget? current) pickPrinter;

  /// Kirim ke printer. Return null kalau berhasil, atau pesan error.
  final Future<String?> Function(PrinterTarget target) send;

  /// Tampilkan error dan tanya apakah mau memilih printer lain.
  final Future<bool> Function(String error, PrinterTarget failed)
  offerOtherPrinter;

  Future<LokasiPrintResult> run() async {
    final initial = await loadSaved() ?? await pickPrinter(null);
    if (initial == null) return const LokasiPrintCancelled();
    var target = initial;
    while (true) {
      final error = await send(target);
      if (error == null) return LokasiPrintSuccess(target);
      if (!await offerOtherPrinter(error, target)) {
        return LokasiPrintFailed(error);
      }
      final next = await pickPrinter(target);
      if (next == null) return LokasiPrintFailed(error);
      target = next;
    }
  }
}
