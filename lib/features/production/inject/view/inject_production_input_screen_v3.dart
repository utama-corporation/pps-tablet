import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';

import 'package:pps_tablet/core/view/app_shell.dart';
import 'package:pps_tablet/features/production/shared/shared.dart';
import '../../shared/widgets/schedule_pull.dart';

import '../../../../common/widgets/confirm_dialog.dart';
import '../../../../common/widgets/error_status_dialog.dart';
import '../../../../core/view_model/permission_view_model.dart';
import '../../shared/models/production_label_lookup_result.dart';
import '../../shared/models/bahan_pendukung_item.dart';
import '../../shared/widgets/confirm_save_temp_dialog.dart';
import '../../shared/widgets/partial_mode_not_supported_dialog.dart';
import '../../shared/widgets/save_button_with_badge.dart';
import '../../shared/widgets/unsaved_temp_warning_dialog.dart';
import '../model/inject_batch_model.dart';
import '../model/inject_production_inputs_model.dart';
import '../model/inject_production_model.dart'
    show InjectOutputJenis, InjectProduction;
import '../repository/inject_production_repository.dart';
import '../view_model/inject_production_input_view_model.dart';

import '../model/inject_formula_model.dart';
import '../model/inject_output_model.dart';
import '../widgets/sisa_label_editable_section.dart';
import '../../shared/widgets/production_output_detail_dialog.dart';
import '../view_model/inject_formula_view_model.dart';
import '../widgets/inject_shift_timeline_dialog.dart';
import '../widgets/counter_picker_dialog.dart';
import '../widgets/inject_sak_picker_dialog.dart';
import '../../shared/widgets/bahan_pendukung_qty_dialog.dart';
import '../widgets/inject_split_time_dialog_v3.dart';
import '../widgets/inject_terminate_dialog.dart';
import '../widgets/sisa_jenis_editor.dart';
import '../../../label/bonggolan/repository/bonggolan_repository.dart';
import '../../../label/furniture_wip/repository/furniture_wip_repository.dart';
import '../../../label/reject/repository/reject_repository.dart';
import '../../../label/packing/repository/packing_repository.dart';
import '../../../../core/network/endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/label_print_lock_api.dart';
import '../../../../core/services/label_print_sync_queue.dart';
import '../../../../core/utils/pdf_print_service.dart';
import '../../../../core/view_model/label_print_lock_socket_manager.dart';
import '../../shared/utils/production_report_helper.dart';

// Jeda setelah jam akhir bucket sebelum input-nya terbuka (mis. range
// 07:00-08:00 langsung bisa diinput mulai jam 08:00, begitu jamnya
// berakhir), dan lama window input itu terbuka sebelum tertutup lagi.
// Window bucket berikutnya selalu dimulai tepat saat window bucket ini
// tertutup, jadi tidak pernah ada 2 hour range yang available bersamaan.
const _kInputOpenDelay = Duration.zero;
const _kInputWindowDuration = Duration(hours: 1);

// Blok input bonggolan/reject di panel Output dibuka 2 jam sebelum window
// bucket terakhir dibuka, supaya operator bisa menyiapkan label sisa tanpa
// menunggu jam terakhir. Labelnya sendiri disimpan ke endpoint output (bukan
// ikut payload batch), jadi bebas diisi kapan saja selama rentang ini.
const _kSisaPanelLeadTime = Duration(hours: 2);

// ── Colour palette ─────────────────────────────────────────────────────────────
const _kInjectPrimary = Color(0xFF1E6FD9); // biru — input section (seragam)
const _kInjectOutput = Color(0xFF00695C); // darker teal — output
const _kInjectSurface = Color(0xFFF8F9FB);
const _kInjectBorder = Color(0xFFE2E6EA);

class InjectProductionInputScreen extends StatefulWidget {
  final String noProduksi;

  const InjectProductionInputScreen({super.key, required this.noProduksi});

  @override
  State<InjectProductionInputScreen> createState() =>
      _InjectProductionInputScreenState();
}

class _InjectProductionInputScreenState
    extends State<InjectProductionInputScreen> {
  String _selectedInputTab = 'fwip';

  // ── Scan mode (full = semua item sekuens dari label, partial = pilih sak) ──
  /// Dipilih dari tombol FULL / PARTIAL di header dialog scan, lalu diteruskan
  /// ke `InjectSakPickerDialog` untuk kategori ber-sak (Mixer, Broker, Gilingan).
  ///
  /// Pakai [ValueNotifier] — bukan `setState` — karena tombolnya berada di
  /// dalam dialog scan yang dipush sebagai route terpisah. `setState` di state
  /// layar ini hanya me-rebuild pohon di bawahnya, sedangkan dialog sudah punya
  /// pohonnya sendiri, jadi widget tombolnya tidak pernah dibangun ulang dan
  /// tampilannya tetap sama. Notifier inilah yang membuat bagian dalam dialog
  /// ikut rebuild begitu nilainya berubah.
  final ValueNotifier<bool> _scanPartialMode = ValueNotifier<bool>(false);

  bool get _isPartialMode => _scanPartialMode.value;

  /// Tombol FULL / PARTIAL di header dialog scan.
  ///
  /// Dibungkus [ValueListenableBuilder] supaya tetap rebuild walau ada di dalam
  /// dialog — yang rebuild bukan state layar, tapi notifier-nya. Subtitle ikut
  /// diletakkan di sini (bukan lewat `headerSubtitle`) supaya deskripsinya
  /// juga berubah bersamaan dengan pilihan, tidak jadi teks basi.
  Widget _buildScanModeToggle() {
    return ValueListenableBuilder<bool>(
      valueListenable: _scanPartialMode,
      builder: (context, isPartial, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isPartial
                  ? 'Pilih sak (1 label = 1 sak)'
                  : 'Semua sak dari label',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
            const SizedBox(width: 10),
            _modeChip('FULL', active: !isPartial, partial: false),
            const SizedBox(width: 4),
            _modeChip('PARTIAL', active: isPartial, partial: true),
          ],
        );
      },
    );
  }

  Widget _modeChip(
    String label, {
    required bool active,
    required bool partial,
  }) {
    const base = _kInjectPrimary;
    return GestureDetector(
      onTap: () {
        if (active) return;
        _scanPartialMode.value = partial;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withValues(alpha: active ? 0.0 : 0.35),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: active ? base : Colors.white.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }

  // ── Multi-select state (input) ────────────────────────────────────────────
  bool _isSelecting = false;
  final Map<String, List<dynamic>> _selectedGroups = {};

  // ── Header (fetched from API) ─────────────────────────────────────────────
  final _prodRepo = InjectProductionRepository();
  InjectProduction? _header;

  /// Produksi sudah selesai / terkunci → tidak boleh diubah maupun dicetak.
  bool get _isLockedOrComplete =>
      _header?.isLocked == true || _header?.isComplete == true;
  // Cache label so dispose() can read it after _header may be gone
  late String _cachedBreadcrumbLabel;

  List<BreadcrumbSegment> _prevBreadcrumb = [];

  // ── Hourly bucket states ───────────────────────────────────────────────────
  final Map<String, _HourlyBucketData> _bucketStates = {};
  List<String> _bucketLabelOrder = [];
  final Map<String, DateTime> _bucketStartTimes = {};
  final Map<String, DateTime> _bucketEndTimes = {};
  Timer? _statusTimer;

  /// Dialog cetak label bucket sedang terbuka — dipakai supaya dobel-tap tombol
  /// "Cetak Label" tidak menumpuk dua dialog yang masing-masing mencetak seluruh
  /// labelnya (hasilnya label tercetak dua kali).
  bool _printDialogOpen = false;

  // ── Batch / pcs-per-label ─────────────────────────────────────────────────
  InjectPcsPerLabelResult? _pcsPerLabelData;

  /// idJenis yang target pcs-per-label AWAL-nya (defisit dari noProduksi
  /// sebelumnya) sudah terpakai (label pertama sesi ini sudah tercipta) —
  /// bucket selanjutnya untuk idJenis itu pakai pcsPerLabel standar.
  final Set<int> _initialTargetConsumedJenis = {};

  /// idJenis yang target awalnya (defisit sesi lalu) di-reset/discard oleh
  /// operator lewat dialog konfirmasi awal — perlakukan seperti tidak ada
  /// defisit sama sekali (langsung pakai pcsPerLabel standar).
  final Set<int> _discardedInitialJenis = {};

  /// [_pcsPerLabelData.initialPplByJenis], dikurangi jenis yang sudah
  /// di-discard operator.
  Map<int, int> get _effectiveInitialPplByJenis {
    final map = Map<int, int>.from(_pcsPerLabelData?.initialPplByJenis ?? {});
    for (final id in _discardedInitialJenis) {
      map.remove(id);
    }
    return map;
  }

  String get _breadcrumbLabel {
    final mesin = (_header?.namaMesin ?? '').trim();
    if (mesin.isNotEmpty) return '$mesin (${widget.noProduksi})';
    return widget.noProduksi;
  }

  // Terminate/Ganti hanya boleh selama bucket jam sekarang (terakhir) belum
  // disubmit — tidak terikat pada window input (yang baru terbuka 1 jam
  // setelah jam itu berakhir), supaya operator tetap bisa ganti cetakan
  // atau terminate produksi di tengah jam berjalan.
  bool get _canTerminate {
    if (_bucketLabelOrder.isEmpty) return false;
    final lastStatus = _bucketStates[_bucketLabelOrder.last]?.status;
    return lastStatus != _HourlyBucketStatus.submitted;
  }

  // ── Window split (ganti produksi) ──────────────────────────────────────────
  //
  // API split-time hanya menerima jam (HH:mm:ss) tanpa tanggal, jadi tanggal
  // split diturunkan backend dari tglProduksi + window shift. Agar operator
  // tidak salah baca di shift yang melewati tengah malam (mis. shift 3
  // 23:00-07:00 → jam 00:30 jatuh di tanggal esok), semua batas di sini
  // memakai DateTime absolut hasil bucket, bukan jam device.

  DateTime? get _shiftStartAt => _bucketLabelOrder.isEmpty
      ? null
      : _bucketStartTimes[_bucketLabelOrder.first];

  DateTime? get _shiftEndAt => _bucketLabelOrder.isEmpty
      ? null
      : _bucketEndTimes[_bucketLabelOrder.last];

  /// Awal bucket pertama yang belum ditutup (belum submitted & belum
  /// expired). Split tidak boleh lebih awal dari sini karena bucket-bucket
  /// sebelumnya sudah final. Bucket yang masih terkunci di masa depan juga
  /// dihitung, jadi yang dipakai adalah bucket PERTAMA yang belum final —
  /// bukan bucket terakhir.
  DateTime? get _splitAnchorBucketStart {
    for (final label in _bucketLabelOrder) {
      final status = _bucketStates[label]?.status;
      if (status == _HourlyBucketStatus.submitted ||
          status == _HourlyBucketStatus.expired) {
        continue;
      }
      return _bucketStartTimes[label];
    }
    return null;
  }

  /// Batas shift dalam DateTime absolut, sudah menangani shift yang melewati
  /// tengah malam. Semua validasi gunakan nilai ini — bukan
  /// `_shiftStartAt`/`_shiftEndAt` mentah, karena bucket selalu di-anchor ke
  /// tanggal produksi sehingga shift 23:00-07:00 punya `shiftEnd` di tanggal
  /// yang sama dan terlihat "sudah lewat" sepanjang paruh kedua shift.
  ({DateTime min, DateTime max})? get _absoluteShiftWindow {
    final shiftStart = _shiftStartAt;
    final shiftEnd = _shiftEndAt;
    if (shiftStart == null || shiftEnd == null) return null;
    var end = shiftEnd;
    if (!end.isAfter(shiftStart)) {
      end = end.add(const Duration(days: 1));
    }
    return (min: shiftStart, max: end);
  }

  /// Batas valid split: di dalam window shift, dan tidak sebelum bucket
  /// terakhir yang sedang berjalan. Kalau bucket anchor belum ada (semua
  /// bucket sudah submitted), split hanya boleh tepat di akhir shift.
  ({DateTime min, DateTime max})? get _splitWindow {
    final window = _absoluteShiftWindow;
    if (window == null) return null;
    final shiftStart = window.min;
    final anchor = _splitAnchorBucketStart;
    final base = (anchor != null && anchor.isAfter(shiftStart))
        ? anchor
        : shiftStart;
    // Backend menolak hourStart yang <= HourStart produksi asal
    // ("Jam Mulai harus lebih besar dari ..."), jadi batas bawah window harus
    // eksklusif — kalau min == HourStart, dialog akan mengirim nilai yang pasti
    // ditolak.
    final min = base.add(const Duration(minutes: 1));
    return (min: min, max: window.max);
  }

  /// Alasan Ganti dinonaktifkan karena di luar window shift — mis. operator
  /// membuka layar produksi sudah lewat beberapa jam setelah shift berakhir.
  String? get _splitWindowBlockedReason {
    if (_bucketLabelOrder.isEmpty) return null;
    final window = _splitWindow;
    if (window == null) {
      return 'Tidak dapat ganti produksi: window shift tidak valid.';
    }
    final now = DateTime.now();
    if (now.isAfter(window.max)) {
      return 'Tidak dapat ganti produksi: sudah lewat akhir shift '
          '(${_formatHourMinute(window.max)}).';
    }
    if (now.isBefore(window.min)) {
      return 'Tidak dapat ganti produksi: belum masuk window shift '
          '(${_formatHourMinute(window.min)}).';
    }
    return null;
  }

  bool get _canSplit => _canTerminate && _splitWindowBlockedReason == null;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _cachedBreadcrumbLabel = widget.noProduksi;
    _loadHeader();
    // Tick tiap detik supaya hitung mundur toleransi (mm:ss) di bucket
    // available responsif — bukan cuma update tiap menit.
    _statusTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(_recomputeBucketStatuses);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Capture prev here (not in initState) so any pending dispose callbacks
      // from the previous screen have already fired and reset the breadcrumb.
      _prevBreadcrumb = List<BreadcrumbSegment>.from(AppShell.breadcrumb.value);
      _updateBreadcrumb();

      final vm = context.read<InjectProductionInputViewModel>();
      if (vm.inputsOf(widget.noProduksi) == null &&
          !vm.isInputsLoading(widget.noProduksi)) {
        vm.loadInputs(widget.noProduksi);
      }
      vm.loadBonggolanOutputs(widget.noProduksi);
      vm.loadRejectOutputs(widget.noProduksi);

      context.read<InjectFormulaViewModel>().load(widget.noProduksi);
    });
  }

  Future<void> _loadHeader() async {
    try {
      final results = await Future.wait([
        _prodRepo.fetchOne(widget.noProduksi),
        _prodRepo.fetchPcsPerLabel(widget.noProduksi),
        _prodRepo.fetchBatch(widget.noProduksi),
      ]);
      if (!mounted) return;

      final header = results[0] as InjectProduction;
      final pcsPerLabel = results[1] as InjectPcsPerLabelResult;
      final batches = results[2] as List<InjectBatchItem>;

      setState(() {
        _header = header;
        _pcsPerLabelData = pcsPerLabel;
        _cachedBreadcrumbLabel = _breadcrumbLabel;
        _initBucketStatesFromHeader(header);
        _restoreBucketStatesFromBatches(batches, pcsPerLabel);
        _recomputeBucketStatuses();
      });
      _updateBreadcrumb();
      await _promptPendingInitialTargets(batches, pcsPerLabel);
    } catch (_) {}
  }

  /// Untuk tiap idJenis yang punya target awal (defisit sesi lalu) dan
  /// belum pernah disentuh sama sekali di sesi ini, tanya operator dulu:
  /// lanjutkan sisa label sesi lalu, atau reset & langsung pakai standar.
  Future<void> _promptPendingInitialTargets(
    List<InjectBatchItem> batches,
    InjectPcsPerLabelResult pcsPerLabelData,
  ) async {
    final touchedJenis = <int>{};
    for (final b in batches) {
      for (final ji in b.jenisItems) {
        touchedJenis.add(ji.idJenis);
      }
    }
    for (final item in pcsPerLabelData.items) {
      final awal = item.pcsPerLabelAwal;
      if (awal == null || awal <= 0) continue;
      if (touchedJenis.contains(item.idJenis)) continue;
      if (!mounted) return;
      final continuePending = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingPcsTargetDialog(
          namaBarang: item.namaBarang,
          pcsPerLabelAwal: awal,
          pcsPerLabelStandar: item.pcsPerLabel,
        ),
      );
      if (!mounted) return;
      if (continuePending == false) {
        try {
          await _prodRepo.discardPcsPerLabelPending(
            noProduksi: widget.noProduksi,
            idJenis: item.idJenis,
          );
          if (!mounted) return;
          setState(() => _discardedInitialJenis.add(item.idJenis));
        } catch (e) {
          if (!mounted) return;
          _showSnack(
            'Gagal reset target awal: $e',
            backgroundColor: Colors.red,
          );
        }
      }
    }
  }

  void _restoreBucketStatesFromBatches(
    List<InjectBatchItem> batches,
    InjectPcsPerLabelResult pcsPerLabelData,
  ) {
    final consumedJenis = <int>{};
    for (final batch in batches) {
      // Bandingkan jam dalam bentuk menit, bukan string mentah: server bisa
      // menyimpan "HH:mm" maupun "HH:mm:ss" (terminate/split-time), dan label
      // bucket selalu "HH:mm". Cocokkan string mentah membuat batch dengan
      // detik (atau satu digit) tidak match sehingga carryOverOut-nya hilang
      // dan rantai carry-over ke bucket berikutnya terputus.
      final batchMinutes = _hourToMinutes(batch.hourStart);
      final bucketLabel = batchMinutes == null
          ? ''
          : _bucketLabelOrder.firstWhere(
              (l) => _hourToMinutes(l.split(' - ').first) == batchMinutes,
              orElse: () => '',
            );
      if (bucketLabel.isEmpty) {
        debugPrint(
          '[inject] batch hourStart="${batch.hourStart}" tidak cocok dengan '
          'bucket mana pun (${_bucketLabelOrder.join(' | ')}) — carry-over '
          'batch ini tidak akan diteruskan.',
        );
        continue;
      }

      final isLast = _bucketLabelOrder.last == bucketLabel;
      final carryInByJenis = <int, int>{};
      final pcsInByJenis = <int, int>{};
      final carryOutByJenis = <int, int>{};
      int labelsCreated = 0;

      if (batch.isDowntime) {
        // Batch downtime tidak pernah membuat label — abaikan perhitungan
        // label dari sisa carry-over supaya tidak muncul angka label palsu.
        labelsCreated = 0;
      } else if (batch.jenisItems.isNotEmpty) {
        for (final ji in batch.jenisItems) {
          carryInByJenis[ji.idJenis] = ji.carryOverIn;
          pcsInByJenis[ji.idJenis] = ji.pcsInput;
          carryOutByJenis[ji.idJenis] = ji.carryOverOut;
          final ppl = pcsPerLabelData.pplForJenis(ji.idJenis);
          final totalPcs = ji.carryOverIn + ji.pcsInput;
          if (isLast) {
            labelsCreated += (totalPcs ~/ ppl) + (totalPcs % ppl > 0 ? 1 : 0);
          } else {
            final split = _splitIntoLabels(
              totalPcs: totalPcs,
              standardPpl: ppl,
              initialPpl: pcsPerLabelData.initialPplForJenis(ji.idJenis),
              alreadyConsumedInitial: consumedJenis.contains(ji.idJenis),
            );
            labelsCreated += split.labelsCreated;
            if (split.labelsCreated > 0) consumedJenis.add(ji.idJenis);
          }
        }
      } else {
        // Legacy fallback — server tidak mengirim array `items`, hanya total
        // flat. Map per-jenis tetap harus diisi supaya bucket berikutnya punya
        // carry-in yang benar; kalau dibiarkan kosong, `_carryInForJenis`
        // akan mengembalikan 0 pada produksi multi-jenis dan carry-over
        // terputus.
        final outputJenisIds = <int>[
          for (final o in _header?.outputs ?? const <InjectOutputJenis>[])
            if (o.idJenis > 0) o.idJenis,
        ];
        if (outputJenisIds.length == 1) {
          final id = outputJenisIds.first;
          carryInByJenis[id] = batch.carryOverIn;
          pcsInByJenis[id] = batch.pcsInput;
          carryOutByJenis[id] = batch.carryOverOut;
        } else if (outputJenisIds.length > 1) {
          carryInByJenis.addAll(
            _distributeByPpl(
              batch.carryOverIn,
              outputJenisIds,
              pcsPerLabelData,
            ),
          );
          pcsInByJenis.addAll(
            _distributeByPpl(batch.pcsInput, outputJenisIds, pcsPerLabelData),
          );
          carryOutByJenis.addAll(
            _distributeByPpl(
              batch.carryOverOut,
              outputJenisIds,
              pcsPerLabelData,
            ),
          );
        }

        final ppl = pcsPerLabelData.items.isNotEmpty
            ? pcsPerLabelData.items.first.pcsPerLabel.clamp(1, 999999)
            : 100;
        final totalPcs = batch.carryOverIn + batch.pcsInput;
        if (isLast) {
          labelsCreated = (totalPcs ~/ ppl) + (totalPcs % ppl > 0 ? 1 : 0);
        } else {
          labelsCreated = totalPcs ~/ ppl;
        }
      }

      final existing = _bucketStates[bucketLabel];
      if (existing?.status == _HourlyBucketStatus.submitted) {
        // Dua batch jatuh ke bucket yang sama (mis. submit normal + terminate
        // pada jam yang sama). Menimpa yang lama membuat carry-over salah satu
        // batch hilang, jadi gabungkan: carry-in diambil dari batch pertama,
        // pcs input dijumlahkan, dan carry-out dihitung ulang dari total.
        final mergedCarryIn = existing!.carryOverIn;
        final mergedPcsInput = existing.pcsInput + batch.pcsInput;
        final mergedLabels = existing.labelsCreated + labelsCreated;
        final merged = _mergeByJenis(
          existing.carryOverInByJenis,
          carryInByJenis,
        );
        final mergedPcs = _mergeByJenis(existing.pcsInputByJenis, pcsInByJenis);
        final totalPcs = mergedCarryIn + mergedPcsInput;
        final carryOut = isLast
            ? 0
            : _splitIntoLabels(
                totalPcs: totalPcs,
                standardPpl: pcsPerLabelData.items.isNotEmpty
                    ? pcsPerLabelData.items.first.pcsPerLabel.clamp(1, 999999)
                    : 100,
                initialPpl: null,
                alreadyConsumedInitial: true,
              ).carryOverOut;
        debugPrint(
          '[inject] lebih dari satu batch untuk bucket "$bucketLabel" — '
          'carry-over digabung (carryIn=$mergedCarryIn, pcs=$mergedPcsInput, '
          'carryOut=$carryOut).',
        );
        _bucketStates[bucketLabel] = _HourlyBucketData(
          status: _HourlyBucketStatus.submitted,
          carryOverIn: mergedCarryIn,
          carryOverInByJenis: merged.isNotEmpty ? merged : carryInByJenis,
          pcsInput: mergedPcsInput,
          pcsInputByJenis: mergedPcs.isNotEmpty ? mergedPcs : pcsInByJenis,
          labelsCreated: mergedLabels,
          carryOverOut: carryOut,
          carryOverOutByJenis: carryOutByJenis.isNotEmpty
              ? carryOutByJenis
              : (existing.carryOverOutByJenis.isNotEmpty
                    ? existing.carryOverOutByJenis
                    : {}),
          berat: batch.berat ?? existing.berat,
          cycleTime: batch.cycleTime ?? existing.cycleTime,
          counter: batch.counter ?? existing.counter,
          keterangan: batch.keterangan ?? existing.keterangan,
          isDowntime: batch.isDowntime || existing.isDowntime,
          labelsFwip: _dedupeLabelItems([
            ...existing.labelsFwip,
            ...batch.labels.furnitureWip,
          ]),
          labelsBarangJadi: _dedupeLabelItems([
            ...existing.labelsBarangJadi,
            ...batch.labels.barangJadi,
          ]),
          labelsBonggolan: _dedupeLabelItems([
            ...existing.labelsBonggolan,
            ...batch.labels.bonggolan,
          ]),
          labelsReject: _dedupeLabelItems([
            ...existing.labelsReject,
            ...batch.labels.reject,
          ]),
        );
        continue;
      }

      _bucketStates[bucketLabel] = _HourlyBucketData(
        status: _HourlyBucketStatus.submitted,
        carryOverIn: batch.carryOverIn,
        carryOverInByJenis: carryInByJenis,
        pcsInput: batch.pcsInput,
        pcsInputByJenis: pcsInByJenis,
        labelsCreated: labelsCreated,
        carryOverOut: batch.carryOverOut,
        carryOverOutByJenis: carryOutByJenis,
        berat: batch.berat,
        cycleTime: batch.cycleTime,
        counter: batch.counter,
        keterangan: batch.keterangan,
        isDowntime: batch.isDowntime,
        labelsFwip: batch.labels.furnitureWip,
        labelsBarangJadi: batch.labels.barangJadi,
        labelsBonggolan: batch.labels.bonggolan,
        labelsReject: batch.labels.reject,
      );
    }
    _initialTargetConsumedJenis
      ..clear()
      ..addAll(consumedJenis);
    _dumpBucketChain(batches);
  }

  /// Diagnostic: print rekonstruksi rantai carry-over di mode debug supaya
  /// mudah dicek saat carry-over terasa putus (lihat `_recomputeBucketStatuses`
  /// yang hanya meneruskan carry-out dari bucket `submitted`).
  void _dumpBucketChain(List<InjectBatchItem> batches) {
    if (!kDebugMode) return;
    final buf = StringBuffer(
      '[inject-chain] $batches.length batch dari server\n',
    );
    for (final b in batches) {
      buf.writeln(
        '  batch hourStart="${b.hourStart}" -> ${_hourToMinutes(b.hourStart)}'
        ' | in=${b.carryOverIn} pcs=${b.pcsInput} out=${b.carryOverOut}'
        ' | jenis=${b.jenisItems.map((e) => '${e.idJenis}:${e.carryOverIn}/${e.pcsInput}/${e.carryOverOut}').join(",")}'
        ' | downtime=${b.isDowntime}',
      );
    }
    var running = 0;
    for (final label in _bucketLabelOrder) {
      final d = _bucketStates[label];
      if (d?.status == _HourlyBucketStatus.submitted) {
        running = _carryForwardOf(d!);
      }
      buf.writeln(
        '  bucket "$label" status=${d?.status} carryIn=${d?.carryOverIn} '
        'pcs=${d?.pcsInput} carryOut=${d?.carryOverOut} '
        'carryForward=$running',
      );
    }
    debugPrint(buf.toString());
  }

  /// Nilai carry-over yang diteruskan bucket ini ke bucket berikutnya.
  /// Bucket yang tidak mengonsumsi pcs (downtime / tanpa input & tanpa label)
  /// meneruskan carry-in apa adanya.
  static int _carryForwardOf(_HourlyBucketData d) {
    final passesThrough = d.carryOverIn > 0 && d.pcsInput == 0 && !d.isDowntime
        ? d.labelsCreated == 0
        : d.isDowntime;
    return passesThrough ? d.carryOverIn : d.carryOverOut;
  }

  List<String> _computeHourBucketLabels(InjectProduction header) {
    final startMinutes = _parseMinutes(header.hourStart);
    final endMinutes = _parseMinutes(header.hourEnd);
    if (startMinutes == null || endMinutes == null) return [];

    var durationMinutes = endMinutes - startMinutes;
    if (durationMinutes <= 0) durationMinutes += 24 * 60;
    if (durationMinutes <= 0) return [];

    final tgl = header.tglProduksi;
    var anchorDate = tgl != null
        ? DateTime(tgl.year, tgl.month, tgl.day)
        : DateTime.now();

    // Shift yang melewati tengah malam: TglProduksi adalah tanggal AWAL shift.
    // Kalau jam mulai jatuh di rentang pagi (00:00-06:00), jam itu sebenarnya
    // milik hari BERIKUTNYA — produksi dengan tglProduksi 7 Okt dan hourStart
    // 01:41 berjalan mulai 8 Okt 01:41, bukan 7 Okt.
    //
    // Aturan ini harus sama dengan backend `buildQcBuckets`
    // (inject-production-service.js) — kalau berbeda, bucket yang dihitung
    // frontend jatuh satu hari dan tombol Ganti/Terminate ikut hilang karena
    // jam perangkat dianggap sudah lewat akhir shift.
    final shift = header.shift;
    final startsInMorningWindow = startMinutes >= 0 && startMinutes <= 360;
    if (shift == 3 && startsInMorningWindow) {
      anchorDate = anchorDate.add(const Duration(days: 1));
    }

    final startDateTime = anchorDate.add(Duration(minutes: startMinutes));

    final labels = <String>[];
    final startRemainder = startMinutes % 60;
    final firstBucketDuration = startRemainder == 0
        ? 60
        : (60 - startRemainder);
    var offset = 0;
    while (offset < durationMinutes) {
      final step = (offset == 0 && startRemainder != 0)
          ? firstBucketDuration
          : 60;
      final nextOffset = (offset + step) > durationMinutes
          ? durationMinutes
          : offset + step;
      final bucketStart = startDateTime.add(Duration(minutes: offset));
      final bucketEnd = startDateTime.add(Duration(minutes: nextOffset));
      final label =
          '${_formatHourMinute(bucketStart)} - ${_formatHourMinute(bucketEnd)}';
      labels.add(label);
      _bucketStartTimes[label] = bucketStart;
      _bucketEndTimes[label] = bucketEnd;
      offset = nextOffset;
    }
    return labels;
  }

  void _initBucketStatesFromHeader(InjectProduction header) {
    final labels = _computeHourBucketLabels(header);
    if (labels.isEmpty) return;
    _bucketLabelOrder = labels;
    // Initialize all as locked; _recomputeBucketStatuses will set correct status
    for (final label in labels) {
      if (!_bucketStates.containsKey(label)) {
        _bucketStates[label] = const _HourlyBucketData(
          status: _HourlyBucketStatus.locked,
          carryOverIn: 0,
          pcsInput: 0,
          labelsCreated: 0,
          carryOverOut: 0,
        );
      }
    }
  }

  // Recompute non-submitted bucket statuses based on current time.
  // Must be called inside setState or within a setState callback.
  void _recomputeBucketStatuses() {
    final now = DateTime.now();
    final isComplete = _header?.isComplete ?? false;
    final lastLabel = _bucketLabelOrder.isNotEmpty
        ? _bucketLabelOrder.last
        : null;
    int lastSubmittedCarryOut = 0;
    var lastCarryOutByJenis = <int, int>{};

    // Waktu bukanya window input tiap bucket: [_kInputOpenDelay] setelah
    // jam bucket itu berakhir. Window bucket ke-i tertutup persis saat
    // window bucket ke-(i+1) terbuka, sehingga hanya 1 hour range yang
    // bisa available di waktu bersamaan.
    final opensAtByIndex = List<DateTime?>.generate(
      _bucketLabelOrder.length,
      (i) => _bucketEndTimes[_bucketLabelOrder[i]]?.add(_kInputOpenDelay),
    );

    for (var i = 0; i < _bucketLabelOrder.length; i++) {
      final label = _bucketLabelOrder[i];
      final startDt = _bucketStartTimes[label];
      final endDt = _bucketEndTimes[label];
      final opensAt = opensAtByIndex[i];
      if (startDt == null || endDt == null || opensAt == null) continue;

      final current = _bucketStates[label];
      if (current?.status == _HourlyBucketStatus.submitted) {
        final c = current!;
        // Bucket yang tidak mengonsumsi pcs meneruskan carry-over apa adanya.
        // Backend menyimpan carryOverIn/Out = 0 untuk batch downtime (payload-nya
        // tidak punya `items`), sehingga kalau nilai 0 itu dipakai apa adanya,
        // rantai carry-over terputus dan sisa pcs dari bucket sebelumnya hilang.
        if (c.isDowntime) {
          // Data server tidak berguna di sini — teruskan nilai yang sedang
          // berjalan supaya carry-over tidak hilang.
        } else if (_carryForwardOf(c) == c.carryOverIn &&
            c.pcsInput == 0 &&
            c.carryOverIn > 0) {
          // Tidak ada pcs baru dan tidak ada label tercipta → sisa tetap sama
          // dengan carry-in. Pakai carry-in bucket ini karena itu otoritatif.
          lastSubmittedCarryOut = c.carryOverIn;
          if (c.carryOverInByJenis.isNotEmpty) {
            lastCarryOutByJenis = Map.from(c.carryOverInByJenis);
          }
        } else {
          lastSubmittedCarryOut = c.carryOverOut;
          lastCarryOutByJenis = Map.from(c.carryOverOutByJenis);
        }
        continue;
      }

      // Bucket terakhir & produksi belum selesai → tidak expired meski jam sudah lewat
      final isLastAndIncomplete = !isComplete && label == lastLabel;
      final closesAt = (i + 1 < opensAtByIndex.length)
          ? opensAtByIndex[i + 1]
          : null;

      final _HourlyBucketStatus newStatus;
      if (closesAt != null && !now.isBefore(closesAt) && !isLastAndIncomplete) {
        newStatus = _HourlyBucketStatus.expired;
      } else if (!now.isBefore(opensAt)) {
        newStatus = _HourlyBucketStatus.available;
      } else {
        newStatus = _HourlyBucketStatus.locked;
      }

      // Overdue: bucket terakhir yang belum selesai tapi sudah melewati
      // durasi window normal tanpa disubmit (tidak dipaksa expired).
      final nominalClosesAt = closesAt ?? opensAt.add(_kInputWindowDuration);
      final isOverdue = isLastAndIncomplete && !now.isBefore(nominalClosesAt);

      // Countdown "terbuka dalam ..." saat masih terkunci menunggu window,
      // atau "tertutup dalam ..." saat sedang available (non-bucket terakhir).
      final windowOpensAt = newStatus == _HourlyBucketStatus.locked
          ? opensAt
          : null;
      final windowClosesAt =
          (newStatus == _HourlyBucketStatus.available && closesAt != null)
          ? closesAt
          : null;

      final isActive =
          newStatus == _HourlyBucketStatus.available ||
          newStatus == _HourlyBucketStatus.expired;
      _bucketStates[label] = _HourlyBucketData(
        status: newStatus,
        isOverdue: isOverdue,
        windowOpensAt: windowOpensAt,
        windowClosesAt: windowClosesAt,
        carryOverIn: isActive ? lastSubmittedCarryOut : 0,
        carryOverInByJenis: isActive ? Map.from(lastCarryOutByJenis) : {},
        pcsInput: 0,
        labelsCreated: 0,
        carryOverOut: 0,
      );
    }
  }

  /// Submit batch downtime (mesin berhenti, tanpa produksi) — hanya kirim
  /// noProduksi/hourStart/isDowntime/keterangan, tanpa berat/cycleTime/
  /// counter/items. Carry-over diteruskan apa adanya (tidak ada pcs
  /// terkonsumsi) supaya bucket berikutnya tetap dapat carry-in yang benar.
  Future<void> _submitDowntimeBucket({
    required String label,
    required String hourStart,
    required _HourlyBucketData currentData,
    required String? keterangan,
  }) async {
    final trimmedKeterangan = (keterangan ?? '').trim();
    if (trimmedKeterangan.isEmpty) return;

    final payload = <String, dynamic>{
      'noProduksi': widget.noProduksi,
      'hourStart': hourStart,
      'isDowntime': true,
      'keterangan': trimmedKeterangan,
      'items': const [],
    };

    final InjectBatchSubmitResult result;
    try {
      result = await _prodRepo.submitBatch(payload);
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal menyimpan: $e', backgroundColor: Colors.red);
      return;
    }
    if (!mounted) return;

    setState(() {
      _bucketStates[label] = _HourlyBucketData(
        status: _HourlyBucketStatus.submitted,
        carryOverIn: currentData.carryOverIn,
        carryOverInByJenis: currentData.carryOverInByJenis,
        pcsInput: 0,
        carryOverOut: currentData.carryOverIn,
        carryOverOutByJenis: currentData.carryOverInByJenis,
        labelsCreated: 0,
        keterangan: result.keterangan ?? trimmedKeterangan,
        isDowntime: true,
      );
      _recomputeBucketStatuses();
    });

    _showSnack('✅ Downtime tercatat', backgroundColor: Colors.orange);
  }

  Future<void> _onBucketSubmit(
    String label,
    List<_JenisSubmitItem> jenisItems,
    double? berat,
    double? cycleTime,
    int? counter,
    SisaJenisDraft? sisa, {
    String? keterangan,
    bool isLastBucket = false,
    bool isDowntime = false,
  }) async {
    final currentData = _bucketStates[label];
    if (currentData == null) return;

    final hourStart = label.split(' - ').first.trim();

    if (isDowntime) {
      await _submitDowntimeBucket(
        label: label,
        hourStart: hourStart,
        currentData: currentData,
        keterangan: keterangan,
      );
      return;
    }

    final pplData = _pcsPerLabelData;

    // Item dengan pcs 0 tetap dikirim (termasuk pada bucket sebelum terakhir)
    // supaya input 0 tersimpan, bukan dibuang diam-diam. Hanya batch yang
    // benar-benar kosong (tanpa jenis sama sekali) yang dilewati.
    final itemsToSubmit = jenisItems;
    if (itemsToSubmit.isEmpty) return;

    final carryOutByJenis = <int, int>{};
    final newlyConsumedJenis = <int>{};
    int totalCarryOverIn = 0;
    int totalPcsInput = 0;
    int totalLabelsCreated = 0;
    int totalCarryOverOut = 0;

    final itemsPayload = itemsToSubmit.map((item) {
      final ppl = pplData?.pplForJenis(item.jenis.idJenis) ?? 100;
      final totalPcs = item.carryOverIn + item.pcs;
      final int carryOut;
      if (isLastBucket) {
        carryOut = 0;
        totalLabelsCreated += (totalPcs ~/ ppl) + (totalPcs % ppl > 0 ? 1 : 0);
      } else {
        final alreadyConsumed = _initialTargetConsumedJenis.contains(
          item.jenis.idJenis,
        );
        final split = _splitIntoLabels(
          totalPcs: totalPcs,
          standardPpl: ppl,
          initialPpl: _discardedInitialJenis.contains(item.jenis.idJenis)
              ? null
              : pplData?.initialPplForJenis(item.jenis.idJenis),
          alreadyConsumedInitial: alreadyConsumed,
        );
        carryOut = split.carryOverOut;
        totalLabelsCreated += split.labelsCreated;
        if (!alreadyConsumed && split.labelsCreated > 0) {
          newlyConsumedJenis.add(item.jenis.idJenis);
        }
      }
      carryOutByJenis[item.jenis.idJenis] = carryOut;
      totalCarryOverIn += item.carryOverIn;
      totalPcsInput += item.pcs;
      totalCarryOverOut += carryOut;
      return <String, dynamic>{
        'idJenis': item.jenis.idJenis,
        'pcsInput': item.pcs,
        'carryOverIn': item.carryOverIn,
        'carryOverOut': carryOut,
      };
    }).toList();

    final payload = <String, dynamic>{
      'noProduksi': widget.noProduksi,
      'hourStart': hourStart,
      if (berat != null) 'berat': berat,
      if (cycleTime != null) 'cycleTime': cycleTime,
      if (counter != null) 'counter': counter,
      'items': itemsPayload,
      // Sisa akhir shift hanya untuk bucket terakhir. Boleh banyak jenis,
      // dikirim sebagai array of {id, berat}.
      if (isLastBucket && (sisa?.bonggolanPayload.isNotEmpty ?? false))
        'bonggolan': sisa!.bonggolanPayload,
      if (isLastBucket && (sisa?.rejectPayload.isNotEmpty ?? false))
        'reject': sisa!.rejectPayload,
      if (keterangan != null && keterangan.trim().isNotEmpty)
        'keterangan': keterangan.trim(),
    };

    final InjectBatchSubmitResult result;
    try {
      result = await _prodRepo.submitBatch(payload);
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal menyimpan: $e', backgroundColor: Colors.red);
      return;
    }
    if (!mounted) return;

    // Kalau response tidak membawa label (mis. backend versi lama), tetap
    // tampilkan input user supaya bucket tetap terbaca.
    final savedBonggolan = result.bonggolanList.isNotEmpty
        ? result.bonggolanList
        : _fallbackSisaLabels(sisa, isBonggolan: true);
    final savedReject = result.rejectList.isNotEmpty
        ? result.rejectList
        : _fallbackSisaLabels(sisa, isBonggolan: false);

    setState(() {
      _initialTargetConsumedJenis.addAll(newlyConsumedJenis);
      _bucketStates[label] = _HourlyBucketData(
        status: _HourlyBucketStatus.submitted,
        carryOverIn: totalCarryOverIn,
        carryOverInByJenis: {
          for (final i in itemsToSubmit) i.jenis.idJenis: i.carryOverIn,
        },
        pcsInput: totalPcsInput,
        pcsInputByJenis: {
          for (final i in itemsToSubmit) i.jenis.idJenis: i.pcs,
        },
        labelsCreated: totalLabelsCreated,
        carryOverOut: totalCarryOverOut,
        carryOverOutByJenis: carryOutByJenis,
        berat: berat,
        cycleTime: cycleTime,
        counter: counter,
        keterangan: result.keterangan ?? keterangan,
        labelsFwip: result.furnitureWIP,
        labelsBarangJadi: result.barangJadi,
        labelsBonggolan: savedBonggolan,
        labelsReject: savedReject,
      );
      _recomputeBucketStatuses();
    });

    if (totalLabelsCreated > 0) {
      _showSnack(
        '✅ $totalLabelsCreated label tercipta',
        backgroundColor: Colors.green,
      );
    } else if (totalPcsInput > 0) {
      _showSnack(
        '✅ Pcs tersimpan · sisa $totalCarryOverOut pcs carry-over',
        backgroundColor: Colors.green,
      );
    } else {
      _showSnack('✅ Data tersimpan', backgroundColor: Colors.green);
    }
  }

  /// Rekonstruksi label sisa akhir shift dari input user, dipakai kalau
  /// response server tidak menyertakan label yang baru dibuat.
  List<InjectBatchLabelItem> _fallbackSisaLabels(
    SisaJenisDraft? sisa, {
    required bool isBonggolan,
  }) {
    if (sisa == null) return const [];
    if (isBonggolan) {
      return [
        for (final r in sisa.bonggolan)
          if (r.jenis != null && (SisaJenisDraft.beratOf(r.beratCtrl) ?? 0) > 0)
            InjectBatchLabelItem(
              code: '',
              namaJenis: r.jenis!.namaBonggolan,
              berat: SisaJenisDraft.beratOf(r.beratCtrl),
            ),
      ];
    }
    return [
      for (final r in sisa.reject)
        if (r.jenis != null && (SisaJenisDraft.beratOf(r.beratCtrl) ?? 0) > 0)
          InjectBatchLabelItem(
            code: '',
            namaJenis: r.jenis!.namaReject,
            berat: SisaJenisDraft.beratOf(r.beratCtrl),
          ),
    ];
  }

  void _updateBreadcrumb() {
    if (!mounted) return;
    AppShell.breadcrumb.value = [
      ..._prevBreadcrumb.map(
        (s) => BreadcrumbSegment(
          s.label,
          onTap: () {
            AppShell.breadcrumb.value = _prevBreadcrumb;
            AppShell.shellNavigatorKey.currentState?.pop();
          },
        ),
      ),
      BreadcrumbSegment(_breadcrumbLabel),
    ];
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _scanPartialMode.dispose();
    // Breadcrumb must update after the current frame — updating a ValueNotifier
    // during unmount triggers setState on AppShell while the tree is locked.
    final prev = _prevBreadcrumb;
    final label = _cachedBreadcrumbLabel;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = AppShell.breadcrumb.value;
      if (current.isNotEmpty && current.last.label == label) {
        AppShell.breadcrumb.value = prev;
      }
    });
    super.dispose();
  }

  // ── Back ───────────────────────────────────────────────────────────────────

  Future<bool> _onWillPop() async {
    final vm = context.read<InjectProductionInputViewModel>();
    if (vm.totalTempCount == 0) return true;

    final shouldPop = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => UnsavedTempWarningDialog(
        totalTempCount: vm.totalTempCount,
        submitSummary: vm.getSubmitSummary(),
        onSavePressed: () {
          Navigator.of(ctx).pop(false);
          _handleSave();
        },
      ),
    );

    if (shouldPop == true) {
      vm.clearAllTempItems();
      return true;
    }
    return false;
  }

  // ── Snack ──────────────────────────────────────────────────────────────────

  void _showSnack(String msg, {Color? backgroundColor}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: backgroundColor,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ── Save ───────────────────────────────────────────────────────────────────

  Future<void> _handleSave() async {
    final vm = context.read<InjectProductionInputViewModel>();
    if (vm.totalTempCount == 0) {
      _showSnack(
        'Tidak ada data untuk disimpan',
        backgroundColor: Colors.orange,
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ConfirmSaveTempDialog(
        totalTempCount: vm.totalTempCount,
        submitSummary: vm.getSubmitSummary(),
      ),
    );
    if (confirm != true || !mounted) return;

    final success = await vm.submitTempItems(widget.noProduksi);
    if (!mounted) return;

    if (success) {
      _showSnack('✅ Data berhasil disimpan', backgroundColor: Colors.green);
    } else {
      final errMsg = vm.submitError ?? 'Kesalahan tidak diketahui';
      await showDialog(
        context: context,
        builder: (_) =>
            ErrorStatusDialog(title: 'Gagal Menyimpan', message: errMsg),
      );
    }
  }

  Future<void> _confirmClearTemp() async {
    final vm = context.read<InjectProductionInputViewModel>();
    if (vm.totalTempCount == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Hapus Semua Temp?',
        message:
            'Yakin ingin menghapus ${vm.totalTempCount} item temp?\n'
            'Data yang belum disimpan akan hilang.',
        confirmLabel: 'Hapus',
        confirmIcon: Icons.delete_sweep,
      ),
    );
    if (confirmed != true || !mounted) return;
    vm.clearAllTempItems();
    _showSnack('Semua temp items dihapus');
  }

  // ── Riwayat (Timeline) ───────────────────────────────────────────────────

  Future<void> _openTimelineDialog() async {
    if (!mounted) return;
    await ProductionFlowHelpers.openTimeline(
      context: context,
      idMesin: _header?.idMesin,
      tanggal: _header?.tglProduksi,
      onMissingContext: () => _showSnack(
        'Data mesin/tanggal tidak tersedia',
        backgroundColor: Colors.orange,
      ),
      dialogBuilder: (idMesin, tgl) => InjectShiftTimelineDialog(
        namaMesin: _header?.namaMesin,
        tanggal: tgl,
        shift: _header?.shift ?? 1,
        currentNoProduksi: widget.noProduksi,
        primaryColor: _kInjectPrimary,
        borderColor: _kInjectBorder,
        emptyMessage: 'Belum ada riwayat produksi pada shift ini.',
        loadTimeline: () async {
          final list = await _prodRepo.fetchByMesinTanggalShift(
            idMesin: idMesin,
            tanggal: tgl,
            shift: _header?.shift ?? 1,
          );
          return list
              .map(
                (e) => InjectShiftTimelineEntry(
                  noProduksi: e.noProduksi,
                  hourStart: e.hourStart,
                  hourEnd: e.hourEnd,
                  isLocked: e.isLocked,
                  outputs: e.outputs.map((o) => o.namaJenis).toList(),
                  namaCetakan: e.namaCetakan,
                  namaWarna: e.namaWarna,
                  namaFurnitureMaterial: e.namaFurnitureMaterial,
                ),
              )
              .toList();
        },
      ),
    );
  }

  // ── Terminate ─────────────────────────────────────────────────────────────

  Future<void> _openTerminateDialog() async {
    final h = _header;
    if (h == null || widget.noProduksi.isEmpty) return;

    // Cari bucket available terakhir
    final lastAvailable = _bucketLabelOrder.reversed.firstWhere(
      (l) => _bucketStates[l]?.status == _HourlyBucketStatus.available,
      orElse: () => '',
    );

    // carryOverIn untuk terminate = carryOverOut dari bucket submitted terakhir.
    // Jika ada bucket available, carryOverIn-nya sudah diset = carryOverOut submitted terakhir.
    // Jika tidak ada bucket available, ambil langsung dari submitted terakhir.
    int carryOverIn;
    Map<int, int> carryOverInByJenis;
    String terminateHourStart;

    // Bucket terakhir yang punya data pcs (submitted atau expired) — dipakai
    // sebagai fallback kalau tidak ada bucket available maupun submitted, mis.
    // saat operator membuka layar setelah seluruh window bucket lewat.
    final lastFilled = _bucketLabelOrder.reversed.firstWhere((l) {
      final s = _bucketStates[l]?.status;
      return s == _HourlyBucketStatus.submitted ||
          s == _HourlyBucketStatus.expired;
    }, orElse: () => '');

    // Fallback terakhir: jam mulai produksi dari header. Selalu ada selama
    // bucket terhitung, jadi terminate tidak pernah jalan dengan hourStart kosong.
    final headerHourStart = _normalizeHourString(h.hourStart);

    if (lastAvailable.isNotEmpty) {
      carryOverIn = _bucketStates[lastAvailable]?.carryOverIn ?? 0;
      carryOverInByJenis =
          _bucketStates[lastAvailable]?.carryOverInByJenis ??
          const <int, int>{};
      terminateHourStart = lastAvailable.split(' - ').first.trim();
    } else if (lastFilled.isNotEmpty) {
      carryOverIn = _bucketStates[lastFilled]?.carryOverOut ?? 0;
      carryOverInByJenis =
          _bucketStates[lastFilled]?.carryOverOutByJenis ?? const <int, int>{};
      // hourStart = ujung akhir dari bucket terisi terakhir (= awal bucket berikutnya)
      terminateHourStart = lastFilled.split(' - ').last.trim();
    } else {
      carryOverIn = 0;
      carryOverInByJenis = const <int, int>{};
      terminateHourStart = headerHourStart ?? '';
    }

    if (terminateHourStart.trim().isEmpty) {
      _showSnack(
        'Tidak dapat terminate: jam mulai produksi tidak diketahui.',
        backgroundColor: Colors.red,
      );
      return;
    }

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InjectTerminateDialog(
        noProduksi: widget.noProduksi,
        hourStart: terminateHourStart,
        hourEnd: h.hourEnd ?? '',
        carryOverIn: carryOverIn,
        carryOverInByJenis: carryOverInByJenis,
        outputJenisList: h.outputs,
      ),
    );
    if (!mounted) return;
    if (result == true) {
      _showSnack(
        '✅ Produksi berhasil di-terminate',
        backgroundColor: Colors.red,
      );
      if (mounted) Navigator.of(context).pop();
    }
  }

  // ── Split Time (Ganti) ────────────────────────────────────────────────────

  Future<void> _openSplitTimeDialog() async {
    final h = _header;
    if (h == null || h.idMesin == 0 || h.tglProduksi == null) return;

    final blockedReason = _splitWindowBlockedReason;
    if (blockedReason != null) {
      _showSnack(blockedReason, backgroundColor: Colors.red);
      return;
    }

    // Tampilkan menu pilih mode ganti
    final mode = await showDialog<_GantiMode>(
      context: context,
      builder: (ctx) => _GantiModeDialog(
        currentCetakan: h.namaCetakan,
        currentWarna: h.namaWarna,
        currentMaterial: h.namaFurnitureMaterial,
      ),
    );
    if (!mounted || mode == null) return;

    // Cari bucket available terakhir untuk carry-over dan hourStart
    final lastAvailable = _bucketLabelOrder.reversed.firstWhere(
      (l) => _bucketStates[l]?.status == _HourlyBucketStatus.available,
      orElse: () => '',
    );
    final carryOverIn = _bucketStates[lastAvailable]?.carryOverIn ?? 0;
    final lastBucketHourStart = lastAvailable.isNotEmpty
        ? lastAvailable.split(' - ').first.trim()
        : null;

    final result = await showDialog<InjectBatchSubmitResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InjectSplitTimeDialogV3(
        idMesin: h.idMesin,
        tglProduksi: h.tglProduksi!,
        currentHourEnd: h.hourEnd,
        currentCetakan: h.namaCetakan,
        currentWarna: h.namaWarna,
        currentMaterial: h.namaFurnitureMaterial,
        lockedIdCetakan: mode == _GantiMode.warnaAndMaterial
            ? h.idCetakan
            : null,
        lockedNamaCetakan: mode == _GantiMode.warnaAndMaterial
            ? h.namaCetakan
            : null,
        carryOverIn: carryOverIn,
        pcsPerLabel: _pcsPerLabelData?.items.isNotEmpty == true
            ? _pcsPerLabelData!.items.first.pcsPerLabel
            : 100,
        counterCurrent: _pcsPerLabelData?.counterCurrent,
        outputJenisList: h.outputs,
        noProduksi: widget.noProduksi,
        lastBucketHourStart: lastBucketHourStart,
        splitWindowStart: _splitWindow?.min,
        splitWindowEnd: _splitWindow?.max,
      ),
    );
    if (!mounted) return;
    if (result != null) {
      _showSnack('✅ Produksi berhasil diganti', backgroundColor: Colors.green);
      // Fetch ulang batch untuk mendapatkan label terbaru dari bucket yang di-split
      if (lastBucketHourStart != null && mounted) {
        try {
          final batches = await _prodRepo.fetchBatch(widget.noProduksi);
          if (!mounted) return;
          final matchedBatch = batches.cast<InjectBatchItem?>().firstWhere(
            // Split-time menyimpan hourStart sebagai "HH:mm:ss" sedangkan nilai
            // lokal "HH:mm", jadi bandingkan dalam bentuk menit.
            (b) =>
                b != null &&
                _hourToMinutes(b.hourStart) ==
                    _hourToMinutes(lastBucketHourStart),
            orElse: () => null,
          );
          if (matchedBatch != null) {
            final printEntries = _buildPrintableEntriesFromBatch(matchedBatch);
            if (printEntries.isNotEmpty && mounted) {
              await showDialog<void>(
                context: context,
                builder: (_) => _BucketPrintDialog(
                  hourLabel: lastBucketHourStart,
                  entries: printEntries,
                  onPrint: (selected) => _printLabelsBatch(selected),
                ),
              );
            }
          }
        } catch (_) {}
      }
      if (mounted) Navigator.of(context).pop();
    }
  }

  // ── Scan / Lookup ──────────────────────────────────────────────────────────

  Future<void> _openScanDialog() async {
    // Formula inputs (material yang diterima) untuk panel kiri dialog scan —
    // pola yang sama seperti Washing production input screen.
    final formulaData = context.read<InjectFormulaViewModel>().data;

    // Master Input/Output belum diset: formula termuat & ada output, tapi tidak
    // ada satu pun input formula → scan label tidak dapat dilakukan.
    final outputs = formulaData?.outputs ?? const [];
    final hasAnyFormula = outputs.any((o) => o.formulas.isNotEmpty);
    if (formulaData != null && outputs.isNotEmpty && !hasAnyFormula) {
      final jenis = outputs
          .map((o) => o.namaJenis.trim())
          .where((n) => n.isNotEmpty)
          .join(', ');
      await showDialog<void>(
        context: context,
        builder: (_) => ErrorStatusDialog(
          title: 'Master Input Output Belum Diset',
          message:
              'Isi data output "$jenis" ke dalam Master Input Output '
              'terlebih dahulu untuk dapat melakukan proses scan label.',
        ),
      );
      return;
    }

    final formulaOutputs = outputs
        .map(
          (o) => ProductionFormulaOutput(
            idJenis: o.idJenis,
            namaJenis: o.namaJenis,
            formulas: o.formulas
                .map(
                  (f) => ProductionFormulaItem(
                    inputId: f.inputId,
                    inputNama: f.inputNama ?? '',
                    kategoriNama: f.inputKategoriNama,
                    prefixLabel: f.inputKategoriKode,
                  ),
                )
                .toList(),
          ),
        )
        .toList();

    await showDialog<void>(
      context: context,
      builder: (_) => ProductionScanLabelDialog(
        manualHint: 'BB. / D. / H. / V. / F. / BP.',
        headerAction: _buildScanModeToggle(),
        primaryColor: _kInjectPrimary,
        formulaOutputs: formulaOutputs,
        onLookup: _onCodeReady,
      ),
    );
  }

  // Prefix label yang valid untuk proses Inject (sesuai validasi server).
  static const List<String> _validInjectPrefixes = [
    'BB.',
    'D.',
    'H.',
    'V.',
    'F.',
    'BP.',
  ];

  Future<String?> _onCodeReady(String code) async {
    // Validasi prefix di sisi klien agar pesan jelas (server balas 500 untuk
    // prefix tak dikenal: "Invalid prefix ...").
    final normalized = code.trim().toUpperCase();
    if (!_validInjectPrefixes.any((p) => normalized.startsWith(p))) {
      final prefix = normalized.contains('.')
          ? normalized.substring(0, normalized.indexOf('.') + 1)
          : normalized;
      return 'Prefix "$prefix" tidak diizinkan. '
          'Label valid: BB. (Furniture WIP), D. (Broker), H. (Mixer), '
          'V. (Gilingan), F. (Crusher), BP. (Bahan Pendukung).';
    }

    final vm = context.read<InjectProductionInputViewModel>();
    final res = await vm.lookupLabel(code, force: true);
    if (!mounted) return 'Halaman sudah tidak aktif';
    if (vm.lookupError != null) return 'Gagal ambil data: ${vm.lookupError}';
    if (res == null || res.found == false || res.data.isEmpty) {
      return 'Label "$code" tidak memiliki data yang tersedia.';
    }

    // Validasi kategori + jenis terhadap formula hasil fetch API (jika sudah
    // dimuat). Bahan Pendukung (BP.) ikut divalidasi ke kategori 'material'.
    final formulaData = context.read<InjectFormulaViewModel>().data;
    if (formulaData != null && formulaData.outputs.isNotEmpty) {
      final allowedTabs = _computeAllowedTabs(formulaData);
      final tab = normalized.startsWith('BP.')
          ? 'material'
          : _tabForPrefixType(res.prefixType);

      if (allowedTabs.isNotEmpty && tab != null && !allowedTabs.contains(tab)) {
        return 'Kategori label "${code.trim()}" tidak sesuai dengan formula produksi ini.';
      }

      if (tab != null) {
        final allowedInputIds =
            _computeAllowedInputIdsByTab(formulaData)[tab] ?? const <int>{};
        if (allowedInputIds.isNotEmpty) {
          final firstRow = res.data.first;
          final rawIdJenis = firstRow['idJenis'] ?? firstRow['IdJenis'];
          if (rawIdJenis != null) {
            final idJenis = (rawIdJenis as num).toInt();
            if (!allowedInputIds.contains(idJenis)) {
              final namaJenis =
                  firstRow['namaJenis'] ??
                  firstRow['NamaJenis'] ??
                  firstRow['Jenis'] ??
                  'tidak diketahui';
              return 'Jenis "$namaJenis" tidak terdaftar dalam formula produksi ini.';
            }
          }
        }
      }
    }

    // Bahan Pendukung (BP.): langsung ambil semua quantity ke material temp,
    // tanpa dialog pilih sak. Sudah lolos validasi formula di atas.
    if (normalized.startsWith('BP.')) {
      await _handleBahanPendukungScan(vm, res);
      return null;
    }

    if (res.prefixType == PrefixType.furnitureWip) {
      await _handleFwipPcsFlow(vm, res);
    } else if (res.prefixType == PrefixType.crusher) {
      // Crusher (F.) tidak mendukung mode PARTIAL — hanya FULL, dan tidak ada
      // sak per item sehingga langsung commit tanpa dialog (sama seperti
      // proses Gilingan/Broker untuk prefix full-only).
      if (_isPartialMode) {
        await PartialModeNotSupportedDialog.show(
          context: context,
          labelType: res.prefixType.displayName,
          onOk: () {},
        );
        return 'Crusher tidak mendukung mode PARTIAL';
      }
      _switchToInputTab('crusher');
      _autoCommitFullOnly(vm, res);
    } else {
      // Kategori ber-sak (Mixer H., Broker D., Gilingan V.) memakai dialog
      // pilih sak — sama seperti inject v1..operator bisa memilih mode FULL
      // atau PARTIAL lewat tombol di header dialog scan, dan mode itu diteruskan
      // ke dialog sebagai `isPartialMode`.
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => InjectSakPickerDialog(
          noProduksi: widget.noProduksi,
          isPartialMode: _isPartialMode,
        ),
      );
    }
    return null;
  }

  /// Pindah tab input setelah scan label (dipakai untuk prefix crusher).
  void _switchToInputTab(String tab) {
    if (_selectedInputTab == tab) return;
    setState(() {
      _selectedInputTab = tab;
      _isSelecting = false;
      _selectedGroups.clear();
    });
  }

  /// Commit langsung untuk prefix full-only (Crusher): tidak ada dialog pilih
  /// sak maupun input berat, berat label dipakai apa adanya.
  void _autoCommitFullOnly(
    InjectProductionInputViewModel vm,
    ProductionLabelLookupResult res,
  ) {
    if (res.data.isEmpty) return;
    final row = res.data.first;
    vm.clearPicks();
    vm.togglePick(row);
    final r = vm.commitPickedToTemp(noProduksi: widget.noProduksi);
    if (!mounted) return;
    _showSnack(
      r.added > 0
          ? '✅ ${res.prefixType.displayName} ditambahkan'
          : 'Gagal menambahkan atau sudah ada',
      backgroundColor: r.added > 0 ? Colors.green : Colors.orange,
    );
  }

  /// Bahan Pendukung: tanya jumlah per label (default seluruh sisa). Mendukung
  /// input PARSIAL: operator boleh isi qty kurang dari sisa label; backend
  /// mengurangkan Qty label sehingga sisanya tetap bisa dipakai.
  Future<void> _handleBahanPendukungScan(
    InjectProductionInputViewModel vm,
    ProductionLabelLookupResult res,
  ) async {
    final items = res.data
        .map((row) => BahanPendukungItem.fromJson(row))
        .where((it) => (it.idCabinetMaterial ?? 0) > 0)
        .toList();
    if (items.isEmpty) {
      _showSnack(
        'Label ini tidak memiliki data bahan pendukung',
        backgroundColor: Colors.orange,
      );
      return;
    }

    int added = 0, skipped = 0;
    for (final it in items) {
      final label = (it.noBahanPendukung ?? '').trim();
      if (label.isEmpty || vm.hasScannedBahanPendukungLabel(label)) {
        skipped++;
        continue;
      }
      if (!mounted) break;
      final result = await showDialog<BahanPendukungQtyResult>(
        context: context,
        barrierDismissible: true,
        builder: (_) =>
            BahanPendukungQtyDialog(item: it, primaryColor: _kInjectPrimary),
      );
      if (result == null) {
        skipped++;
        continue;
      }
      if (vm.addScannedBahanPendukungItem(it, qty: result.qty)) {
        added++;
      } else {
        skipped++;
      }
    }

    if (!mounted) return;
    _showSnack(
      added > 0
          ? '✅ $added Bahan Pendukung ditambahkan${skipped > 0 ? ' • $skipped terlewati/batal' : ''}'
          : 'Bahan pendukung sudah ditambahkan sebelumnya',
      backgroundColor: added > 0 ? Colors.green : Colors.orange,
    );
  }

  Future<void> _handleFwipPcsFlow(
    InjectProductionInputViewModel vm,
    ProductionLabelLookupResult res,
  ) async {
    int totalAdded = 0, totalSkipped = 0;
    for (int i = 0; i < res.typedItems.length; i++) {
      final item = res.typedItems[i];
      if (item is! FurnitureWipItem) continue;
      final rawRow = res.data[i];
      final simpleKey = res.simpleKey(rawRow);
      if (vm.isInTempKeys(simpleKey)) {
        totalSkipped++;
        continue;
      }
      if (!mounted) break;
      final result = await showDialog<ProductionPcsInputResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ProductionPcsInputDialog(
          item: item,
          itemIndex: i,
          totalItems: res.typedItems.length,
          primaryColor: _kInjectPrimary,
        ),
      );
      if (result == null) continue;
      final originalPcs = rawRow['pcs'] ?? rawRow['Pcs'];
      final originalIsPartial = rawRow['isPartial'];
      if (result.isPartial) {
        rawRow['pcs'] = result.pcs;
        rawRow['Pcs'] = result.pcs;
        rawRow['isPartial'] = true;
        rawRow['IsPartial'] = true;
      }
      vm.clearPicks();
      vm.togglePick(rawRow);
      final r = vm.commitPickedToTemp(noProduksi: widget.noProduksi);
      rawRow['pcs'] = originalPcs;
      rawRow['Pcs'] = originalPcs;
      rawRow['isPartial'] = originalIsPartial;
      rawRow['IsPartial'] = originalIsPartial;
      totalAdded += r.added;
      totalSkipped += r.skipped;
    }
    if (!mounted) return;
    _showSnack(
      totalAdded > 0
          ? '✅ Ditambahkan $totalAdded item${totalSkipped > 0 ? ' • $totalSkipped terlewati' : ''}'
          : 'Tidak ada item yang ditambahkan',
      backgroundColor: totalAdded > 0 ? Colors.green : Colors.orange,
    );
  }

  // ── Cabinet Material ───────────────────────────────────────────────────────

  Future<void> _deleteExistingMaterial(
    InjectProductionInputViewModel vm,
    CabinetMaterialItem item,
  ) async {
    final name = item.Nama ?? 'Material';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Hapus Material?',
        message: 'Yakin ingin menghapus $name?',
        confirmLabel: 'Hapus',
        confirmIcon: Icons.delete_outline,
      ),
    );
    if (confirmed != true || !mounted) return;
    final success = await vm.deleteItems(widget.noProduksi, [item]);
    if (!mounted) return;
    _showSnack(
      success ? '✅ Material berhasil dihapus' : (vm.deleteError ?? 'Gagal'),
      backgroundColor: success ? Colors.green : Colors.red,
    );
  }

  // ── Title keys ─────────────────────────────────────────────────────────────

  String _fwipTitleKey(FurnitureWipItem e) {
    final part = (e.noFurnitureWIPPartial ?? '').trim();
    return part.isNotEmpty ? part : (e.noFurnitureWIP ?? '-');
  }

  String _brokerTitleKey(BrokerItem e) {
    final part = (e.noBrokerPartial ?? '').trim();
    return part.isNotEmpty ? part : (e.noBroker ?? '-');
  }

  String _mixerTitleKey(MixerItem e) {
    final part = (e.noMixerPartial ?? '').trim();
    return part.isNotEmpty ? part : (e.noMixer ?? '-');
  }

  String _gilinganTitleKey(GilinganItem e) {
    final part = (e.noGilinganPartial ?? '').trim();
    return part.isNotEmpty ? part : (e.noGilingan ?? '-');
  }

  String _crusherTitleKey(CrusherItem e) => e.noCrusher ?? '-';

  // ── Multi-select input (keluarkan label dari proses) ───────────────────────

  void _startSelecting(String key, List<dynamic> items) {
    if (_isLockedOrComplete) return;
    setState(() {
      _isSelecting = true;
      _selectedGroups[key] = items;
    });
  }

  void _toggleSelection(String key, List<dynamic> items) {
    setState(() {
      if (_selectedGroups.containsKey(key)) {
        _selectedGroups.remove(key);
        if (_selectedGroups.isEmpty) _isSelecting = false;
      } else {
        _selectedGroups[key] = items;
      }
    });
  }

  void _cancelSelection() {
    setState(() {
      _isSelecting = false;
      _selectedGroups.clear();
    });
  }

  // Long-press pada tile masuk mode multi-select dengan tile itu terpilih.
  void _deleteInputGroup(
    InjectProductionInputViewModel vm,
    String labelKey,
    List<dynamic> items,
  ) {
    _startSelecting(labelKey, items);
  }

  Future<void> _deleteSelected(InjectProductionInputViewModel vm) async {
    if (_selectedGroups.isEmpty) return;
    final count = _selectedGroups.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Keluarkan Label Input?',
        message:
            'Yakin ingin mengeluarkan $count label dari proses ini?\n'
            'Label tidak akan dihapus, hanya dilepas dari proses.',
        confirmLabel: 'Keluarkan',
        confirmIcon: Icons.logout,
      ),
    );
    if (confirmed != true || !mounted) return;
    final allItems = _selectedGroups.values.expand((l) => l).toList();
    final success = await vm.deleteItems(widget.noProduksi, allItems);
    if (!mounted) return;
    _cancelSelection();
    _showSnack(
      success
          ? '✅ $count label berhasil dikeluarkan dari proses'
          : (vm.deleteError ?? 'Gagal'),
      backgroundColor: success ? Colors.green : Colors.red,
    );
  }

  /// Grup-grup pada tab input yang sedang aktif (untuk aksi "Pilih Semua").
  Map<String, List<Object>> _activeInputGroups({
    required Map<String, List<FurnitureWipItem>> fwipGroups,
    required Map<String, List<BrokerItem>> brokerGroups,
    required Map<String, List<MixerItem>> mixerGroups,
    required Map<String, List<GilinganItem>> gilinganGroups,
    required Map<String, List<CrusherItem>> crusherGroups,
  }) {
    switch (_selectedInputTab) {
      case 'fwip':
        return {for (final e in fwipGroups.entries) e.key: e.value};
      case 'broker':
        return {for (final e in brokerGroups.entries) e.key: e.value};
      case 'mixer':
        return {for (final e in mixerGroups.entries) e.key: e.value};
      case 'gilingan':
        return {for (final e in gilinganGroups.entries) e.key: e.value};
      case 'crusher':
        return {for (final e in crusherGroups.entries) e.key: e.value};
      default:
        return const {};
    }
  }

  Widget _buildSelectionBar(
    InjectProductionInputViewModel vm,
    Map<String, List<Object>> groups,
  ) {
    final total = groups.length;
    final allSelected = total > 0 && _selectedGroups.length >= total;
    return ProductionInputSelectionBar(
      accentColor: _kInjectPrimary,
      count: _selectedGroups.length,
      totalAvailable: total,
      allSelected: allSelected,
      isBusy: vm.isDeleting,
      onCancel: _cancelSelection,
      onToggleAll: allSelected
          ? () => setState(_selectedGroups.clear)
          : () => setState(() {
              for (final e in groups.entries) {
                _selectedGroups[e.key] = e.value;
              }
            }),
      onRelease: _isLockedOrComplete ? null : () => _deleteSelected(vm),
    );
  }

  // ── Formula → tab input yang diizinkan ──────────────────────────────────────

  static const List<String> _inputTabOrder = [
    'fwip',
    'broker',
    'mixer',
    'gilingan',
    'crusher',
    'material',
  ];

  /// Set tab yang boleh ditampilkan berdasarkan kategori input pada formula.
  /// Kosong = formula belum termuat / tak dikenali → tampilkan semua tab.
  Set<String> _computeAllowedTabs(InjectFormulaData? data) {
    if (data == null || data.outputs.isEmpty) return const {};
    final tabs = <String>{};
    for (final o in data.outputs) {
      for (final f in o.formulas) {
        final k = '${f.inputKategoriKode} ${f.inputKategoriNama}'.toLowerCase();
        if (k.contains('furniture') ||
            k.contains('fwip') ||
            k.contains('wip')) {
          tabs.add('fwip');
        }
        if (k.contains('broker')) tabs.add('broker');
        if (k.contains('mixer')) tabs.add('mixer');
        if (k.contains('gilingan')) tabs.add('gilingan');
        if (k.contains('crusher')) tabs.add('crusher');
        if (k.contains('material') ||
            k.contains('kabinet') ||
            k.contains('cabinet') ||
            k.contains('bahanpendukung') ||
            k.contains('pendukung')) {
          tabs.add('material');
        }
      }
    }
    return tabs;
  }

  /// InputId formula yang diizinkan per tab, berdasarkan kategori input pada
  /// formula (hasil fetch API). Dipakai untuk validasi jenis label saat scan.
  Map<String, Set<int>> _computeAllowedInputIdsByTab(InjectFormulaData? data) {
    final map = <String, Set<int>>{};
    if (data == null) return map;
    for (final o in data.outputs) {
      for (final f in o.formulas) {
        final k = '${f.inputKategoriKode} ${f.inputKategoriNama}'.toLowerCase();
        String? tab;
        if (k.contains('furniture') ||
            k.contains('fwip') ||
            k.contains('wip')) {
          tab = 'fwip';
        } else if (k.contains('broker')) {
          tab = 'broker';
        } else if (k.contains('mixer')) {
          tab = 'mixer';
        } else if (k.contains('gilingan')) {
          tab = 'gilingan';
        } else if (k.contains('crusher')) {
          tab = 'crusher';
        } else if (k.contains('material') ||
            k.contains('kabinet') ||
            k.contains('cabinet') ||
            k.contains('bahanpendukung') ||
            k.contains('pendukung')) {
          tab = 'material';
        }
        if (tab != null) {
          (map[tab] ??= <int>{}).add(f.inputId);
        }
      }
    }
    return map;
  }

  String? _tabForPrefixType(PrefixType type) {
    switch (type) {
      case PrefixType.furnitureWip:
        return 'fwip';
      case PrefixType.broker:
        return 'broker';
      case PrefixType.mixer:
        return 'mixer';
      case PrefixType.gilingan:
        return 'gilingan';
      case PrefixType.crusher:
        return 'crusher';
      default:
        return null;
    }
  }

  // ── Input panel ────────────────────────────────────────────────────────────

  Widget _buildInputPanel({
    required InjectProductionInputViewModel vm,
    required bool locked,
    required bool loading,
    required bool canDelete,
    required Set<String> allowedTabs,
    required Map<String, List<FurnitureWipItem>> fwipGroups,
    required Map<String, List<BrokerItem>> brokerGroups,
    required Map<String, List<MixerItem>> mixerGroups,
    required Map<String, List<GilinganItem>> gilinganGroups,
    required Map<String, List<CrusherItem>> crusherGroups,
    required List<CabinetMaterialItem> materialAll,
    required Set<int> tempMaterialIds,
  }) {
    bool tabVisible(String key) =>
        allowedTabs.isEmpty || allowedTabs.contains(key);
    // ── per-tab metrics ────────────────────────────────────────────
    double fwipBerat = 0;
    int fwipPcs = 0;
    for (final items in fwipGroups.values) {
      for (final i in items) {
        fwipPcs += i.pcs ?? 0;
        fwipBerat += i.berat ?? 0;
      }
    }
    int brokerSak = 0;
    double brokerBerat = 0;
    for (final items in brokerGroups.values) {
      for (final i in items) {
        brokerSak += 1;
        brokerBerat += i.berat ?? 0;
      }
    }
    int mixerSak = 0;
    double mixerBerat = 0;
    for (final items in mixerGroups.values) {
      for (final i in items) {
        mixerSak += 1;
        mixerBerat += i.berat ?? 0;
      }
    }
    double gilinganBerat = 0;
    for (final items in gilinganGroups.values) {
      for (final i in items) {
        gilinganBerat += i.berat ?? 0;
      }
    }
    double crusherBerat = 0;
    for (final items in crusherGroups.values) {
      for (final i in items) {
        crusherBerat += i.berat ?? 0;
      }
    }
    final materialCount = materialAll.length;
    final materialQty = materialAll.fold<num>(
      0,
      (sum, it) => sum + (it.Jumlah ?? 0),
    );

    // ── grand total ────────────────────────────────────────────────
    final grandLabel =
        fwipGroups.length +
        brokerGroups.length +
        mixerGroups.length +
        gilinganGroups.length +
        crusherGroups.length +
        materialCount;
    final grandSak = brokerSak + mixerSak + materialQty;
    final grandBerat =
        fwipBerat + brokerBerat + mixerBerat + gilinganBerat + crusherBerat;

    // ── active-tab summary ─────────────────────────────────────────
    SectionSummary activeTabSummary() {
      switch (_selectedInputTab) {
        case 'fwip':
          return SectionSummary(
            totalData: fwipGroups.length,
            totalSak: fwipPcs,
            totalBerat: 0,
          );
        case 'broker':
          return SectionSummary(
            totalData: brokerGroups.length,
            totalSak: brokerSak,
            totalBerat: brokerBerat,
          );
        case 'mixer':
          return SectionSummary(
            totalData: mixerGroups.length,
            totalSak: mixerSak,
            totalBerat: mixerBerat,
          );
        case 'gilingan':
          return SectionSummary(
            totalData: gilinganGroups.length,
            totalSak: 0,
            totalBerat: gilinganBerat,
          );
        case 'crusher':
          return SectionSummary(
            totalData: crusherGroups.length,
            totalSak: 0,
            totalBerat: crusherBerat,
          );
        case 'material':
          return SectionSummary(
            totalData: materialCount,
            totalSak: materialQty,
            totalBerat: 0,
          );
        default:
          return SectionSummary(totalData: 0, totalSak: 0, totalBerat: 0);
      }
    }

    final tabCounts = {
      'fwip': fwipGroups.length,
      'broker': brokerGroups.length,
      'mixer': mixerGroups.length,
      'gilingan': gilinganGroups.length,
      'crusher': crusherGroups.length,
      'material': materialCount,
    };

    return Container(
      decoration: productionPanelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 1, 1, 1),
            child: Row(
              children: [
                productionSectionHeader(
                  Icons.input_rounded,
                  'Input',
                  primaryColor: _kInjectPrimary,
                ),
                const Spacer(),
                SaveButtonWithBadge(
                  count: vm.totalTempCount,
                  isLoading: vm.isSubmitting,
                  onPressed: _handleSave,
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Hapus Semua Temp',
                  onPressed: vm.totalTempCount > 0 ? _confirmClearTemp : null,
                  icon: Icon(
                    Icons.delete_sweep,
                    size: 20,
                    color: vm.totalTempCount > 0
                        ? Colors.red.shade700
                        : Colors.grey.shade400,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _kInjectBorder),
          // Body
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProductionFolderTabBar(
                    selectedValue: _selectedInputTab,
                    accentColor: _kInjectPrimary,
                    tabs: [
                      if (tabVisible('fwip'))
                        ProductionTabItem(
                          value: 'fwip',
                          label: 'Furniture WIP',
                          count: tabCounts['fwip'] ?? 0,
                        ),
                      if (tabVisible('broker'))
                        ProductionTabItem(
                          value: 'broker',
                          label: 'Broker',
                          count: tabCounts['broker'] ?? 0,
                        ),
                      if (tabVisible('mixer'))
                        ProductionTabItem(
                          value: 'mixer',
                          label: 'Mixer',
                          count: tabCounts['mixer'] ?? 0,
                        ),
                      if (tabVisible('gilingan'))
                        ProductionTabItem(
                          value: 'gilingan',
                          label: 'Gilingan',
                          count: tabCounts['gilingan'] ?? 0,
                        ),
                      if (tabVisible('crusher'))
                        ProductionTabItem(
                          value: 'crusher',
                          label: 'Crusher',
                          count: tabCounts['crusher'] ?? 0,
                        ),
                      if (tabVisible('material'))
                        ProductionTabItem(
                          value: 'material',
                          label: 'Material',
                          count: tabCounts['material'] ?? 0,
                        ),
                    ],
                    onChanged: (v) {
                      if (_selectedInputTab != v) {
                        setState(() {
                          _selectedInputTab = v;
                          _isSelecting = false;
                          _selectedGroups.clear();
                        });
                      }
                    },
                  ),
                  Expanded(
                    child: ProductionInputCategoryBlock(
                      color: _kInjectPrimary,
                      isLoading: loading,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: LayoutBuilder(
                              builder: (ctx, c) => SizedBox(
                                width: c.maxWidth,
                                child: _buildActiveInputTab(
                                  vm: vm,
                                  locked: locked,
                                  canDelete: canDelete,
                                  fwipGroups: fwipGroups,
                                  brokerGroups: brokerGroups,
                                  mixerGroups: mixerGroups,
                                  gilinganGroups: gilinganGroups,
                                  crusherGroups: crusherGroups,
                                  materialAll: materialAll,
                                  tempMaterialIds: tempMaterialIds,
                                  constraints: c,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (_isSelecting)
                            _buildSelectionBar(
                              vm,
                              _activeInputGroups(
                                fwipGroups: fwipGroups,
                                brokerGroups: brokerGroups,
                                mixerGroups: mixerGroups,
                                gilinganGroups: gilinganGroups,
                                crusherGroups: crusherGroups,
                              ),
                            )
                          else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ProductionCategorySummaryTile(
                                        summary: activeTabSummary(),
                                        accentColor: _kInjectPrimary,
                                        sakLabel:
                                            (_selectedInputTab == 'fwip' ||
                                                _selectedInputTab == 'material')
                                            ? 'Qty'
                                            : 'Sak',
                                        showBerat:
                                            _selectedInputTab != 'fwip' &&
                                            _selectedInputTab != 'material',
                                        showLabel: true,
                                      ),
                                      const SizedBox(height: 6),
                                      ProductionInputGrandTotalBar(
                                        totalLabel: grandLabel,
                                        totalSak: grandSak,
                                        totalBerat: grandBerat,
                                        color: _kInjectPrimary,
                                        sakLabel: 'Qty',
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FloatingActionButton(
                                  heroTag: 'fab_scan_inject_input',
                                  mini: true,
                                  backgroundColor: locked
                                      ? Colors.grey.shade300
                                      : _kInjectPrimary,
                                  foregroundColor: Colors.white,
                                  onPressed: locked || vm.isLookupLoading
                                      ? null
                                      : _openScanDialog,
                                  child: vm.isLookupLoading
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.qr_code_scanner),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveInputTab({
    required InjectProductionInputViewModel vm,
    required bool locked,
    required bool canDelete,
    required Map<String, List<FurnitureWipItem>> fwipGroups,
    required Map<String, List<BrokerItem>> brokerGroups,
    required Map<String, List<MixerItem>> mixerGroups,
    required Map<String, List<GilinganItem>> gilinganGroups,
    required Map<String, List<CrusherItem>> crusherGroups,
    required List<CabinetMaterialItem> materialAll,
    required Set<int> tempMaterialIds,
    required BoxConstraints constraints,
  }) {
    switch (_selectedInputTab) {
      case 'fwip':
        return _buildFwipTab(
          vm: vm,
          fwipGroups: fwipGroups,
          constraints: constraints,
        );
      case 'broker':
        return _buildLabelGroupTab<BrokerItem>(
          groups: brokerGroups,
          emptyMessage: 'Belum ada label Broker',
          constraints: constraints,
          tileBuilder: (key, items) => ProductionInputGroupTile(
            listenable: vm,
            title: (items.isNotEmpty ? items.first.namaJenis : '-') ?? '-',
            headerSubtitle: key,
            tileMetrics: [
              (
                Icons.scale_outlined,
                '${items.fold<double>(0, (s, i) => s + (i.berat ?? 0)).toStringAsFixed(1)} kg',
              ),
            ],
            color: _kInjectPrimary,
            isTemp: vm.hasTemporaryDataForLabel(key),
            expandable: true,
            isPartialGroup: items.any((x) => x.isPartialRow),
            isSelected: _selectedGroups.containsKey(key),
            onTap: _isSelecting ? () => _toggleSelection(key, items) : null,
            onLongPress: _isSelecting
                ? null
                : () => _deleteInputGroup(vm, key, items),
            detailsBuilder: () => [],
            chipItemsBuilder: () => items.map((item) {
              final isTemp =
                  vm.tempBroker.contains(item) ||
                  vm.tempBrokerPartial.contains(item);
              return ProductionSakChip(
                label: item.noBroker ?? '-',
                berat: item.berat,
                isTemp: isTemp,
                isPartial: item.isPartialRow,
                onDelete: isTemp ? () => vm.deleteTempBrokerItem(item) : null,
              );
            }).toList(),
          ),
        );
      case 'mixer':
        return _buildLabelGroupTab<MixerItem>(
          groups: mixerGroups,
          emptyMessage: 'Belum ada label Mixer',
          constraints: constraints,
          tileBuilder: (key, items) => ProductionInputGroupTile(
            listenable: vm,
            title: (items.isNotEmpty ? items.first.namaJenis : '-') ?? '-',
            headerSubtitle: key,
            tileMetrics: [
              (
                Icons.scale_outlined,
                '${items.fold<double>(0, (s, i) => s + (i.berat ?? 0)).toStringAsFixed(1)} kg',
              ),
            ],
            color: _kInjectPrimary,
            isTemp: vm.hasTemporaryDataForLabel(key),
            expandable: true,
            isPartialGroup: items.any((x) => x.isPartialRow),
            isSelected: _selectedGroups.containsKey(key),
            onTap: _isSelecting ? () => _toggleSelection(key, items) : null,
            onLongPress: _isSelecting
                ? null
                : () => _deleteInputGroup(vm, key, items),
            detailsBuilder: () => [],
            chipItemsBuilder: () => items.map((item) {
              final isTemp =
                  vm.tempMixer.contains(item) ||
                  vm.tempMixerPartial.contains(item);
              return ProductionSakChip(
                label: item.noMixer ?? '-',
                berat: item.berat,
                isTemp: isTemp,
                isPartial: item.isPartialRow,
                onDelete: isTemp ? () => vm.deleteTempMixerItem(item) : null,
              );
            }).toList(),
          ),
        );
      case 'gilingan':
        return _buildLabelGroupTab<GilinganItem>(
          groups: gilinganGroups,
          emptyMessage: 'Belum ada label Gilingan',
          constraints: constraints,
          tileBuilder: (key, items) => ProductionInputGroupTile(
            listenable: vm,
            title: (items.isNotEmpty ? items.first.namaJenis : '-') ?? '-',
            headerSubtitle: key,
            tileMetrics: [
              (
                Icons.scale_outlined,
                '${items.fold<double>(0, (s, i) => s + (i.berat ?? 0)).toStringAsFixed(1)} kg',
              ),
            ],
            color: _kInjectPrimary,
            isTemp: vm.hasTemporaryDataForLabel(key),
            expandable: true,
            isPartialGroup: items.any((x) => x.isPartialRow),
            isSelected: _selectedGroups.containsKey(key),
            onTap: _isSelecting ? () => _toggleSelection(key, items) : null,
            onLongPress: _isSelecting
                ? null
                : () => _deleteInputGroup(vm, key, items),
            detailsBuilder: () => [],
            chipItemsBuilder: () => items.map((item) {
              final isTemp =
                  vm.tempGilingan.contains(item) ||
                  vm.tempGilinganPartial.contains(item);
              return ProductionSakChip(
                label: item.noGilingan ?? '-',
                berat: item.berat,
                isTemp: isTemp,
                isPartial: item.isPartialRow,
                onDelete: isTemp ? () => vm.deleteTempGilinganItem(item) : null,
              );
            }).toList(),
          ),
        );
      case 'crusher':
        return _buildLabelGroupTab<CrusherItem>(
          groups: crusherGroups,
          emptyMessage: 'Belum ada label Crusher',
          constraints: constraints,
          tileBuilder: (key, items) => ProductionInputGroupTile(
            listenable: vm,
            title: (items.isNotEmpty ? items.first.namaJenis : '-') ?? '-',
            headerSubtitle: key,
            tileMetrics: [
              (
                Icons.scale_outlined,
                '${items.fold<double>(0, (s, i) => s + (i.berat ?? 0)).toStringAsFixed(1)} kg',
              ),
            ],
            color: _kInjectPrimary,
            isTemp: vm.hasTemporaryDataForLabel(key),
            expandable: true,
            isPartialGroup: false,
            isSelected: _selectedGroups.containsKey(key),
            onTap: _isSelecting ? () => _toggleSelection(key, items) : null,
            onLongPress: _isSelecting
                ? null
                : () => _deleteInputGroup(vm, key, items),
            detailsBuilder: () => [],
            chipItemsBuilder: () => items.map((item) {
              final isTemp = vm.tempCrusher.contains(item);
              return ProductionSakChip(
                label: item.noCrusher ?? '-',
                berat: item.berat,
                isTemp: isTemp,
                onDelete: isTemp ? () => vm.deleteTempCrusherItem(item) : null,
              );
            }).toList(),
          ),
        );
      case 'material':
        return _buildMaterialTab(
          vm: vm,
          locked: locked,
          canDelete: canDelete,
          materialAll: materialAll,
          tempMaterialIds: tempMaterialIds,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildFwipTab({
    required InjectProductionInputViewModel vm,
    required Map<String, List<FurnitureWipItem>> fwipGroups,
    required BoxConstraints constraints,
  }) {
    return ProductionOutputCategoryContent(
      footer: const SizedBox.shrink(),
      child: fwipGroups.isEmpty
          ? const Center(
              child: Text('Tidak ada data', style: TextStyle(fontSize: 11)),
            )
          : GridView(
              padding: const EdgeInsets.all(6),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: constraints.maxWidth < 380 ? 2 : 3,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                mainAxisExtent: 72,
              ),
              children: fwipGroups.entries.map((entry) {
                final hasPartial = entry.value.any((x) => x.isPartialRow);
                // Selalu tampilkan noFurnitureWIP (nomor label asli), bukan
                // noFurnitureWIPPartial — grouping key (entry.key) tetap
                // dipakai untuk matching/delete temp item.
                final displaySubtitle = entry.value.isNotEmpty
                    ? ((entry.value.first.noFurnitureWIP ?? '')
                              .trim()
                              .isNotEmpty
                          ? entry.value.first.noFurnitureWIP!.trim()
                          : entry.key)
                    : entry.key;
                return ProductionInputGroupTile(
                  listenable: vm,
                  title:
                      (entry.value.isNotEmpty
                          ? entry.value.first.namaJenis
                          : '-') ??
                      '-',
                  headerSubtitle: displaySubtitle,
                  tileMetrics: [
                    (
                      Icons.inventory_2_outlined,
                      '${entry.value.fold<int>(0, (s, i) => s + (i.pcs ?? 0))} pcs',
                    ),
                  ],
                  color: _kInjectPrimary,
                  isTemp: vm.hasTemporaryDataForLabel(entry.key),
                  expandable: !hasPartial,
                  isPartialGroup: hasPartial,
                  partialReference: hasPartial
                      ? (entry.value
                                .firstWhere((x) => x.isPartialRow)
                                .noFurnitureWIP ??
                            '-')
                      : null,
                  isSelected: _selectedGroups.containsKey(entry.key),
                  onTap: _isSelecting
                      ? () => _toggleSelection(entry.key, entry.value)
                      : null,
                  onLongPress: _isSelecting
                      ? null
                      : () => _deleteInputGroup(vm, entry.key, entry.value),
                  detailsBuilder: () => [],
                  chipItemsBuilder: () {
                    final dbItems =
                        vm
                            .inputsOf(widget.noProduksi)
                            ?.furnitureWip
                            .where((x) => _fwipTitleKey(x) == entry.key) ??
                        const [];
                    final items = [
                      ...vm.tempFurnitureWipPartial.where(
                        (x) => _fwipTitleKey(x) == entry.key,
                      ),
                      ...dbItems,
                      ...vm.tempFurnitureWip.where(
                        (x) => _fwipTitleKey(x) == entry.key,
                      ),
                    ];
                    return items.map((item) {
                      final isTemp =
                          vm.tempFurnitureWip.contains(item) ||
                          vm.tempFurnitureWipPartial.contains(item);
                      return ProductionSakChip(
                        label: item.noFurnitureWIP ?? '-',
                        berat: item.berat,
                        isTemp: isTemp,
                        isPartial: item.isPartialRow,
                        onDelete: isTemp
                            ? () => vm.deleteTempFurnitureWipItem(item)
                            : null,
                      );
                    }).toList();
                  },
                );
              }).toList(),
            ),
    );
  }

  Widget _buildLabelGroupTab<T>({
    required Map<String, List<T>> groups,
    required String emptyMessage,
    required BoxConstraints constraints,
    required Widget Function(String key, List<T> items) tileBuilder,
  }) {
    if (groups.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
        ),
      );
    }
    return GridView(
      padding: const EdgeInsets.all(6),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: constraints.maxWidth < 380 ? 2 : 3,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        mainAxisExtent: 72,
      ),
      children: groups.entries.map((e) => tileBuilder(e.key, e.value)).toList(),
    );
  }

  Widget _buildMaterialTab({
    required InjectProductionInputViewModel vm,
    required bool locked,
    required bool canDelete,
    required List<CabinetMaterialItem> materialAll,
    required Set<int> tempMaterialIds,
  }) {
    if (materialAll.isEmpty) {
      return const Center(
        child: Text(
          'Belum ada label Material',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: materialAll.length,
      itemBuilder: (context, index) {
        final item = materialAll[index];
        final id = item.IdCabinetMaterial ?? 0;
        final isTemp = id == 0 || tempMaterialIds.contains(id);
        return CabinetMaterialListTile(
          item: item,
          isTemp: isTemp,
          bahanPendukungLabels: !isTemp
              ? item.noBahanPendukung
              : vm.bahanPendukungLabelsOf(id),
          onDeleteTemp: isTemp
              ? () {
                  vm.deleteTempCabinetMaterialItem(item);
                  _showSnack(
                    '✅ Material TEMP dihapus',
                    backgroundColor: Colors.green,
                  );
                }
              : null,
          onDeleteExisting: (!isTemp && canDelete)
              ? () => _deleteExistingMaterial(vm, item)
              : null,
        );
      },
    );
  }

  // ── Toolbar skeleton ─────────────────────────────────────────────────────

  Widget _buildToolbarSkeleton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Shimmer.fromColors(
        baseColor: Colors.grey.shade200,
        highlightColor: Colors.grey.shade50,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border(
              left: BorderSide(color: Colors.grey.shade300, width: 4),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              _skeletonBox(w: 72, h: 20, r: 20),
              const SizedBox(width: 16),
              _skeletonBox(w: 140, h: 14, r: 4),
              const SizedBox(width: 10),
              _skeletonBox(w: 100, h: 14, r: 4),
              const Spacer(),
              _skeletonBox(w: 64, h: 24, r: 6),
              const SizedBox(width: 6),
              _skeletonBox(w: 64, h: 24, r: 6),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeletonBox({required double w, required double h, double r = 4}) =>
      Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(r),
        ),
      );

  // ── Bucket print ──────────────────────────────────────────────────────────

  List<_PrintableLabelEntry> _buildPrintableEntries(String label) {
    final data = _bucketStates[label];
    if (data == null) return [];
    final outputs = _header?.outputs ?? const [];
    final singleOutputJenis = outputs.length == 1
        ? outputs.first.namaJenis
        : '';
    String resolveJenis(String fromLabel) =>
        fromLabel.isNotEmpty ? fromLabel : singleOutputJenis;
    final entries = <_PrintableLabelEntry>[];
    // Satu label hanya boleh masuk daftar cetak sekali. Label ber-kode kosong
    // (dari `_fallbackSisaLabels`) juga dibuang karena tidak punya PDF.
    final seen = <String>{};
    bool add(_PrintableLabelEntry e) {
      final code = e.code.trim();
      if (code.isEmpty || !seen.add(code)) return false;
      entries.add(e);
      return true;
    }

    for (final c in data.labelsFwip) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: resolveJenis(c.namaJenis),
          category: 'Furniture WIP',
          pdfUrl: ApiConstants.furnitureWipLabelPdf(c.code),
          feature: 'furniture_wip',
          markAsPrinted: () => FurnitureWipRepository().markAsPrinted(c.code),
          pcs: c.pcs,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }

    for (final c in data.labelsBarangJadi) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Barang Jadi',
          pdfUrl: ApiConstants.packingLabelPdf(c.code),
          feature: 'packing',
          markAsPrinted: () =>
              PackingRepository(api: ApiClient()).markAsPrinted(c.code),
          pcs: c.pcs,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    for (final c in data.labelsBonggolan) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Bonggolan',
          pdfUrl: ApiConstants.bonggolanLabelPdf(c.code),
          feature: 'bonggolan',
          markAsPrinted: () => BonggolanRepository().markAsPrinted(c.code),
          berat: c.berat,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    for (final c in data.labelsReject) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Reject',
          pdfUrl: ApiConstants.rejectLabelPdf(c.code),
          feature: 'reject',
          markAsPrinted: () =>
              RejectRepository(api: ApiClient()).markAsPrinted(c.code),
          berat: c.berat,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    entries.addAll(_buildProductionSisaEntries(label, excludeCodes: seen));
    return entries;
  }

  /// Bucket terakhir ikut memuat seluruh label bonggolan/reject produksi, bukan
  /// hanya yang terikat ke `hourStart` batch — supaya semua label bisa dicetak
  /// sekaligus dari satu tempat. Label ini tetap tercatat di level produksi
  /// (lihat catatan di `SisaLabelEditableSection`).
  List<_PrintableLabelEntry> _buildProductionSisaEntries(
    String label, {
    Set<String> excludeCodes = const {},
  }) {
    if (_bucketLabelOrder.isEmpty || _bucketLabelOrder.last != label) {
      return const [];
    }
    final entries = <_PrintableLabelEntry>[];
    final vm = context.read<InjectProductionInputViewModel>();
    final seen = {...excludeCodes};

    for (final o
        in vm.bonggolanOutputsOf(widget.noProduksi) ??
            const <InjectBonggolanOutputItem>[]) {
      if (o.noBonggolan.isEmpty || !seen.add(o.noBonggolan)) continue;
      entries.add(
        _PrintableLabelEntry(
          code: o.noBonggolan,
          namaJenis: o.namaBonggolan,
          category: 'Bonggolan',
          pdfUrl: ApiConstants.bonggolanLabelPdf(o.noBonggolan),
          feature: 'bonggolan',
          markAsPrinted: () =>
              BonggolanRepository().markAsPrinted(o.noBonggolan),
          berat: o.berat,
          hasBeenPrinted: o.hasBeenPrinted,
        ),
      );
    }
    for (final o
        in vm.rejectOutputsOf(widget.noProduksi) ??
            const <InjectRejectOutputItem>[]) {
      if (o.noReject.isEmpty || !seen.add(o.noReject)) continue;
      entries.add(
        _PrintableLabelEntry(
          code: o.noReject,
          namaJenis: o.namaJenis,
          category: 'Reject',
          pdfUrl: ApiConstants.rejectLabelPdf(o.noReject),
          feature: 'reject',
          markAsPrinted: () =>
              RejectRepository(api: ApiClient()).markAsPrinted(o.noReject),
          berat: o.berat,
          hasBeenPrinted: o.hasBeenPrinted,
        ),
      );
    }
    return entries;
  }

  List<_PrintableLabelEntry> _buildPrintableEntriesFromBatch(
    InjectBatchItem batch,
  ) {
    final outputs = _header?.outputs ?? const [];
    final singleOutputJenis = outputs.length == 1
        ? outputs.first.namaJenis
        : '';
    String resolveJenis(String fromLabel) =>
        fromLabel.isNotEmpty ? fromLabel : singleOutputJenis;
    final entries = <_PrintableLabelEntry>[];
    // Backend mencocokkan label ke batch lewat `DateTimeCreate`, jadi label
    // yang sama bisa muncul di lebih dari satu batch. De-duplikasi di sini
    // supaya jalur split-time tidak mencetak label yang sama dua kali.
    final seen = <String>{};
    bool add(_PrintableLabelEntry e) {
      final code = e.code.trim();
      if (code.isEmpty || !seen.add(code)) return false;
      entries.add(e);
      return true;
    }

    for (final c in batch.labels.furnitureWip) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: resolveJenis(c.namaJenis),
          category: 'Furniture WIP',
          pdfUrl: ApiConstants.furnitureWipLabelPdf(c.code),
          feature: 'furniture_wip',
          markAsPrinted: () => FurnitureWipRepository().markAsPrinted(c.code),
          pcs: c.pcs,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    for (final c in batch.labels.barangJadi) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Barang Jadi',
          pdfUrl: ApiConstants.packingLabelPdf(c.code),
          feature: 'packing',
          markAsPrinted: () =>
              PackingRepository(api: ApiClient()).markAsPrinted(c.code),
          pcs: c.pcs,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    for (final c in batch.labels.bonggolan) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Bonggolan',
          pdfUrl: ApiConstants.bonggolanLabelPdf(c.code),
          feature: 'bonggolan',
          markAsPrinted: () => BonggolanRepository().markAsPrinted(c.code),
          berat: c.berat,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    for (final c in batch.labels.reject) {
      add(
        _PrintableLabelEntry(
          code: c.code,
          namaJenis: c.namaJenis,
          category: 'Reject',
          pdfUrl: ApiConstants.rejectLabelPdf(c.code),
          feature: 'reject',
          markAsPrinted: () =>
              RejectRepository(api: ApiClient()).markAsPrinted(c.code),
          berat: c.berat,
          hasBeenPrinted: c.hasBeenPrinted,
        ),
      );
    }
    return entries;
  }

  void _openBucketPrintDialog(BuildContext ctx, String label) {
    final entries = _buildPrintableEntries(label);
    if (entries.isEmpty) return;
    // Cegah dobel-tap menumpuk dua dialog cetak dengan daftar yang sama —
    // tiap dialog akan mencetak ulang seluruh labelnya.
    if (_printDialogOpen) return;
    _printDialogOpen = true;
    showDialog<void>(
      context: ctx,
      builder: (_) => _BucketPrintDialog(
        hourLabel: label,
        entries: entries,
        onPrint: (selected) => _printLabelsBatch(selected),
      ),
    ).whenComplete(() => _printDialogOpen = false);
  }

  Future<void> _printLabelsBatch(List<_PrintableLabelEntry> entries) async {
    if (entries.isEmpty) return;
    // Satu kode label hanya boleh dicetak sekali per sesi cetak. Tanpa ini,
    // `pdfUrls` berisi URL yang sama dua kali dan `previewMultipleFromUrls`
    // mencetak satu halaman per elemen — label jadi tercetak ganda.
    final uniqueEntries = <_PrintableLabelEntry>[];
    final seenCodes = <String>{};
    for (final e in entries) {
      final code = e.code.trim();
      if (code.isEmpty || !seenCodes.add(code)) continue;
      uniqueEntries.add(e);
    }
    if (uniqueEntries.isEmpty) return;
    final printEntries = uniqueEntries;
    final lockApi = LabelPrintLockApi();
    final lockVm = context.read<LabelPrintLockSocketManager>();
    final queue = context.read<LabelPrintSyncQueue>();
    final rootCtx = Navigator.of(context, rootNavigator: true).context;

    // Acquire locks for all labels before opening the viewer
    final acquiredCodes = <String>{};
    for (final entry in printEntries) {
      if (!mounted) break;
      try {
        await lockApi.acquire(entry.code);
        acquiredCodes.add(entry.code);
      } catch (e) {
        if (mounted) {
          _showSnack(
            'Gagal lock ${entry.code}: $e',
            backgroundColor: Colors.red,
          );
        }
      }
    }

    // Track which labels were printed (synchronous, so finally block is accurate)
    final printedCodes = <String>{};

    // Build per-label callbacks — fire-and-forget async inside VoidCallback
    final callbacks = printEntries.map((entry) {
      return () {
            printedCodes.add(entry.code);
            () async {
              var needsIncrement = false;
              var needsRelease = false;
              try {
                final count = await entry.markAsPrinted();
                if (count != null) lockVm.setPrintCount(entry.code, count);
              } catch (_) {
                needsIncrement = true;
              }
              try {
                await lockApi.release(entry.code);
              } catch (_) {
                needsRelease = true;
              }
              if (needsIncrement || needsRelease) {
                await queue.enqueue(
                  feature: entry.feature,
                  noLabel: entry.code,
                  needsIncrement: needsIncrement,
                  needsReleaseLock: needsRelease,
                );
              }
            }().ignore();
          }
          as VoidCallback;
    }).toList();

    try {
      await PdfPrintService(defaultSystem: 'pps').previewMultipleFromUrls(
        context: rootCtx,
        pdfUrls: printEntries.map((e) => Uri.parse(e.pdfUrl)).toList(),
        title: 'Cetak ${printEntries.length} Label',
        onPrintedCallbacks: callbacks,
      );
    } finally {
      // Release locks for labels that were NOT printed (user cancelled / failed)
      for (final entry in printEntries) {
        if (acquiredCodes.contains(entry.code) &&
            !printedCodes.contains(entry.code)) {
          () async {
            try {
              await lockApi.release(entry.code);
            } catch (_) {
              await queue.enqueue(
                feature: entry.feature,
                noLabel: entry.code,
                needsReleaseLock: true,
              );
            }
          }().ignore();
        }
      }
    }
  }

  // ── Output panel ───────────────────────────────────────────────────────────

  /// Apakah seksi "Sisa Akhir Shift" (bonggolan & reject) sudah boleh diisi.
  ///
  /// Tetap di dalam bucket terakhir, tapi dibuka [_kSisaPanelLeadTime] lebih
  /// awal supaya operator bisa menyiapkan label sisa tanpa menunggu window
  /// bucket terakhir. Yang dibuka hanya label sisa — form input pcs/berat/
  /// cycle/counter tetap terkunci sampai bucketnya benar-benar terbuka.
  bool get _isSisaPanelOpen {
    if (_bucketLabelOrder.isEmpty) return false;
    final lastOpensAt = _bucketEndTimes[_bucketLabelOrder.last];
    if (lastOpensAt == null) return false;
    return !DateTime.now().isBefore(lastOpensAt.subtract(_kSisaPanelLeadTime));
  }

  /// Seksi label "Sisa Akhir Shift". Bonggolan & reject dikelola sebagai label
  /// mandiri (sama seperti tab Output), jadi user bebas menambah atau menghapus
  /// kapan saja — bukan sekali input_batch.
  ///
  /// Setelah produksi terkunci bagian ini tetap ditampilkan (dengan aksi
  /// tambah/hapus dimatikan) supaya label yang sudah terlanjur dibuat tetap
  /// terlihat.
  Widget _buildSisaLabelsSection(Color accent) {
    final vm = context.read<InjectProductionInputViewModel>();
    final locked = _isLockedOrComplete;
    return SisaLabelEditableSection(
      accent: accent,
      locked: locked,
      bonggolan: vm.bonggolanOutputsOf(widget.noProduksi) ?? [],
      reject: vm.rejectOutputsOf(widget.noProduksi) ?? [],
      onAddBonggolan: locked ? null : _openAddBonggolanOutputDialog,
      onAddReject: locked ? null : _openAddRejectOutputDialog,
      onDeleteBonggolan: locked
          ? null
          : (code) {
              final item = (vm.bonggolanOutputsOf(widget.noProduksi) ?? [])
                  .where((e) => e.noBonggolan == code)
                  .firstOrNull;
              if (item != null) _deleteBonggolanOutput(item);
            },
      onDeleteReject: locked
          ? null
          : (code) {
              final item = (vm.rejectOutputsOf(widget.noProduksi) ?? [])
                  .where((e) => e.noReject == code)
                  .firstOrNull;
              if (item != null) _deleteRejectOutput(item);
            },
      onTapBonggolan: (o) => _openBonggolanDetail(o),
      onTapReject: (o) => _openRejectDetail(o),
    );
  }

  void _openBonggolanDetail(InjectBonggolanOutputItem o) {
    showDialog<void>(
      context: context,
      builder: (_) => ProductionOutputDetailDialog(
        labelCode: o.noBonggolan,
        namaJenis: o.namaBonggolan,
        printCount: o.hasBeenPrinted,
        accentColor: _kInjectOutput,
        pdfUrl: ApiConstants.bonggolanLabelPdf(o.noBonggolan),
        feature: 'bonggolan',
        canPrint: !_isLockedOrComplete,
        markAsPrinted: () => BonggolanRepository().markAsPrinted(o.noBonggolan),
        onDelete: _isLockedOrComplete ? null : () => _deleteBonggolanOutput(o),
        metrics: [
          ProductionMetric(icon: Icons.scale_outlined, text: '${o.berat} kg'),
        ],
      ),
    );
  }

  void _openRejectDetail(InjectRejectOutputItem o) {
    showDialog<void>(
      context: context,
      builder: (_) => ProductionOutputDetailDialog(
        labelCode: o.noReject,
        namaJenis: o.namaJenis,
        printCount: o.hasBeenPrinted,
        accentColor: _kInjectOutput,
        pdfUrl: ApiConstants.rejectLabelPdf(o.noReject),
        feature: 'reject',
        canPrint: !_isLockedOrComplete,
        markAsPrinted: () =>
            RejectRepository(api: ApiClient()).markAsPrinted(o.noReject),
        onDelete: _isLockedOrComplete ? null : () => _deleteRejectOutput(o),
        metrics: [
          ProductionMetric(icon: Icons.scale_outlined, text: '${o.berat} kg'),
          if (o.pcs != null)
            ProductionMetric(
              icon: Icons.inventory_2_outlined,
              text: '${o.pcs} pcs',
            ),
        ],
      ),
    );
  }

  Widget _buildOutputPanel() {
    return Container(
      decoration: productionPanelDecoration(
        borderColor: _kInjectOutput.withValues(alpha: 0.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: Row(
              children: [
                productionSectionHeader(
                  Icons.output_rounded,
                  'Output',
                  iconColor: _kInjectOutput,
                  primaryColor: _kInjectPrimary,
                ),
                const Spacer(),
              ],
            ),
          ),
          const Divider(height: 1, color: _kInjectBorder),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: ProductionInputCategoryBlock(
                color: _kInjectOutput,
                isLoading: false,
                showBorder: false,
                contentPadding: EdgeInsets.zero,
                child: _buildBucketOutputList(),
              ),
            ),
          ),
          // Blok input bonggolan/reject hanya di panel Output saja — form input
          // batch produksi di bawah timeline tetap bersih.
        ],
      ),
    );
  }

  /// Reload daftar output + bucket setelah tambah/hapus label. Fire-and-forget
  /// dulu bikin daftar di samping jam tidak ikut ter-refresh, jadi sekarang
  /// ditunggu sampai selesai sebelum rebuild.
  Future<void> _refreshOutputTabs() async {
    final vm = context.read<InjectProductionInputViewModel>();
    await Future.wait([
      vm.loadBonggolanOutputs(widget.noProduksi, force: true),
      vm.loadRejectOutputs(widget.noProduksi, force: true),
    ]);
    if (!mounted) return;
    await _reloadBatches();
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _reloadBatches() async {
    try {
      final batches = await _prodRepo.fetchBatch(widget.noProduksi);
      if (!mounted) return;
      final ppl = _pcsPerLabelData;
      if (ppl == null) return;
      setState(() {
        _restoreBucketStatesFromBatches(batches, ppl);
        _pruneDeletedSisaLabels();
      });
    } catch (_) {}
  }

  /// Buang label bonggolan/reject yang sudah dihapus dari cache bucket.
  ///
  /// Backend mencocokkan label ke batch lewat `DateTimeCreate`, jadi label yang
  /// dihapus bisa masih nempel di `_bucketStates` kalau `GET /batch`-balik
  /// sesión sebelum DELETE selesai surge. Bandingkan dengan daftar output
  /// terkini: kode yang tidak ada lagi berarti sudah dihapus.
  void _pruneDeletedSisaLabels() {
    final vm = context.read<InjectProductionInputViewModel>();
    final liveBonggolan = {
      for (final o in vm.bonggolanOutputsOf(widget.noProduksi) ?? const [])
        o.noBonggolan,
    };
    final liveReject = {
      for (final o in vm.rejectOutputsOf(widget.noProduksi) ?? const [])
        o.noReject,
    };

    for (final label in _bucketLabelOrder) {
      final data = _bucketStates[label];
      if (data == null) continue;
      // Semua daftar label sekaligus di-de-duplikasi: fwip/barangJadi pernah
      // membawa duplikat dari merge bucket, dan ini satu-satunya tempat yang
      // menyentuh bucket tiap kali label sisa berubah.
      final fwip = _dedupeLabelItems(data.labelsFwip);
      final barangJadi = _dedupeLabelItems(data.labelsBarangJadi);
      final bonggolan = _dedupeLabelItems(
        data.labelsBonggolan.where((c) => liveBonggolan.contains(c.code)),
      );
      final reject = _dedupeLabelItems(
        data.labelsReject.where((c) => liveReject.contains(c.code)),
      );
      if (fwip.length == data.labelsFwip.length &&
          barangJadi.length == data.labelsBarangJadi.length &&
          bonggolan.length == data.labelsBonggolan.length &&
          reject.length == data.labelsReject.length) {
        continue;
      }
      _bucketStates[label] = _HourlyBucketData(
        status: data.status,
        carryOverIn: data.carryOverIn,
        pcsInput: data.pcsInput,
        labelsCreated: data.labelsCreated,
        carryOverOut: data.carryOverOut,
        isOverdue: data.isOverdue,
        windowOpensAt: data.windowOpensAt,
        windowClosesAt: data.windowClosesAt,
        berat: data.berat,
        cycleTime: data.cycleTime,
        counter: data.counter,
        keterangan: data.keterangan,
        isDowntime: data.isDowntime,
        carryOverInByJenis: data.carryOverInByJenis,
        pcsInputByJenis: data.pcsInputByJenis,
        carryOverOutByJenis: data.carryOverOutByJenis,
        labelsFwip: fwip,
        labelsBarangJadi: barangJadi,
        labelsBonggolan: bonggolan,
        labelsReject: reject,
      );
    }
  }

  Future<void> _deleteBonggolanOutput(InjectBonggolanOutputItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Hapus Label Bonggolan?',
        message:
            'Yakin ingin menghapus ${item.noBonggolan}?\nAksi ini tidak dapat dibatalkan.',
        confirmLabel: 'Hapus',
        confirmIcon: Icons.delete_outline,
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await BonggolanRepository().deleteBonggolan(item.noBonggolan);
      if (!mounted) return;
      _showSnack(
        '✅ ${item.noBonggolan} berhasil dihapus',
        backgroundColor: Colors.green,
      );
      await _refreshOutputTabs();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal menghapus: $e', backgroundColor: Colors.red);
    }
  }

  Future<void> _deleteRejectOutput(InjectRejectOutputItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Hapus Label Reject?',
        message:
            'Yakin ingin menghapus ${item.noReject}?\nAksi ini tidak dapat dibatalkan.',
        confirmLabel: 'Hapus',
        confirmIcon: Icons.delete_outline,
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await RejectRepository(api: ApiClient()).deleteReject(item.noReject);
      if (!mounted) return;
      _showSnack(
        '✅ ${item.noReject} berhasil dihapus',
        backgroundColor: Colors.green,
      );
      await _refreshOutputTabs();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Gagal menghapus: $e', backgroundColor: Colors.red);
    }
  }

  Future<void> _openAddBonggolanOutputDialog() async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProductionBonggolanOutputFormDialog(
        noProduksi: widget.noProduksi,
        tglProduksi: _header?.tglProduksi,
        accentColor: _kInjectOutput,
      ),
    );
    if (result == true) await _refreshOutputTabs();
  }

  Future<void> _openAddRejectOutputDialog() async {
    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProductionRejectOutputFormDialog(
        noProduksi: widget.noProduksi,
        tglProduksi: _header?.tglProduksi,
        accentColor: _kInjectOutput,
      ),
    );
    if (result != null && result != false) await _refreshOutputTabs();
  }

  Widget _buildBucketOutputList() {
    if (_bucketLabelOrder.isEmpty) {
      return const Center(
        child: Text(
          'Belum ada data jam produksi',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
        ),
      );
    }

    return _buildHourlyOutputTimeline<_BucketLabelEntry>(
      groups: _bucketLabelOrder.map((label) {
        final data = _bucketStates[label];
        // Set, bukan List — supaya kode label yang sama tidak tampil dua kali
        // di ringkasan card (indikasi label akan tercetak dua kali).
        final codes = <String>{
          ...?data?.labelsFwip.map((c) => c.code),
          ...?data?.labelsBarangJadi.map((c) => c.code),
        }..removeWhere((c) => c.trim().isEmpty);
        // Bucket terakhir juga menampilkan seluruh label bonggolan/reject
        // produksi supaya operator bisa mencetak semuanya dari satu tempat.
        codes.addAll(
          _buildProductionSisaEntries(
            label,
          ).map((e) => e.code).where((c) => c.trim().isNotEmpty),
        );
        return _HourlyTimelineGroup<_BucketLabelEntry>(
          label: label,
          items: const [],
          summaryText: codes.isEmpty ? null : codes.join(' · '),
        );
      }).toList(),
      emptyRangeMessage: 'Belum ada output',
      icon: Icons.schedule_outlined,
      summaryTextBuilder: (items) => '',
      tileBuilder: (_) => const SizedBox.shrink(),
      hourPcsSectionBuilder: (label) {
        final data = _bucketStates[label];
        if (data == null) return const SizedBox.shrink();
        final isLastBucket =
            _bucketLabelOrder.isNotEmpty && _bucketLabelOrder.last == label;
        return _HourlyPcsSection(
          data: data,
          headerOutputs: _header?.outputs ?? const [],
          pplByJenis: _pcsPerLabelData?.pplByJenis ?? const {},
          initialPplByJenis: _effectiveInitialPplByJenis,
          consumedInitialJenis: _initialTargetConsumedJenis,
          isLastBucket: isLastBucket,
          // Hanya bucket terakhir yang punya akses label sisa — bucket
          // sebelumnya tetap persis seperti sebelumnya (tanpa seksi bonggolan
          // & reject), baik tersedia maupun terkunci.
          sisaInputOpen: isLastBucket && _isSisaPanelOpen,
          sisaLabelsBuilder: isLastBucket ? _buildSisaLabelsSection : null,
          onSubmit:
              (
                jenisItems,
                berat,
                cycleTime,
                counter,
                sisa,
                keterangan,
                isDowntime,
              ) => _onBucketSubmit(
                label,
                jenisItems,
                berat,
                cycleTime,
                counter,
                sisa,
                keterangan: keterangan,
                isLastBucket: isLastBucket,
                isDowntime: isDowntime,
              ),
          onPrint: _isLockedOrComplete
              ? null
              : (ctx) => _openBucketPrintDialog(ctx, label),
          counterCurrent: _pcsPerLabelData?.counterCurrent,
          standarBerat: _pcsPerLabelData?.standarBerat,
          standarCycleTime: _pcsPerLabelData?.standarCycleTime,
        );
      },
      initiallyCollapsed: (label) {
        final status = _bucketStates[label]?.status;
        return status != _HourlyBucketStatus.available;
      },
      cardColorBuilder: (label) {
        final data = _bucketStates[label];
        if (data == null) return null;
        switch (data.status) {
          case _HourlyBucketStatus.submitted:
            return const Color(0xFF15803D);
          case _HourlyBucketStatus.available:
            return data.isOverdue ? const Color(0xFFB45309) : _kInjectPrimary;
          case _HourlyBucketStatus.expired:
            return const Color(0xFFDC2626);
          case _HourlyBucketStatus.locked:
            return null;
        }
      },
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Consumer<InjectProductionInputViewModel>(
      builder: (context, vm, _) {
        final loading = vm.isInputsLoading(widget.noProduksi);
        final err = vm.inputsError(widget.noProduksi);
        final inputs = vm.inputsOf(widget.noProduksi);
        final perm = context.watch<PermissionViewModel>();
        final locked = _isLockedOrComplete;
        final canDelete = perm.can('label_crusher:delete') && !locked;

        // Tab input dibatasi oleh kategori pada formula produksi.
        final allowedTabs = _computeAllowedTabs(
          context.watch<InjectFormulaViewModel>().data,
        );
        if (allowedTabs.isNotEmpty &&
            !allowedTabs.contains(_selectedInputTab)) {
          final target = _inputTabOrder.firstWhere(
            allowedTabs.contains,
            orElse: () => _selectedInputTab,
          );
          if (target != _selectedInputTab) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !allowedTabs.contains(_selectedInputTab)) {
                setState(() => _selectedInputTab = target);
              }
            });
          }
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            // ignore: use_build_context_synchronously
            final nav = Navigator.of(this.context);
            final canPop = await _onWillPop();
            if (canPop && mounted) nav.pop();
          },
          child: Scaffold(
            backgroundColor: _kInjectSurface,
            resizeToAvoidBottomInset: false,
            body: Column(
              children: [
                if (_header == null)
                  _buildToolbarSkeleton()
                else
                  ProductionWorkspaceToolbar(
                    noProduksi: widget.noProduksi,
                    isLocked: locked,
                    idMesin: _header?.idMesin,
                    namaJenis: _header?.namaJenis ?? _header?.namaMesin,
                    namaJenisList: (_header?.outputs ?? [])
                        .map((o) => o.namaJenis)
                        .toList(),
                    tglProduksi: _header?.tglProduksi,
                    shift: _header?.shift,
                    hourStart: _header?.hourStart,
                    hourEnd: _header?.hourEnd,
                    showTimeInfo: false,
                    primaryColor: _kInjectPrimary,
                    produksiStatus: _header?.produksiStatus,
                    onGanti: _canSplit ? _openSplitTimeDialog : null,
                    gantiDisabledReason: _canSplit
                        ? null
                        : (_splitWindowBlockedReason ??
                              'Tidak dapat ganti produksi: data pada jam saat ini sudah diinput. Tunggu jam berikutnya.'),
                    onTerminate: _canTerminate ? _openTerminateDialog : null,
                    terminateDisabledReason: _canTerminate
                        ? null
                        : 'Tidak dapat terminate: data pada jam saat ini sudah diinput. Tunggu jam berikutnya.',
                    onRiwayat: _openTimelineDialog,
                    onCetak: () => openProductionReportPdf(
                      context,
                      jenisProduksi: ProductionJenis.inject,
                      noProduksi: widget.noProduksi,
                    ),

                    scheduleArea: 'inject',
                    onPullSchedule: (entry) =>
                        openProductionFromSchedule(context, entry),
                    trailingActions: const [],
                  ),
                Expanded(
                  child: Builder(
                    builder: (_) {
                      if (err != null) {
                        return Center(
                          child: Text('Gagal memuat inputs:\n$err'),
                        );
                      }

                      final fwipAll = loading
                          ? <FurnitureWipItem>[]
                          : [
                              ...vm.tempFurnitureWip.reversed,
                              ...vm.tempFurnitureWipPartial.reversed,
                              ...?inputs?.furnitureWip,
                            ];
                      final brokerAll = loading
                          ? <BrokerItem>[]
                          : [
                              ...vm.tempBroker.reversed,
                              ...vm.tempBrokerPartial.reversed,
                              ...?inputs?.broker,
                            ];
                      final mixerAll = loading
                          ? <MixerItem>[]
                          : [
                              ...vm.tempMixer.reversed,
                              ...vm.tempMixerPartial.reversed,
                              ...?inputs?.mixer,
                            ];
                      final gilinganAll = loading
                          ? <GilinganItem>[]
                          : [
                              ...vm.tempGilingan.reversed,
                              ...vm.tempGilinganPartial.reversed,
                              ...?inputs?.gilingan,
                            ];
                      final crusherAll = loading
                          ? <CrusherItem>[]
                          : [...vm.tempCrusher.reversed, ...?inputs?.crusher];
                      final tempMat = vm.tempCabinetMaterial;
                      final dbMat =
                          inputs?.cabinetMaterial ??
                          const <CabinetMaterialItem>[];
                      final materialAll = <CabinetMaterialItem>[
                        ...tempMat,
                        ...dbMat,
                      ];
                      final tempMaterialIds = tempMat
                          .map((x) => x.IdCabinetMaterial ?? 0)
                          .where((id) => id > 0)
                          .toSet();

                      final fwipGroups = _groupBy(fwipAll, _fwipTitleKey);
                      final brokerGroups = _groupBy(brokerAll, _brokerTitleKey);
                      final mixerGroups = _groupBy(mixerAll, _mixerTitleKey);
                      final gilinganGroups = _groupBy(
                        gilinganAll,
                        _gilinganTitleKey,
                      );
                      final crusherGroups = _groupBy(
                        crusherAll,
                        _crusherTitleKey,
                      );

                      final outputPanel = Expanded(child: _buildOutputPanel());
                      final inputPanel = Expanded(
                        child: _buildInputPanel(
                          vm: vm,
                          locked: locked,
                          loading: loading,
                          canDelete: canDelete,
                          allowedTabs: allowedTabs,
                          fwipGroups: fwipGroups,
                          brokerGroups: brokerGroups,
                          mixerGroups: mixerGroups,
                          gilinganGroups: gilinganGroups,
                          crusherGroups: crusherGroups,
                          materialAll: materialAll,
                          tempMaterialIds: tempMaterialIds,
                        ),
                      );
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            inputPanel,
                            const SizedBox(width: 16),
                            outputPanel,
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ── Ganti mode ────────────────────────────────────────────────────────────────

enum _GantiMode { cetakan, warnaAndMaterial }

class _GantiModeDialog extends StatelessWidget {
  const _GantiModeDialog({
    this.currentCetakan,
    this.currentWarna,
    this.currentMaterial,
  });

  final String? currentCetakan;
  final String? currentWarna;
  final String? currentMaterial;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0F766E);

    Widget option({
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 20, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: Color(0xFF9CA3AF),
              ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Pilih Jenis Ganti',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if ((currentCetakan ?? '').isNotEmpty) ...[
                Text(
                  'Produksi saat ini: ${currentCetakan ?? '-'}'
                  '${(currentWarna ?? '').isNotEmpty ? ' · ${currentWarna}' : ''}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              option(
                icon: Icons.view_in_ar_rounded,
                title: 'Ganti Cetakan',
                subtitle: 'Pilih cetakan, warna & material baru dari awal',
                onTap: () => Navigator.of(context).pop(_GantiMode.cetakan),
              ),
              const SizedBox(height: 8),
              option(
                icon: Icons.palette_outlined,
                title: 'Ganti Warna & Material',
                subtitle: 'Cetakan tetap sama, hanya ganti warna & material',
                onTap: () =>
                    Navigator.of(context).pop(_GantiMode.warnaAndMaterial),
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pending pcs-per-label target dialog ─────────────────────────────────────────

/// Ditampilkan sekali di awal sesi kalau ada defisit label dari noProduksi
/// sebelumnya (mesin+jenis sama). Operator pilih lanjutkan sisa label itu,
/// atau reset & langsung pakai pcs-per-label standar.
class _PendingPcsTargetDialog extends StatelessWidget {
  const _PendingPcsTargetDialog({
    required this.namaBarang,
    required this.pcsPerLabelAwal,
    required this.pcsPerLabelStandar,
  });

  final String namaBarang;
  final int pcsPerLabelAwal;
  final int pcsPerLabelStandar;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFB45309);
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Ada Sisa Label dari Sesi Lalu',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '$namaBarang punya sisa $pcsPerLabelAwal pcs dari mesin ini di '
                'produksi sebelumnya yang belum jadi label. Lanjutkan sisa itu '
                'sebagai target label pertama ($pcsPerLabelAwal pcs), atau reset '
                'dan langsung pakai standar ($pcsPerLabelStandar pcs/label)?',
                style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        'Reset ke Standar\n($pcsPerLabelStandar pcs)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        'Lanjutkan Sisa\n($pcsPerLabelAwal pcs)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Helpers ────────────────────────────────────────────────────────────────────

/// Bagi total pcs jadi label, menghormati target awal yang direduksi
/// (defisit dari sesi sebelumnya di mesin+jenis yang sama) kalau ada dan
/// belum terpakai. Setelah target awal terpenuhi, sisa lanjut pakai
/// [standardPpl] seperti biasa (bisa menghasilkan >1 label sekaligus).
({int labelsCreated, int carryOverOut}) _splitIntoLabels({
  required int totalPcs,
  required int standardPpl,
  required int? initialPpl,
  required bool alreadyConsumedInitial,
}) {
  var remaining = totalPcs;
  var labels = 0;
  if (!alreadyConsumedInitial && initialPpl != null && initialPpl > 0) {
    if (remaining >= initialPpl) {
      labels += 1;
      remaining -= initialPpl;
    } else {
      return (labelsCreated: 0, carryOverOut: remaining);
    }
  }
  labels += remaining ~/ standardPpl;
  final carryOverOut = remaining % standardPpl;
  return (labelsCreated: labels, carryOverOut: carryOverOut);
}

Map<K, List<T>> _groupBy<K, T>(Iterable<T> items, K Function(T) keyFn) {
  final map = <K, List<T>>{};
  for (final item in items) {
    (map[keyFn(item)] ??= []).add(item);
  }
  return map;
}

int? _parseMinutes(String? value) {
  final raw = (value ?? '').trim();
  if (raw.isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  return (hour * 60) + minute;
}

String _formatHourMinute(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Buang label dengan kode kosong dan kode yang sudah muncul sebelumnya.
///
/// Dua sumber duplikasi:
/// 1. `_fallbackSisaLabels` membuat entri ber-kode `''` saat response server
///    tidak membawa label sisa — ikut masuk daftar cetak kalau tidak dibuang.
/// 2. Saat dua batch digabung ke satu bucket (submit + terminate, atau reload
///    batch setelah tambah/hapus label sisa), label yang sama bisa muncul di
///    kedua batch. Tanpa de-duplikasi, kode itu masuk daftar cetak dua kali
///    dan fisiknya tercetak dua kali.
List<InjectBatchLabelItem> _dedupeLabelItems(
  Iterable<InjectBatchLabelItem> items,
) {
  final seen = <String>{};
  final out = <InjectBatchLabelItem>[];
  for (final it in items) {
    final code = it.code.trim();
    if (code.isEmpty || !seen.add(code)) continue;
    out.add(it);
  }
  return out;
}

/// Ubah string jam dari server ("09:00", "09:00:00", "9:00", atau
/// "2026-10-13 09:00:00") menjadi jumlah menit sejak tengah malam. Lebih
/// longgar dari [_parseMinutes] supaya nilai yang menyimpan detik maupun
/// tanggal lengkap tetap bisa dicocokkan dengan label bucket (selalu "HH:mm").
int? _hourToMinutes(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return null;
  final anchored =
      RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s) ??
      RegExp(r'(\d{1,2}):(\d{2})').firstMatch(s);
  if (anchored == null) return null;
  final hour = int.tryParse(anchored.group(1)!);
  final minute = int.tryParse(anchored.group(2)!);
  if (hour == null || minute == null) return null;
  if (hour > 23 || minute > 59) return null;
  return hour * 60 + minute;
}

/// Gabungkan dua map per-jenis (nilai ditambahkan per idJenis).
Map<int, int> _mergeByJenis(Map<int, int> a, Map<int, int> b) {
  if (b.isEmpty) return Map.from(a);
  if (a.isEmpty) return Map.from(b);
  final out = Map<int, int>.from(a);
  b.forEach((k, v) => out[k] = (out[k] ?? 0) + v);
  return out;
}

/// Bagi [total] ke beberapa jenis output dengan bobot `pcsPerLabel` masing-masing
/// (metode largest-remainder, jumlah bagian selalu tepat sama dengan [total]).
/// Dipakai saat server hanya mengirim total flat tanpa array `items`, supaya
/// carry-over tetap terbagi per-jenis dan tidak hilang saat produksi multi-jenis.
Map<int, int> _distributeByPpl(
  int total,
  List<int> jenisIds,
  InjectPcsPerLabelResult pcsPerLabelData,
) {
  if (jenisIds.isEmpty || total == 0) return {};
  if (jenisIds.length == 1) return {jenisIds.first: total};

  final weights = jenisIds
      .map((id) => pcsPerLabelData.pplForJenis(id).clamp(1, 999999))
      .toList();
  final totalWeight = weights.fold<int>(0, (s, w) => s + w);
  if (totalWeight <= 0) return {jenisIds.first: total};

  final base = <int>[];
  final remainders = <int>[];
  var allocated = 0;
  for (var i = 0; i < jenisIds.length; i++) {
    final exact = total * weights[i];
    final q = exact ~/ totalWeight;
    base.add(q);
    remainders.add(exact - (q * totalWeight));
    allocated += q;
  }

  var leftover = total - allocated;
  final order = List<int>.generate(jenisIds.length, (i) => i)
    ..sort((a, b) {
      final cmp = remainders[b].compareTo(remainders[a]);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  var k = 0;
  while (leftover > 0 && order.isNotEmpty) {
    base[order[k % order.length]] += 1;
    leftover -= 1;
    k += 1;
  }

  return {for (var i = 0; i < jenisIds.length; i++) jenisIds[i]: base[i]};
}

/// Normalisasi string jam dari server ("HH:mm:ss", "HH:mm", atau satu digit)
/// menjadi "HH:mm:ss". Mengembalikan null kalau tidak bisa diparse.
String? _normalizeHourString(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(s);
  if (m == null) return null;
  final hh = int.tryParse(m.group(1)!);
  final mm = int.tryParse(m.group(2)!);
  final ss = int.tryParse(m.group(3) ?? '0') ?? 0;
  if (hh == null || hh < 0 || hh > 23) return null;
  if (mm == null || mm < 0 || mm > 59) return null;
  if (ss < 0 || ss > 59) return null;
  String p2(int v) => v.toString().padLeft(2, '0');
  return '${p2(hh)}:${p2(mm)}:${p2(ss)}';
}

Widget _buildHourlyOutputTimeline<T>({
  required List<_HourlyTimelineGroup<T>> groups,
  required String emptyRangeMessage,
  required IconData icon,
  required String Function(List<T> items) summaryTextBuilder,
  required Widget Function(T item) tileBuilder,
  String Function(T item)? categoryKeyBuilder,
  List<String>? categoryOrder,
  Widget Function(String categoryKey, int count)? categoryHeaderBuilder,
  String Function(T item)? subGroupKeyBuilder,
  Widget Function(String subGroupKey)? subGroupHeaderBuilder,
  Widget Function(String label)? hourPcsSectionBuilder,
  Widget? Function(String label)? headerActionBuilder,
  bool Function(String label)? initiallyCollapsed,
  Color? Function(String label)? cardColorBuilder,
}) {
  if (groups.isEmpty) {
    return Center(
      child: Text(
        emptyRangeMessage,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
      ),
    );
  }

  return ListView.separated(
    padding: const EdgeInsets.all(6),
    itemCount: groups.length,
    separatorBuilder: (_, __) => const SizedBox(height: 8),
    itemBuilder: (context, index) {
      final group = groups[index];
      final startCollapsed = initiallyCollapsed?.call(group.label) ?? false;
      final accentColor = cardColorBuilder?.call(group.label);
      return _CollapsibleHourlyCard<T>(
        group: group,
        icon: icon,
        summaryTextBuilder: summaryTextBuilder,
        tileBuilder: tileBuilder,
        categoryKeyBuilder: categoryKeyBuilder,
        categoryOrder: categoryOrder,
        categoryHeaderBuilder: categoryHeaderBuilder,
        subGroupKeyBuilder: subGroupKeyBuilder,
        subGroupHeaderBuilder: subGroupHeaderBuilder,
        hourPcsSectionBuilder: hourPcsSectionBuilder,
        headerActionBuilder: headerActionBuilder,
        initiallyCollapsed: startCollapsed,
        accentColor: accentColor,
      );
    },
  );
}

class _CollapsibleHourlyCard<T> extends StatefulWidget {
  const _CollapsibleHourlyCard({
    required this.group,
    required this.icon,
    required this.summaryTextBuilder,
    required this.tileBuilder,
    this.categoryKeyBuilder,
    this.categoryOrder,
    this.categoryHeaderBuilder,
    this.subGroupKeyBuilder,
    this.subGroupHeaderBuilder,
    this.hourPcsSectionBuilder,
    this.headerActionBuilder,
    this.initiallyCollapsed = false,
    this.accentColor,
  });

  final _HourlyTimelineGroup<T> group;
  final IconData icon;
  final String Function(List<T> items) summaryTextBuilder;
  final Widget Function(T item) tileBuilder;
  final String Function(T item)? categoryKeyBuilder;
  final List<String>? categoryOrder;
  final Widget Function(String categoryKey, int count)? categoryHeaderBuilder;
  final String Function(T item)? subGroupKeyBuilder;
  final Widget Function(String subGroupKey)? subGroupHeaderBuilder;
  final Widget Function(String label)? hourPcsSectionBuilder;
  final Widget? Function(String label)? headerActionBuilder;
  final bool initiallyCollapsed;
  final Color? accentColor;

  @override
  State<_CollapsibleHourlyCard<T>> createState() =>
      _CollapsibleHourlyCardState<T>();
}

class _CollapsibleHourlyCardState<T> extends State<_CollapsibleHourlyCard<T>> {
  late bool _collapsed;

  @override
  void initState() {
    super.initState();
    _collapsed = widget.initiallyCollapsed;
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final hasItems = group.items.isNotEmpty;
    final statusColor =
        widget.accentColor ??
        (hasItems ? _kInjectOutput : const Color(0xFF94A3B8));
    final summary =
        widget.group.summaryText ?? widget.summaryTextBuilder(group.items);

    final borderColor = widget.accentColor != null
        ? widget.accentColor!.withValues(alpha: 0.30)
        : (hasItems ? const Color(0xFFD9E3E7) : const Color(0xFFE2E8F0));
    final bgColor = widget.accentColor != null
        ? widget.accentColor!.withValues(alpha: 0.04)
        : Colors.white.withValues(alpha: 0.78);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Header (always visible, tappable) ──────────────────
          InkWell(
            onTap: () => setState(() => _collapsed = !_collapsed),
            borderRadius: _collapsed
                ? BorderRadius.circular(12)
                : const BorderRadius.vertical(top: Radius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, size: 13, color: statusColor),
                        const SizedBox(width: 6),
                        Text(
                          group.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        summary,
                        textAlign: TextAlign.left,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (widget.headerActionBuilder != null)
                    widget.headerActionBuilder!(group.label) ??
                        const SizedBox.shrink(),
                  if (hasItems || widget.hourPcsSectionBuilder != null) ...[
                    const SizedBox(width: 4),
                    Icon(
                      _collapsed
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_up_rounded,
                      size: 18,
                      color: statusColor.withValues(alpha: 0.7),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // ── Collapsible body ────────────────────────────────────
          if (!_collapsed) ...[
            const Divider(height: 1, color: Color(0xFFEEF2F5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasItems) ...[
                    if (widget.categoryKeyBuilder != null)
                      _buildCategorised(group.items)
                    else
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children:
                            group.items
                                .map(widget.tileBuilder)
                                .expand((w) => [w, const SizedBox(height: 4)])
                                .toList()
                              ..removeLast(),
                      ),
                  ],
                  if (widget.hourPcsSectionBuilder != null) ...[
                    if (hasItems) ...[
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: Color(0xFFEEF2F5)),
                      const SizedBox(height: 8),
                    ],
                    widget.hourPcsSectionBuilder!(group.label),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorised(List<T> items) {
    final keyBuilder = widget.categoryKeyBuilder!;
    final order = <String>[];
    final catMap = <String, List<T>>{};
    for (final item in items) {
      final key = keyBuilder(item);
      if (!catMap.containsKey(key)) {
        order.add(key);
        catMap[key] = [];
      }
      catMap[key]!.add(item);
    }
    final catOrder = widget.categoryOrder;
    if (catOrder != null) {
      order.sort((a, b) {
        final ai = catOrder.indexOf(a);
        final bi = catOrder.indexOf(b);
        return (ai == -1 ? 999 : ai).compareTo(bi == -1 ? 999 : bi);
      });
    }
    final widgets = <Widget>[];
    for (var ci = 0; ci < order.length; ci++) {
      final cat = order[ci];
      final catItems = catMap[cat]!;
      if (widget.categoryHeaderBuilder != null) {
        widgets.add(widget.categoryHeaderBuilder!(cat, catItems.length));
        widgets.add(const SizedBox(height: 4));
      }
      // Sub-group by namaJenis if builder provided
      final sgKeyBuilder = widget.subGroupKeyBuilder;
      if (sgKeyBuilder != null) {
        final sgOrder = <String>[];
        final sgMap = <String, List<T>>{};
        for (final item in catItems) {
          final key = sgKeyBuilder(item);
          if (!sgMap.containsKey(key)) {
            sgOrder.add(key);
            sgMap[key] = [];
          }
          sgMap[key]!.add(item);
        }
        for (var si = 0; si < sgOrder.length; si++) {
          final sg = sgOrder[si];
          final sgItems = sgMap[sg]!;
          if (widget.subGroupHeaderBuilder != null && sg.isNotEmpty) {
            widgets.add(widget.subGroupHeaderBuilder!(sg));
            widgets.add(const SizedBox(height: 4));
          }
          widgets.add(
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: sgItems
                  .map(
                    (item) =>
                        SizedBox(width: 110, child: widget.tileBuilder(item)),
                  )
                  .toList(),
            ),
          );
          if (si < sgOrder.length - 1) widgets.add(const SizedBox(height: 8));
        }
      } else {
        for (var j = 0; j < catItems.length; j++) {
          widgets.add(widget.tileBuilder(catItems[j]));
          if (j < catItems.length - 1) widgets.add(const SizedBox(height: 4));
        }
      }
      if (ci < order.length - 1) widgets.add(const SizedBox(height: 8));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }
}

class _HourlyTimelineGroup<T> {
  const _HourlyTimelineGroup({
    required this.label,
    required this.items,
    this.summaryText,
  });

  final String label;
  final List<T> items;
  final String? summaryText;
}

// ── Printable label entry ─────────────────────────────────────────────────────

class _PrintableLabelEntry {
  const _PrintableLabelEntry({
    required this.code,
    required this.namaJenis,
    required this.category,
    required this.pdfUrl,
    required this.feature,
    required this.markAsPrinted,
    this.pcs,
    this.berat,
    this.hasBeenPrinted = 0,
  });
  final String code;
  final String namaJenis;
  final String category;
  final String pdfUrl;
  final String feature;
  final Future<int?> Function() markAsPrinted;
  final int? pcs;
  final double? berat;
  final int hasBeenPrinted;
}

// ── Bucket label entry ────────────────────────────────────────────────────────

class _BucketLabelEntry {
  const _BucketLabelEntry({required this.category, required this.code});
  final String category;
  final String code;
}

// ── Hourly bucket state ────────────────────────────────────────────────────────

enum _HourlyBucketStatus { locked, available, submitted, expired }

class _HourlyBucketData {
  const _HourlyBucketData({
    required this.status,
    required this.carryOverIn,
    required this.pcsInput,
    required this.labelsCreated,
    required this.carryOverOut,
    this.isOverdue = false,
    this.windowOpensAt,
    this.windowClosesAt,
    this.berat,
    this.cycleTime,
    this.counter,
    this.keterangan,
    this.isDowntime = false,
    this.carryOverInByJenis = const {},
    this.pcsInputByJenis = const {},
    this.carryOverOutByJenis = const {},
    this.labelsFwip = const [],
    this.labelsBarangJadi = const [],
    this.labelsBonggolan = const [],
    this.labelsReject = const [],
  });

  final _HourlyBucketStatus status;
  // true when bucket is the last incomplete bucket and current time has passed hourEnd
  final bool isOverdue;
  // Waktu window input bucket ini terbuka — hanya diisi saat status masih
  // locked (dipakai untuk countdown "terbuka dalam ...").
  final DateTime? windowOpensAt;
  // Waktu window input bucket ini tertutup — hanya diisi saat status
  // available & bukan bucket terakhir (dipakai untuk countdown
  // "tertutup dalam ...").
  final DateTime? windowClosesAt;
  final int carryOverIn;
  final int pcsInput;
  final int labelsCreated;
  final int carryOverOut;
  final double? berat;
  final double? cycleTime;
  final int? counter;
  final String? keterangan;
  // true = batch ini menandai mesin berhenti (tanpa produksi), bukan input pcs normal.
  final bool isDowntime;
  final Map<int, int> carryOverInByJenis;
  final Map<int, int> pcsInputByJenis;
  final Map<int, int> carryOverOutByJenis;
  final List<InjectBatchLabelItem> labelsFwip;
  final List<InjectBatchLabelItem> labelsBarangJadi;
  final List<InjectBatchLabelItem> labelsBonggolan;
  final List<InjectBatchLabelItem> labelsReject;
}

class _JenisSubmitItem {
  const _JenisSubmitItem({
    required this.jenis,
    required this.pcs,
    required this.carryOverIn,
  });
  final InjectOutputJenis jenis;
  final int pcs;
  final int carryOverIn;
}

// ── Hourly Pcs Section ────────────────────────────────────────────────────────

class _HourlyPcsSection extends StatefulWidget {
  const _HourlyPcsSection({
    required this.data,
    required this.headerOutputs,
    required this.onSubmit,
    this.pplByJenis = const {},
    this.initialPplByJenis = const {},
    this.consumedInitialJenis = const {},
    this.isLastBucket = false,
    this.sisaInputOpen = false,
    this.sisaLabelsBuilder,
    this.onPrint,
    this.counterCurrent,
    this.standarBerat,
    this.standarCycleTime,
  });

  final _HourlyBucketData data;
  final List<InjectOutputJenis> headerOutputs;
  final Map<int, int> pplByJenis;

  /// Target pcs untuk label pertama (defisit dari sesi sebelumnya di
  /// mesin+jenis yang sama), null/tidak ada entry = pakai [pplByJenis].
  final Map<int, int> initialPplByJenis;

  /// idJenis yang target awalnya sudah terpakai di sesi ini.
  final Set<int> consumedInitialJenis;
  final bool isLastBucket;

  /// Sudah masuk rentang [_kSisaPanelLeadTime] sebelum window bucket terakhir
  /// dibuka. Dipakai supaya seksi "Sisa Akhir Shift" tetap bisa diisi di dalam
  /// bucket terakhir walau bucket itu masih berstatus `locked`.
  final bool sisaInputOpen;

  /// Builder untuk seksi label "Sisa Akhir Shift" (bonggolan & reject).
  /// Kalau null, bucket pakai editor inline bawaan. Dipasang supaya label
  /// sisa bisa dikelola bebas (tambah/hapus) seperti tab Output.
  final Widget Function(Color accent)? sisaLabelsBuilder;

  final void Function(BuildContext ctx)? onPrint;
  final int? counterCurrent;
  final double? standarBerat;
  final double? standarCycleTime;
  final Future<void> Function(
    List<_JenisSubmitItem> jenisItems,
    double? berat,
    double? cycleTime,
    int? counter,
    SisaJenisDraft? sisa,
    String? keterangan,
    bool isDowntime,
  )
  onSubmit;

  @override
  State<_HourlyPcsSection> createState() => _HourlyPcsSectionState();
}

class _HourlyPcsSectionState extends State<_HourlyPcsSection> {
  final Map<int, TextEditingController> _jenisCtrl = {};
  final _beratCtrl = TextEditingController();
  final _cycleCtrl = TextEditingController();
  final _keteranganCtrl = TextEditingController();

  /// Sisa akhir shift — bisa banyak jenis bonggolan & reject.
  final SisaJenisDraft _sisa = SisaJenisDraft();

  int? _counterValue;
  bool _isSubmitting = false;
  bool _beratError = false;
  bool _cycleError = false;
  bool _counterError = false;
  bool _isDowntime = false;
  bool _keteranganError = false;

  @override
  void initState() {
    super.initState();
    _syncJenisControllers(widget.headerOutputs);
  }

  @override
  void didUpdateWidget(_HourlyPcsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncJenisControllers(widget.headerOutputs);
  }

  void _syncJenisControllers(List<InjectOutputJenis> outputs) {
    for (final jenis in outputs) {
      if (!_jenisCtrl.containsKey(jenis.idJenis)) {
        final ctrl = TextEditingController();
        ctrl.addListener(() {
          if (mounted) setState(() {});
        });
        _jenisCtrl[jenis.idJenis] = ctrl;
      }
    }
  }

  int _carryInForJenis(int idJenis) {
    final byJenis = widget.data.carryOverInByJenis;
    if (byJenis.containsKey(idJenis)) return byJenis[idJenis]!;
    if (widget.headerOutputs.length == 1) return widget.data.carryOverIn;
    if (byJenis.isEmpty && widget.data.carryOverIn > 0) {
      // Map per-jenis kosong sementara masih ada carry-in flat — bucket ini
      // belum pernah di-restore lengkap. Menampilkan total flat di jenis
      // pertama daripada 0 supaya carry-over tidak hilang diam-diam.
      debugPrint(
        '[inject] carryOverInByJenis kosong untuk idJenis=$idJenis, '
        'carryOverIn=${widget.data.carryOverIn} — dipakai pada jenis pertama.',
      );
      final first = widget.headerOutputs.isEmpty
          ? null
          : widget.headerOutputs.first.idJenis;
      return first == idJenis ? widget.data.carryOverIn : 0;
    }
    return 0;
  }

  @override
  void dispose() {
    for (final ctrl in _jenisCtrl.values) ctrl.dispose();
    _beratCtrl.dispose();
    _cycleCtrl.dispose();
    _sisa.dispose();
    _keteranganCtrl.dispose();
    super.dispose();
  }

  void _showValidationError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.orange.shade700,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handleSubmitDowntime() async {
    final keterangan = _keteranganCtrl.text.trim();
    if (keterangan.isEmpty) {
      setState(() => _keteranganError = true);
      _showValidationError('Keterangan wajib diisi untuk downtime');
      return;
    }
    setState(() {
      _keteranganError = false;
      _isSubmitting = true;
    });
    try {
      await widget.onSubmit(const [], null, null, null, null, keterangan, true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSubmit() async {
    if (_isDowntime) return _handleSubmitDowntime();
    if (widget.headerOutputs.isEmpty) return;

    final jenisItems = <_JenisSubmitItem>[];
    for (final jenis in widget.headerOutputs) {
      final pcs =
          int.tryParse(_jenisCtrl[jenis.idJenis]?.text.trim() ?? '') ?? 0;
      if (pcs < 0) return;
      jenisItems.add(
        _JenisSubmitItem(
          jenis: jenis,
          pcs: pcs,
          carryOverIn: _carryInForJenis(jenis.idJenis),
        ),
      );
    }

    final berat = double.tryParse(_beratCtrl.text.replaceAll(',', '.'));
    final cycleTime = double.tryParse(_cycleCtrl.text.replaceAll(',', '.'));
    final counter = _counterValue;

    final hasBeratErr = berat == null;
    final hasCycleErr = cycleTime == null;
    final hasCounterErr = counter == null;

    if (hasBeratErr || hasCycleErr || hasCounterErr) {
      setState(() {
        _beratError = hasBeratErr;
        _cycleError = hasCycleErr;
        _counterError = hasCounterErr;
      });
      if (hasBeratErr) {
        _showValidationError('Berat harus diisi');
      } else if (hasCycleErr) {
        _showValidationError('Cycle Time harus diisi');
      } else {
        _showValidationError('Counter harus dipilih');
      }
      return;
    }

    setState(() {
      _beratError = false;
      _cycleError = false;
      _counterError = false;
    });

    // ── Counter odometer validation (must be >= counterCurrent) ──
    final minCounter = widget.counterCurrent;
    if (minCounter != null && counter < minCounter) {
      setState(() => _counterError = true);
      _showValidationError(
        'Counter tidak boleh kurang dari $minCounter (odometer saat ini)',
      );
      return;
    }

    // ── Standar warning (berat & cycle time) ────────────────────
    final standarBerat = widget.standarBerat;
    final standarCycle = widget.standarCycleTime;
    final beratWarning = standarBerat != null && berat != standarBerat;
    final cycleWarning = standarCycle != null && cycleTime != standarCycle;
    if (beratWarning || cycleWarning) {
      final lines = <String>[];
      if (beratWarning) {
        lines.add('• Berat: $berat gr (standar: $standarBerat gr)');
      }
      if (cycleWarning) {
        lines.add('• Cycle Time: $cycleTime sec (standar: $standarCycle sec)');
      }
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => _StandarWarningDialog(
          beratWarning: beratWarning
              ? (input: berat, standar: standarBerat)
              : null,
          cycleWarning: cycleWarning
              ? (input: cycleTime, standar: standarCycle)
              : null,
        ),
      );
      if (!mounted || proceed != true) return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.onSubmit(
        jenisItems,
        berat,
        cycleTime,
        counter,
        widget.isLastBucket ? _sisa : null,
        null,
        false,
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (widget.data.status) {
      case _HourlyBucketStatus.locked:
        return _buildLocked();
      case _HourlyBucketStatus.available:
        return _buildAvailable();
      case _HourlyBucketStatus.submitted:
        return _buildSubmitted();
      case _HourlyBucketStatus.expired:
        return _buildExpired();
    }
  }

  Widget _readonlyChip({
    required String label,
    required String value,
    required IconData icon,
    required Color accent,
    String? tooltipTitle,
    String? tooltipBody,
  }) {
    final tooltip = tooltipTitle != null || tooltipBody != null;
    final chipBody = Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: accent.withValues(alpha: 0.20)),
      ),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Icon(icon, size: 11, color: accent),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
    final labelRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
              height: 1.2,
            ),
          ),
        ),
        if (tooltip) ...[
          const SizedBox(width: 3),
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 12,
              color: accent.withValues(alpha: 0.7),
            ),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tooltip)
          Tooltip(
            richMessage: TextSpan(
              children: [
                if (tooltipTitle != null)
                  TextSpan(
                    text: '$tooltipTitle\n',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309),
                    ),
                  ),
                if (tooltipBody != null)
                  TextSpan(
                    text: tooltipBody,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w400,
                      color: Colors.black,
                    ),
                  ),
              ],
            ),
            triggerMode: TooltipTriggerMode.tap,
            showDuration: const Duration(seconds: 6),
            preferBelow: true,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: labelRow,
          )
        else
          labelRow,
        const SizedBox(height: 3),
        chipBody,
      ],
    );
  }

  Widget _buildExpired() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF2F2),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFFCA5A5)),
    ),
    child: Row(
      children: [
        Icon(Icons.cancel_outlined, size: 14, color: Colors.red.shade400),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Jam ini sudah lewat dan tidak diinput',
            style: TextStyle(fontSize: 11, color: Colors.red.shade600),
          ),
        ),
      ],
    ),
  );

  Widget _buildLocked() {
    final opensAt = widget.data.windowOpensAt;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline, size: 14, color: Colors.grey.shade400),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Belum waktunya input untuk jam ini',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ),
            ],
          ),
          if (opensAt != null) ...[
            const SizedBox(height: 6),
            _WindowCountdown(
              targetTime: opensAt,
              label: 'Terbuka dalam',
              icon: Icons.hourglass_bottom_rounded,
              color: const Color(0xFF64748B),
            ),
          ],
          // Bucket terakhir tetap bisa diisi label sisa 2 jam sebelum window-nya
          // buka — form input pcs-nya yang masih terkunci, bukan label sisa.
          if (widget.sisaInputOpen && widget.sisaLabelsBuilder != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                opensAt != null && !DateTime.now().isBefore(opensAt)
                    ? 'Label sisa — sudah masuk bucket terakhir'
                    : 'Label sisa bisa diisi 2 jam sebelum bucket terakhir dibuka',
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
            widget.sisaLabelsBuilder!(_kInjectOutput),
          ],
        ],
      ),
    );
  }

  // ── Aksi downtime jarang dipakai, jadi ditempatkan sebagai ikon di header.
  static const _kDowntimeColor = Color(0xFFB45309);

  Widget _buildDowntimeAction() {
    final active = _isDowntime;
    final label = active ? 'Batalkan downtime' : 'Catat downtime produksi';

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        toggled: active,
        label: label,
        child: SizedBox(
          height: 30,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _isDowntime = !active),
            style: OutlinedButton.styleFrom(
              backgroundColor: active
                  ? _kDowntimeColor.withValues(alpha: 0.12)
                  : Colors.white.withValues(alpha: 0.75),
              foregroundColor: active ? _kDowntimeColor : Colors.grey.shade600,
              side: BorderSide(
                color: active
                    ? _kDowntimeColor.withValues(alpha: 0.50)
                    : const Color(0xFFE2E8F0),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: Icon(
              active ? Icons.undo_rounded : Icons.playlist_remove_rounded,
              size: 15,
            ),
            label: Text(active ? 'Batalkan' : 'Downtime'),
          ),
        ),
      ),
    );
  }

  Widget _buildAvailable() {
    final isOverdue = widget.data.isOverdue;
    final accent = isOverdue ? const Color(0xFFB45309) : _kInjectPrimary;
    const mutedColor = Color(0xFF9CA3AF);
    final outputs = widget.headerOutputs;
    final multiJenis = outputs.length > 1;

    // Build one input row per jenis
    Widget buildJenisRow(InjectOutputJenis jenis, {bool showLabel = false}) {
      final ctrl = _jenisCtrl[jenis.idJenis] ?? TextEditingController();
      final carryIn = _carryInForJenis(jenis.idJenis);
      final pcsTyped = int.tryParse(ctrl.text.trim()) ?? 0;
      final ppl = (widget.pplByJenis[jenis.idJenis] ?? 100).clamp(1, 999999);
      final alreadyConsumedInitial = widget.consumedInitialJenis.contains(
        jenis.idJenis,
      );
      final initialPpl = alreadyConsumedInitial
          ? null
          : widget.initialPplByJenis[jenis.idJenis];
      // Target label pertama sesi ini (defisit sisa sesi sebelumnya) selama
      // belum terpakai; setelah itu tampilkan target standar seperti biasa.
      final isInitialTargetActive = initialPpl != null;
      final displayTarget = initialPpl ?? ppl;
      final totalPcs = carryIn + pcsTyped;
      final carryOut = widget.isLastBucket
          ? 0
          : _splitIntoLabels(
              totalPcs: totalPcs,
              standardPpl: ppl,
              initialPpl: initialPpl,
              alreadyConsumedInitial: alreadyConsumedInitial,
            ).carryOverOut;

      // ── Rincian live: berapa pcs masuk ke target awal vs siklus standar ──
      int? stepInitialFilled;
      int? stepInitialTarget;
      var stepInitialDone = false;
      var remainingForStandard = totalPcs;
      if (isInitialTargetActive) {
        stepInitialTarget = initialPpl;
        stepInitialFilled = totalPcs < initialPpl ? totalPcs : initialPpl;
        stepInitialDone = totalPcs >= initialPpl;
        remainingForStandard = stepInitialDone ? totalPcs - initialPpl : 0;
      }
      final standardCycleActive = !isInitialTargetActive || stepInitialDone;
      var standardFullLabels = 0;
      var standardCarryOut = 0;
      if (standardCycleActive) {
        if (widget.isLastBucket) {
          standardFullLabels =
              (remainingForStandard ~/ ppl) +
              (remainingForStandard % ppl > 0 ? 1 : 0);
        } else {
          standardFullLabels = remainingForStandard ~/ ppl;
          standardCarryOut = remainingForStandard % ppl;
        }
      }

      Widget breakdownRow({
        required IconData icon,
        required String text,
        required Color color,
      }) {
        return Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 11, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      const amber = Color(0xFFB45309);
      const green = Color(0xFF15803D);
      const grey = Color(0xFF6B7280);

      final breakdownBox = Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Rincian $totalPcs pcs (carry $carryIn + input $pcsTyped)',
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: Color(0xFF374151),
              ),
            ),
            if (isInitialTargetActive)
              breakdownRow(
                icon: stepInitialDone
                    ? Icons.check_circle
                    : Icons.hourglass_bottom_rounded,
                color: stepInitialDone ? green : amber,
                text: stepInitialDone
                    ? 'Target Awal: $stepInitialFilled/$stepInitialTarget pcs — selesai (1 label)'
                    : 'Target Awal: $stepInitialFilled/$stepInitialTarget pcs — kurang ${stepInitialTarget! - stepInitialFilled!} pcs lagi',
              ),
            if (standardCycleActive)
              breakdownRow(
                icon: Icons.label_outline_rounded,
                color: standardFullLabels > 0 ? green : grey,
                text: widget.isLastBucket
                    ? (standardFullLabels > 0
                          ? '$standardFullLabels label (bucket terakhir, /$ppl pcs)'
                          : 'Belum ada pcs untuk dilabeli di bucket terakhir')
                    : (standardFullLabels > 0
                          ? 'Siklus Standar: $standardFullLabels label (/$ppl pcs)'
                                '${standardCarryOut > 0 ? ' + carry $standardCarryOut/$ppl pcs' : ''}'
                          : 'Siklus Standar: $standardCarryOut/$ppl pcs (belum genap 1 label)'),
              )
            else
              breakdownRow(
                icon: Icons.info_outline_rounded,
                color: grey,
                text:
                    'Belum masuk siklus standar — selesaikan target awal dulu',
              ),
          ],
        ),
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showLabel) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                jenis.namaJenis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _readonlyChip(
                  label: 'Carry Over Sebelumnya',
                  value: '$carryIn / $displayTarget pcs',
                  icon: isInitialTargetActive
                      ? Icons.bolt_rounded
                      : Icons.arrow_forward,
                  accent: isInitialTargetActive
                      ? const Color(0xFFB45309)
                      : accent,
                  tooltipTitle: isInitialTargetActive
                      ? 'Sisa Label Sesi Lalu'
                      : null,
                  tooltipBody: isInitialTargetActive
                      ? 'Target label ini $displayTarget pcs (bukan $ppl pcs seperti biasa) — untuk menutup sisa label dari sesi sebelumnya. Setelah ini, target kembali ke $ppl pcs/label.'
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Jumlah Item Bagus (pcs)',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 36,
                      child: TextField(
                        controller: ctrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Masukkan pcs...',
                          hintStyle: const TextStyle(
                            fontSize: 11,
                            color: mutedColor,
                            fontWeight: FontWeight.w400,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: accent.withValues(alpha: 0.35),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: accent.withValues(alpha: 0.35),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(color: accent, width: 1.5),
                          ),
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _readonlyChip(
                  label: 'Carry Over Sesudah',
                  value: '$carryOut pcs',
                  icon: Icons.arrow_forward,
                  accent: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          breakdownBox,
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: isOverdue ? const Color(0xFFFFFBEB) : const Color(0xFFF0F7FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: accent.withValues(alpha: 0.30),
          width: isOverdue ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.precision_manufacturing_outlined,
                size: 13,
                color: accent,
              ),
              const SizedBox(width: 5),
              Text(
                'Input Batch Produksi',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
              const Spacer(),
              _buildDowntimeAction(),
            ],
          ),
          if (widget.data.windowClosesAt != null) ...[
            const SizedBox(height: 6),
            _WindowCountdown(
              targetTime: widget.data.windowClosesAt!,
              label: 'Waktu input tertutup dalam',
              icon: Icons.timer_outlined,
              color: const Color(0xFFB45309),
            ),
          ],
          if (!_isDowntime) ...[
            const SizedBox(height: 8),
            // ── Per-jenis input rows ──
            for (int i = 0; i < outputs.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              buildJenisRow(outputs[i], showLabel: multiJenis),
            ],
            // ── Sisa Akhir Shift (bucket terakhir only) ──────────────────
            // Label bonggolan/reject dikelola terpisah lewat tab Output,
            // jadi di form bucket hanya ada penunjuk + aksi tambah/hapus.
            if (widget.isLastBucket) ...[
              const SizedBox(height: 10),
              if (widget.sisaLabelsBuilder != null)
                widget.sisaLabelsBuilder!(accent)
              else
                SisaJenisEditor(draft: _sisa, accent: accent),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _qcField(
                    label: 'Berat (gr)',
                    ctrl: _beratCtrl,
                    hint: '0.0',
                    decimal: true,
                    isError: _beratError,
                    onChanged: () {
                      if (_beratError) setState(() => _beratError = false);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _qcField(
                    label: 'Cycle Time (sec)',
                    ctrl: _cycleCtrl,
                    hint: '0.0',
                    decimal: true,
                    isError: _cycleError,
                    onChanged: () {
                      if (_cycleError) setState(() => _cycleError = false);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: _buildCounterField()),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Keterangan (wajib)',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: _keteranganError
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 3),
                TextField(
                  controller: _keteranganCtrl,
                  maxLength: 500,
                  maxLines: 2,
                  minLines: 1,
                  autofocus: true,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                  onChanged: (_) {
                    if (_keteranganError) {
                      setState(() => _keteranganError = false);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Alasan mesin berhenti, mis. listrik padam...',
                    hintStyle: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF9CA3AF),
                    ),
                    isDense: true,
                    counterStyle: const TextStyle(fontSize: 9),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(
                        color: _keteranganError
                            ? const Color(0xFFDC2626)
                            : accent.withValues(alpha: 0.35),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(
                        color: _keteranganError
                            ? const Color(0xFFDC2626)
                            : accent.withValues(alpha: 0.35),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(
                        color: _keteranganError
                            ? const Color(0xFFDC2626)
                            : accent,
                        width: 1.5,
                      ),
                    ),
                    filled: true,
                    fillColor: _keteranganError
                        ? const Color(0xFFFEF2F2)
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          // ── Step 3/4: Simpan ──────────────────────────────────────
          SizedBox(
            width: double.infinity,
            height: 36,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _isDowntime ? const Color(0xFFB45309) : accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
                elevation: 0,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: _isSubmitting ? null : _handleSubmit,
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      _isDowntime
                          ? Icons.power_settings_new_rounded
                          : Icons.check_rounded,
                      size: 16,
                    ),
              label: Text(
                _isSubmitting
                    ? 'Menyimpan...'
                    : (_isDowntime ? 'Simpan Downtime' : 'Simpan'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCounterField() {
    const accent = _kInjectPrimary;
    const errorColor = Color(0xFFDC2626);
    final hasValue = _counterValue != null;
    final minCounter = widget.counterCurrent;
    final borderColor = _counterError
        ? errorColor
        : hasValue
        ? accent
        : accent.withValues(alpha: 0.30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          minCounter != null ? 'Counter · min $minCounter' : 'Counter',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: _counterError ? errorColor : const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 3),
        GestureDetector(
          onTap: () async {
            final picked = await showDialog<int>(
              context: context,
              builder: (_) => CounterPickerDialog(
                initialValue: _counterValue ?? (minCounter ?? 0),
                minValue: minCounter,
              ),
            );
            if (picked != null && mounted) {
              setState(() {
                _counterValue = picked;
                _counterError = false;
              });
            }
          },
          child: Container(
            height: 30,
            decoration: BoxDecoration(
              color: _counterError ? const Color(0xFFFEF2F2) : Colors.white,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: borderColor,
                width: (_counterError || hasValue) ? 1.5 : 1.0,
              ),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (hasValue)
                  Text(
                    '$_counterValue',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  )
                else
                  Text(
                    _counterError ? 'Wajib dipilih' : 'Pilih',
                    style: TextStyle(
                      fontSize: 11,
                      color: _counterError ? errorColor : Colors.grey.shade400,
                    ),
                  ),
                const SizedBox(width: 4),
                Icon(
                  Icons.expand_more,
                  size: 14,
                  color: _counterError
                      ? errorColor
                      : hasValue
                      ? accent
                      : Colors.grey.shade400,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _qcField({
    required String label,
    required TextEditingController ctrl,
    required String hint,
    required bool decimal,
    bool enabled = true,
    bool isError = false,
    VoidCallback? onChanged,
  }) {
    const accent = _kInjectPrimary;
    const errorColor = Color(0xFFDC2626);
    const mutedColor = Color(0xFF9CA3AF);
    final borderColor = isError
        ? errorColor
        : enabled
        ? accent.withValues(alpha: 0.30)
        : accent.withValues(alpha: 0.20);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isError
                ? errorColor
                : enabled
                ? const Color(0xFF374151)
                : const Color(0xFF9CA3AF),
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          height: 30,
          child: TextField(
            controller: ctrl,
            enabled: enabled,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            onChanged: onChanged != null ? (_) => onChanged() : null,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: mutedColor, fontSize: 11),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 0,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(5),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(5),
                borderSide: BorderSide(
                  color: borderColor,
                  width: isError ? 1.5 : 1.0,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(5),
                borderSide: BorderSide(
                  color: isError ? errorColor : accent,
                  width: 1.5,
                ),
              ),
              filled: true,
              fillColor: isError
                  ? const Color(0xFFFEF2F2)
                  : enabled
                  ? Colors.white
                  : const Color(0xFFF3F4F6),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubmittedDowntime() {
    final data = widget.data;
    const amber = Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: amber.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.power_settings_new_rounded,
                size: 13,
                color: amber,
              ),
              const SizedBox(width: 5),
              const Text(
                'Downtime — Mesin Berhenti',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: amber,
                ),
              ),
            ],
          ),
          if ((data.keterangan ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              data.keterangan!.trim(),
              style: const TextStyle(fontSize: 11, color: Color(0xFF374151)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSubmitted() {
    final data = widget.data;
    if (data.isDowntime) return _buildSubmittedDowntime();
    final hasLabels = data.labelsCreated > 0;
    const greenAccent = Color(0xFF15803D);
    final outputs = widget.headerOutputs;
    final multiJenis = outputs.length > 1;

    final emptyByJenis = data.carryOverInByJenis.isEmpty;
    final firstJenisId = outputs.isEmpty ? -1 : outputs.first.idJenis;
    Widget buildJenisRowDisabled(InjectOutputJenis jenis) {
      final carryIn = data.carryOverInByJenis.containsKey(jenis.idJenis)
          ? data.carryOverInByJenis[jenis.idJenis]!
          : (outputs.length == 1
                ? data.carryOverIn
                : (emptyByJenis && jenis.idJenis == firstJenisId
                      ? data.carryOverIn
                      : 0));
      final pcsIn = data.pcsInputByJenis.containsKey(jenis.idJenis)
          ? data.pcsInputByJenis[jenis.idJenis]!
          : (outputs.length == 1
                ? data.pcsInput
                : (data.pcsInputByJenis.isEmpty && jenis.idJenis == firstJenisId
                      ? data.pcsInput
                      : 0));
      final carryOut = data.carryOverOutByJenis.containsKey(jenis.idJenis)
          ? data.carryOverOutByJenis[jenis.idJenis]!
          : (outputs.length == 1
                ? data.carryOverOut
                : (data.carryOverOutByJenis.isEmpty &&
                          jenis.idJenis == firstJenisId
                      ? data.carryOverOut
                      : 0));
      // Bucket yang tidak mengonsumsi pcs (tidak ada input dan tidak ada label
      // tercipta) meneruskan carry-in apa adanya — sama dengan aturan rantai
      // di `_recomputeBucketStatuses`, supaya angka yang tampil di bucket ini
      // tidak berbeda dari carry-in bucket berikutnya.
      final carryOutShown =
          data.pcsInput == 0 && data.labelsCreated == 0 && carryIn > 0
          ? carryIn
          : carryOut;
      final ppl = (widget.pplByJenis[jenis.idJenis] ?? 100).clamp(1, 999999);
      // Samakan dengan bucket available: kalau target awal jenis ini belum
      // pernah terpakai (masih pending), tampilkan denominatornya, bukan
      // langsung pcsPerLabel standar — supaya konsisten dengan yang benar-benar
      // dipakai saat bucket ini disubmit.
      final alreadyConsumedInitial = widget.consumedInitialJenis.contains(
        jenis.idJenis,
      );
      final initialPpl = alreadyConsumedInitial
          ? null
          : widget.initialPplByJenis[jenis.idJenis];
      final displayTarget = initialPpl ?? ppl;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (multiJenis) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: greenAccent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                jenis.namaJenis,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: greenAccent,
                ),
              ),
            ),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Carry Over Sebelumnya
              Expanded(
                child: _readonlyChip(
                  label: 'Carry Over Sebelumnya',
                  value: '$carryIn / $displayTarget pcs',
                  icon: Icons.arrow_forward,
                  accent: greenAccent,
                ),
              ),
              const SizedBox(width: 8),
              // Jumlah Item Bagus — disabled TextField
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Jumlah Item Bagus (pcs)',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 36,
                      child: TextField(
                        controller: TextEditingController(text: '$pcsIn'),
                        enabled: false,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF374151),
                        ),
                        decoration: InputDecoration(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 0,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: greenAccent.withValues(alpha: 0.25),
                            ),
                          ),
                          disabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: greenAccent.withValues(alpha: 0.25),
                            ),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF0FDF4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Carry Over Sesudah
              Expanded(
                child: _readonlyChip(
                  label: 'Carry Over Sesudah',
                  value: '$carryOutShown pcs',
                  icon: Icons.arrow_forward,
                  accent: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: hasLabels ? const Color(0xFFF0FDF4) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasLabels ? const Color(0xFFBBF7D0) : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header status
          Row(
            children: [
              Icon(
                hasLabels ? Icons.check_circle_outline : Icons.save_outlined,
                size: 13,
                color: hasLabels ? greenAccent : Colors.grey.shade500,
              ),
              const SizedBox(width: 5),
              Text(
                'Pcs Tersimpan',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: hasLabels ? greenAccent : Colors.grey.shade600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Per-jenis rows (disabled form)
          for (int i = 0; i < outputs.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            buildJenisRowDisabled(outputs[i]),
          ],
          // Sisa Akhir Shift — daftar label bonggolan/reject. Builder aktif baik
          // sebelum maupun sesudah bucket terakhir dibuka (dan setelah
          // produksi terkunci tombol tambah/hapus dimatikan di dalam builder,
          // tapi daftarnya tetap tampil).
          if (widget.isLastBucket &&
              (widget.sisaLabelsBuilder != null ||
                  data.labelsBonggolan.isNotEmpty ||
                  data.labelsReject.isNotEmpty)) ...[
            const SizedBox(height: 10),
            if (widget.sisaLabelsBuilder != null)
              widget.sisaLabelsBuilder!(greenAccent)
            else
              SisaJenisReadOnlyList(
                bonggolan: [
                  for (final c in data.labelsBonggolan)
                    (namaJenis: c.namaJenis, berat: c.berat),
                ],
                reject: [
                  for (final c in data.labelsReject)
                    (namaJenis: c.namaJenis, berat: c.berat),
                ],
              ),
          ],
          const SizedBox(height: 8),
          const Divider(height: 1, color: Color(0xFFD1FAE5)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _qcField(
                  label: 'Berat (gr)',
                  ctrl: TextEditingController(
                    text: data.berat != null
                        ? data.berat!.toStringAsFixed(1)
                        : '',
                  ),
                  hint: '-',
                  decimal: true,
                  enabled: false,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _qcField(
                  label: 'Cycle Time (sec)',
                  ctrl: TextEditingController(
                    text: data.cycleTime != null
                        ? data.cycleTime!.toStringAsFixed(1)
                        : '',
                  ),
                  hint: '-',
                  decimal: true,
                  enabled: false,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(child: _buildCounterDisplay(data.counter)),
            ],
          ),
          if ((data.keterangan ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: greenAccent.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.sticky_note_2_outlined,
                        size: 11,
                        color: greenAccent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Keterangan',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: greenAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.keterangan!.trim(),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF374151),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasLabels && widget.onPrint != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: FilledButton.icon(
                onPressed: () => widget.onPrint!(context),
                style: FilledButton.styleFrom(
                  backgroundColor: greenAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
                icon: const Icon(Icons.print_outlined, size: 15),
                label: Text(
                  'Cetak Label',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCounterDisplay(int? counter) {
    const accent = _kInjectPrimary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Counter',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 3),
        Container(
          height: 30,
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: accent.withValues(alpha: 0.20)),
          ),
          alignment: Alignment.center,
          child: Text(
            counter != null ? '$counter' : '-',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: counter != null ? accent : Colors.grey.shade400,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Window countdown ───────────────────────────────────────────────────────

/// Hitung mundur generik menuju [targetTime] (buka/tutup window input).
/// Rebuild tiap detik dibawa oleh `_statusTimer` di parent — widget ini
/// hanya membaca `DateTime.now()` di tiap build agar HH:MM:SS responsif.
class _WindowCountdown extends StatelessWidget {
  const _WindowCountdown({
    required this.targetTime,
    required this.label,
    required this.icon,
    required this.color,
  });

  final DateTime targetTime;
  final String label;
  final IconData icon;
  final Color color;

  String _formatRemaining(Duration d) {
    final clamped = d.isNegative ? Duration.zero : d;
    final hours = clamped.inHours;
    final minutes = clamped.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = clamped.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final remaining = targetTime.difference(DateTime.now());
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            '$label ${_formatRemaining(remaining)}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _JenisPickerForAutoCreate extends StatelessWidget {
  const _JenisPickerForAutoCreate({
    required this.options,
    required this.labelsCount,
    this.pcsPerLabel = 100,
  });

  final List<InjectOutputJenis> options;
  final int labelsCount;
  final int pcsPerLabel;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: _kInjectOutput.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.label_outline,
                      size: 16,
                      color: _kInjectOutput,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pilih Jenis Label',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                        Text(
                          'Akan dibuat $labelsCount label (${labelsCount * pcsPerLabel} pcs)',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _kInjectBorder),
            ...options.asMap().entries.map((entry) {
              final i = entry.key;
              final o = entry.value;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () => Navigator.of(context).pop(o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _kInjectOutput.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _kInjectOutput,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  o.namaJenis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFF1F2937),
                                  ),
                                ),
                                Text(
                                  '$pcsPerLabel pcs / label',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: Color(0xFF9CA3AF),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (i < options.length - 1)
                    const Divider(
                      height: 1,
                      color: _kInjectBorder,
                      indent: 16,
                      endIndent: 16,
                    ),
                ],
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ── Bucket print dialog ───────────────────────────────────────────────────────

class _BucketPrintDialog extends StatefulWidget {
  const _BucketPrintDialog({
    required this.hourLabel,
    required this.entries,
    required this.onPrint,
  });

  final String hourLabel;
  final List<_PrintableLabelEntry> entries;
  final void Function(List<_PrintableLabelEntry> selected) onPrint;

  @override
  State<_BucketPrintDialog> createState() => _BucketPrintDialogState();
}

class _BucketPrintDialogState extends State<_BucketPrintDialog> {
  late final Set<String> _selected;

  /// Daftar label yang sudah di-de-duplikasi per kode. Dialog ini defensif
  /// karena kalau `entries` berisi kode yang sama dua kali, setiap entri akan
  /// dicetak sebagai halaman terpisah.
  late final List<_PrintableLabelEntry> _entries;

  @override
  void initState() {
    super.initState();
    final seen = <String>{};
    _entries = [
      for (final e in widget.entries)
        if (e.code.trim().isNotEmpty && seen.add(e.code.trim())) e,
    ];
    _selected = _entries.map((e) => e.code).toSet();
  }

  bool get _allSelected => _selected.length == _entries.length;

  void _toggleAll() => setState(() {
    if (_allSelected) {
      _selected.clear();
    } else {
      _selected.addAll(_entries.map((e) => e.code));
    }
  });

  static const _catColors = {
    'Furniture WIP': Color(0xFF0F766E),
    'Barang Jadi': Color(0xFF1D4ED8),
    'Bonggolan': Color(0xFF92400E),
    'Reject': Color(0xFFB91C1C),
  };
  static const _catOrder = [
    'Furniture WIP',
    'Barang Jadi',
    'Bonggolan',
    'Reject',
  ];

  @override
  Widget build(BuildContext context) {
    const accent = _kInjectOutput;

    final grouped = <String, List<_PrintableLabelEntry>>{};
    for (final e in _entries) {
      (grouped[e.category] ??= []).add(e);
    }

    final selectedEntries = _entries
        .where((e) => _selected.contains(e.code))
        .toList();
    final selectedCount = selectedEntries.length;

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ──────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.print_outlined,
                      color: accent,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pilih Label untuk Dicetak',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                        Text(
                          widget.hourLabel,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _toggleAll,
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    child: Text(
                      _allSelected ? 'Batalkan Semua' : 'Pilih Semua',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E6EA)),
            // ── Label list ───────────────────────────────────────────
            Flexible(
              child: ListView(
                padding: const EdgeInsets.all(12),
                shrinkWrap: true,
                children: [
                  for (final cat in _catOrder)
                    if (grouped.containsKey(cat)) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 6),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (_catColors[cat] ?? accent).withValues(
                                  alpha: 0.10,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: _catColors[cat] ?? accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Divider(
                                height: 1,
                                color: (_catColors[cat] ?? accent).withValues(
                                  alpha: 0.15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (final entry in grouped[cat]!) ...[
                        _LabelCheckTile(
                          entry: entry,
                          catColor: _catColors[cat] ?? accent,
                          isSelected: _selected.contains(entry.code),
                          onToggle: () => setState(() {
                            if (_selected.contains(entry.code)) {
                              _selected.remove(entry.code);
                            } else {
                              _selected.add(entry.code);
                            }
                          }),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ],
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E6EA)),
            // ── Print button ─────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: FilledButton.icon(
                onPressed: selectedCount == 0
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        widget.onPrint(selectedEntries);
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade300,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.print, size: 16),
                label: Text(
                  selectedCount == 0
                      ? 'Pilih label dulu'
                      : 'Cetak $selectedCount Label',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabelCheckTile extends StatelessWidget {
  const _LabelCheckTile({
    required this.entry,
    required this.catColor,
    required this.isSelected,
    required this.onToggle,
  });

  final _PrintableLabelEntry entry;
  final Color catColor;
  final bool isSelected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final printed = entry.hasBeenPrinted;
    final printColor = printed > 0
        ? const Color(0xFF15803D)
        : const Color(0xFF9CA3AF);
    final qtyText = entry.pcs != null
        ? '${entry.pcs} pcs'
        : entry.berat != null
        ? '${entry.berat!.toStringAsFixed(1)} kg'
        : '';

    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? catColor.withValues(alpha: 0.06) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? catColor.withValues(alpha: 0.35)
                : const Color(0xFFE5E7EB),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: isSelected ? catColor : Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isSelected ? catColor : const Color(0xFFD1D5DB),
                  width: 1.5,
                ),
              ),
              child: isSelected
                  ? const Icon(Icons.check, size: 12, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.namaJenis.isNotEmpty ? entry.namaJenis : entry.code,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? const Color(0xFF1F2937)
                          : const Color(0xFF4B5563),
                    ),
                  ),
                  if (entry.namaJenis.isNotEmpty)
                    Text(
                      entry.code,
                      style: const TextStyle(
                        fontSize: 9,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                ],
              ),
            ),
            if (qtyText.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                qtyText,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: catColor,
                ),
              ),
            ],
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  printed > 0 ? Icons.print : Icons.print_disabled_outlined,
                  size: 11,
                  color: printColor,
                ),
                const SizedBox(width: 2),
                Text(
                  '${printed}x',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: printColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

// ── Standar Warning Dialog ────────────────────────────────────────────────────

typedef _StandarWarningEntry = ({double? input, double? standar});

class _StandarWarningDialog extends StatelessWidget {
  const _StandarWarningDialog({this.beratWarning, this.cycleWarning});

  final _StandarWarningEntry? beratWarning;
  final _StandarWarningEntry? cycleWarning;

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFEA580C);
    const orangeLight = Color(0xFFFFF7ED);
    const orangeBorder = Color(0xFFFED7AA);

    Widget diffRow({
      required IconData icon,
      required String fieldLabel,
      required double? input,
      required double? standar,
      required String unit,
    }) {
      final diff = (input ?? 0) - (standar ?? 0);
      final isOver = diff > 0;
      final diffColor = isOver
          ? const Color(0xFFDC2626)
          : const Color(0xFF2563EB);
      final diffIcon = isOver
          ? Icons.arrow_upward_rounded
          : Icons.arrow_downward_rounded;
      final diffLabel = isOver
          ? '+${diff.toStringAsFixed(1)}'
          : diff.toStringAsFixed(1);

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: orangeBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: orange.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(icon, size: 12, color: orange),
                ),
                const SizedBox(width: 7),
                Text(
                  fieldLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: diffColor.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(diffIcon, size: 10, color: diffColor),
                      const SizedBox(width: 2),
                      Text(
                        '$diffLabel $unit',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: diffColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _StandarCompareChip(
                    label: 'Input',
                    value: '${input?.toStringAsFixed(1) ?? '-'} $unit',
                    color: diffColor,
                    isHighlight: true,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.compare_arrows_rounded,
                  size: 14,
                  color: Color(0xFF9CA3AF),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StandarCompareChip(
                    label: 'Standar',
                    value: '${standar?.toStringAsFixed(1) ?? '-'} $unit',
                    color: const Color(0xFF15803D),
                    isHighlight: false,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Header ──────────────────────────────────────
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: orangeLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: orangeBorder),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      size: 20,
                      color: orange,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nilai Tidak Sesuai Standar',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          'Periksa kembali sebelum menyimpan',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // ── Diff cards ─────────────────────────────────
              if (beratWarning != null) ...[
                diffRow(
                  icon: Icons.scale_outlined,
                  fieldLabel: 'Berat',
                  input: beratWarning!.input,
                  standar: beratWarning!.standar,
                  unit: 'gr',
                ),
                if (cycleWarning != null) const SizedBox(height: 8),
              ],
              if (cycleWarning != null)
                diffRow(
                  icon: Icons.timer_outlined,
                  fieldLabel: 'Cycle Time',
                  input: cycleWarning!.input,
                  standar: cycleWarning!.standar,
                  unit: 'sec',
                ),
              const SizedBox(height: 14),
              // ── Actions ────────────────────────────────────
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Batal',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: orange,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.save_outlined, size: 15),
                      label: const Text(
                        'Tetap Simpan',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StandarCompareChip extends StatelessWidget {
  const _StandarCompareChip({
    required this.label,
    required this.value,
    required this.color,
    required this.isHighlight,
  });

  final String label;
  final String value;
  final Color color;
  final bool isHighlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isHighlight ? 0.08 : 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
