import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/navigation/pps_menu_catalog.dart';
import '../../../core/network/api_client.dart';
import '../../../core/view/app_shell.dart';
import '../../../core/view_model/permission_view_model.dart';
import '../../permintaan_sparepart/model/permintaan_sparepart.dart';
import '../../permintaan_sparepart/repository/permintaan_sparepart_repository.dart';
import '../../permintaan_sparepart/view/permintaan_sparepart_form_dialog.dart';
import '../../permintaan_sparepart/view/permintaan_sparepart_pdf.dart';
import '../../../common/widgets/scoped_report_pdf_viewer_screen.dart';
import '../../../core/network/api_error.dart';
import '../../production/shared/widgets/production_panel_decoration.dart';
import '../model/my_work.dart';
import '../repository/my_work_repository.dart';
import '../view_model/my_work_view_model.dart';

/// Workspace & Analytics > My Work: antrian pekerjaan tertunda milik user,
/// pola sama dengan My Work MCS (kotak antrian, daftar, panel detail).
class MyWorkScreen extends StatefulWidget {
  final MyWorkRepository? repository;

  /// Membuka route tujuan di shell; default = ganti layar di navigator shell.
  final void Function(String route, String title)? onOpenRoute;

  /// Cek izin route; default = katalog menu + izin user.
  final bool Function(String route)? canOpenRoute;

  /// Repository permintaan sparepart (tes); default = API.
  final PermintaanSparepartRepository? sparepartRepository;

  /// Cek izin aksi (mis. `sparepart:approve`); default = izin user.
  final bool Function(String permission)? hasPermission;

  const MyWorkScreen({
    super.key,
    this.repository,
    this.onOpenRoute,
    this.canOpenRoute,
    this.sparepartRepository,
    this.hasPermission,
  });

  @override
  State<MyWorkScreen> createState() => _MyWorkScreenState();
}

class _MyWorkScreenState extends State<MyWorkScreen> {
  late final MyWorkViewModel _vm = MyWorkViewModel(
    repository: widget.repository ?? MyWorkRepository(api: ApiClient()),
  );
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _vm.load();
  }

  @override
  void dispose() {
    _vm.dispose();
    _search.dispose();
    super.dispose();
  }

  static void _openInShell(String route, String title) {
    AppShell.breadcrumb.value = [BreadcrumbSegment(title)];
    AppShell.currentRoute.value = route;
    AppShell.shellNavigatorKey.currentState?.pushNamedAndRemoveUntil(
      route,
      (_) => false,
    );
  }

  bool _canOpen(String route) {
    final check = widget.canOpenRoute;
    if (check != null) return check(route);
    try {
      final perms = context.read<PermissionViewModel>();
      return PpsMenuCatalog.canOpenRoute(route, perms.can);
    } on ProviderNotFoundException {
      return false;
    }
  }

  /// (route, judul menu) untuk item; null bila tidak ada atau tidak berhak.
  (String, String)? _target(MyWorkItem item) {
    final route = myWorkRouteFor(item.module);
    if (route == null || !_canOpen(route)) return null;
    final title = PpsMenuCatalog.forRoute(route)?.title ?? item.title;
    return (route, title);
  }

  void _open((String, String) target) =>
      (widget.onOpenRoute ?? _openInShell)(target.$1, target.$2);

  // ---------------- permintaan sparepart ----------------

  late final PermintaanSparepartRepository _sparepart =
      widget.sparepartRepository ??
      PermintaanSparepartRepository(api: ApiClient());

  bool _can(String permission) {
    final check = widget.hasPermission;
    if (check != null) return check(permission);
    try {
      return context.read<PermissionViewModel>().can(permission);
    } on ProviderNotFoundException {
      return false;
    }
  }

  /// Tombol aksi tambahan untuk item (retur & permintaan sparepart),
  /// disaring per izin dan status.
  List<MyWorkAction> _actionsFor(MyWorkItem item) {
    final request = _can('sparepart:request');
    final approve = _can('sparepart:approve');
    if (item.module == 'retur') {
      return [
        if (request)
          MyWorkAction(
            key: 'sparepart-buat',
            label: 'Buat permintaan sparepart',
            icon: Icons.build_circle_outlined,
            primary: true,
            run: () => _createRequest(item.no),
          ),
      ];
    }
    if (item.module != 'permintaan-sparepart') return const [];
    final s = item.status;
    return [
      if (approve && s == SparepartStatus.menunggu) ...[
        MyWorkAction(
          key: 'sparepart-setujui',
          label: 'Setujui',
          icon: Icons.check_circle_outline,
          primary: true,
          run: () => _approve(item.no),
        ),
        MyWorkAction(
          key: 'sparepart-tolak',
          label: 'Tolak',
          icon: Icons.cancel_outlined,
          run: () => _reject(item.no),
        ),
      ],
      if (approve && s == SparepartStatus.disetujui)
        MyWorkAction(
          key: 'sparepart-serahkan',
          label: 'Serahkan barang',
          icon: Icons.handshake_outlined,
          primary: true,
          run: () => _handOver(item.no),
        ),
      if (request &&
          (s == SparepartStatus.ditolak || s == SparepartStatus.menunggu))
        MyWorkAction(
          key: 'sparepart-perbaiki',
          label: s == SparepartStatus.ditolak ? 'Perbaiki & kirim ulang' : 'Ubah',
          icon: Icons.edit_outlined,
          primary: s == SparepartStatus.ditolak,
          run: () => _editRequest(item.no),
        ),
      MyWorkAction(
        key: 'sparepart-cetak',
        label: 'Cetak form',
        icon: Icons.print_outlined,
        run: () => _print(item.no),
      ),
    ];
  }

  void _toast(String msg) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));

  /// Jalankan aksi server, beri tahu hasilnya, lalu muat ulang My Work.
  Future<PermintaanSparepart?> _act(
    Future<PermintaanSparepart> Function() call,
    String done,
  ) async {
    try {
      final p = await call();
      if (!mounted) return p;
      _toast('${p.noPermintaan} $done');
      await _vm.load();
      return p;
    } catch (e) {
      if (mounted) _toast(apiErrorMessage(e));
      return null;
    }
  }

  Future<void> _afterSaved(PermintaanSparepart? saved, String done) async {
    if (saved == null || !mounted) return;
    _toast('${saved.noPermintaan} $done');
    await _vm.load();
    if (mounted) await _showPdf(saved);
  }

  Future<void> _createRequest(String noRetur) async {
    final saved = await PermintaanSparepartFormDialog.show(
      context,
      repository: _sparepart,
      noRetur: noRetur,
    );
    await _afterSaved(saved, 'dibuat, menunggu approval');
  }

  Future<void> _editRequest(String no) async {
    try {
      final current = await _sparepart.detail(no);
      if (!mounted) return;
      final saved = await PermintaanSparepartFormDialog.show(
        context,
        repository: _sparepart,
        noRetur: current.noRetur,
        existing: current,
      );
      await _afterSaved(saved, 'dikirim ulang');
    } catch (e) {
      if (mounted) _toast(apiErrorMessage(e));
    }
  }

  Future<void> _approve(String no) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Setujui permintaan?'),
        content: Text('Permintaan $no disetujui dan siap diserahkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey('sparepart-setujui-ok'),
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('Setujui'),
          ),
        ],
      ),
    );
    if (ok == true) await _act(() => _sparepart.approve(no), 'disetujui');
  }

  Future<void> _reject(String no) async {
    final note = await _askText(
      title: 'Tolak $no',
      label: 'Alasan ditolak',
      confirm: 'Tolak',
      fieldKey: 'sparepart-catatan',
    );
    if (note != null) {
      await _act(() => _sparepart.reject(no, note), 'ditolak');
    }
  }

  Future<void> _handOver(String no) async {
    final name = await _askText(
      title: 'Serahkan barang $no',
      label: 'Nama penerima',
      confirm: 'Sudah diserahkan',
      fieldKey: 'sparepart-penerima',
      maxLength: 100,
    );
    if (name != null) {
      await _act(() => _sparepart.serahkan(no, name), 'sudah diserahkan');
    }
  }

  Future<void> _print(String no) async {
    try {
      await _showPdf(await _sparepart.detail(no));
    } catch (e) {
      if (mounted) _toast(apiErrorMessage(e));
    }
  }

  Future<void> _showPdf(PermintaanSparepart p) async {
    final bytes = await buildPermintaanSparepartPdf(p);
    if (!mounted) return;
    await ScopedReportPdfViewerScreen.push(
      context: context,
      title: p.noPermintaan,
      subtitle: 'Permintaan Sparepart',
      pdfBytes: bytes,
    );
  }

  /// Dialog isian teks wajib; null bila dibatalkan.
  Future<String?> _askText({
    required String title,
    required String label,
    required String confirm,
    required String fieldKey,
    int maxLength = 500,
  }) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 420,
            child: TextField(
              key: ValueKey(fieldKey),
              controller: ctrl,
              autofocus: true,
              maxLength: maxLength,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(d).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              key: ValueKey('$fieldKey-ok'),
              onPressed: ctrl.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(d).pop(ctrl.text.trim()),
              child: Text(confirm),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _vm,
          builder: (context, _) {
            final wide = MediaQuery.sizeOf(context).width >= 900;
            return RefreshIndicator(
              onRefresh: _vm.refresh,
              child: ListView(
                padding: const EdgeInsets.all(20),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  _buildQueues(),
                  const SizedBox(height: 16),
                  _buildSearch(),
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: _buildList(wide: true)),
                        const SizedBox(width: 16),
                        Expanded(flex: 2, child: _buildDetail()),
                      ],
                    )
                  else
                    _buildList(wide: false),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // ---------------- antrian ----------------

  Widget _buildQueues() {
    final summary = _vm.summary;
    if (summary == null) {
      if (_vm.summaryError.isNotEmpty) {
        return _Panel(
          child: _Message(
            icon: Icons.cloud_off_outlined,
            title: 'My Work belum dapat dimuat',
            body: _vm.summaryError,
            action: TextButton.icon(
              onPressed: _vm.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba lagi'),
            ),
          ),
        );
      }
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (summary.queues.isEmpty) {
      return const _Panel(
        child: _Message(
          icon: Icons.inbox_outlined,
          title: 'Belum ada antrian untuk Anda',
          body: 'My Work menampilkan pekerjaan dari modul yang Anda punya aksesnya.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (_, c) {
            final queues = summary.queues;
            final cols = myWorkQueueColumns(c.maxWidth, queues.length);
            const gap = 12.0;
            return Column(
              children: [
                for (var start = 0; start < queues.length; start += cols) ...[
                  if (start > 0) const SizedBox(height: gap),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = start; i < start + cols; i++) ...[
                          if (i > start) const SizedBox(width: gap),
                          Expanded(
                            child: i < queues.length
                                ? _QueueTile(
                                    queue: queues[i],
                                    selected: queues[i].key == _vm.selectedKey,
                                    onTap: () => _vm.selectQueue(queues[i].key),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Text(
          '${summary.total} total pekerjaan tertunda di seluruh kategori.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      ],
    );
  }

  // ---------------- pencarian ----------------

  Widget _buildSearch() {
    return _Panel(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('my-work-search'),
              controller: _search,
              onChanged: _vm.setSearch,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: 'Cari nomor dokumen, nomor label, atau keterangan...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: 'Muat ulang',
            onPressed: _vm.loadingSummary ? null : _vm.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }

  // ---------------- daftar ----------------

  Widget _buildList({required bool wide}) {
    final queue = _vm.selectedQueue;
    if (queue == null) return const SizedBox.shrink();
    final data = _vm.items;
    Widget body;
    if (data == null && _vm.loadingItems) {
      body = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (_vm.itemsError.isNotEmpty) {
      body = _Message(
        icon: Icons.error_outline,
        title: 'Daftar belum dapat dimuat',
        body: _vm.itemsError,
        action: TextButton.icon(
          onPressed: _vm.loadItems,
          icon: const Icon(Icons.refresh),
          label: const Text('Coba lagi'),
        ),
      );
    } else if (data == null || data.items.isEmpty) {
      body = _Message(
        icon: Icons.inbox_outlined,
        title: 'Tidak ada pekerjaan',
        body: _vm.search.trim().isEmpty
            ? 'Tidak ada pekerjaan di antrian "${queue.label}".'
            : 'Tidak ada hasil untuk "${_vm.search.trim()}".',
      );
    } else {
      body = Column(
        children: [
          for (final item in data.items)
            _ItemTile(
              item: item,
              selected: item.id == _vm.selectedItem?.id,
              onTap: () {
                _vm.selectItem(item);
                if (!wide) _showDetailSheet(item);
              },
            ),
          if (data.total > data.items.length)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Menampilkan ${data.items.length} dari ${data.total}. Persempit dengan pencarian.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ),
        ],
      );
    }
    return _Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    queue.label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_vm.loadingItems && data != null)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          body,
        ],
      ),
    );
  }

  // ---------------- detail ----------------

  Widget _buildDetail() {
    final item = _vm.selectedItem;
    return _Panel(
      child: item == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'Pilih salah satu pekerjaan di daftar untuk lihat detailnya.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            )
          : _ItemDetail(
              item: item,
              target: _target(item),
              onOpen: _open,
              actions: _actionsFor(item),
            ),
    );
  }

  void _showDetailSheet(MyWorkItem item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: _ItemDetail(
          item: item,
          target: _target(item),
          onOpen: (t) {
            Navigator.of(sheet).pop();
            _open(t);
          },
          actions: [
            for (final a in _actionsFor(item))
              a.copyWithRun(() {
                Navigator.of(sheet).pop();
                return a.run();
              }),
          ],
        ),
      ),
    );
  }
}

// ---------------- widget kecil ----------------

/// Kolom kartu antrian: sejajar satu baris di layar lebar (sampai 5 bila
/// muat), 4 di layar sedang, 2 × 2 di layar sempit; antrian yang lebih
/// sedikit melebar mengisi baris.
int myWorkQueueColumns(double width, int count) {
  final max = width >= 900 ? 5 : (width >= 720 ? 4 : 2);
  return count.clamp(1, max);
}

/// Judul singkat satu baris (judul lengkap dari server di tooltip).
String myWorkQueueShortLabel(MyWorkQueue q) => switch (q.key) {
  'produksi_pending' => 'Produksi tertunda',
  'label_unprinted' => 'Label belum cetak',
  'stock_opname' => 'Stock opname',
  'spk_open' => 'SPK open',
  'retur_diganti' => 'Retur diganti',
  'permintaan_sparepart' => 'Permintaan sparepart',
  _ => q.label,
};

String _queueHint(String key) => switch (key) {
  'produksi_pending' => 'Shift lewat, belum selesai',
  'label_unprinted' => 'Buatan saya, 30 hari',
  'stock_opname' => 'Sesi belum ditutup',
  'spk_open' => 'Status masih OPEN',
  'retur_diganti' => 'Belum selesai dipickup',
  'permintaan_sparepart' => 'Approval & serah terima',
  _ => '',
};

IconData _queueIcon(String key) => switch (key) {
  'produksi_pending' => Icons.pending_actions_outlined,
  'label_unprinted' => Icons.print_outlined,
  'stock_opname' => Icons.fact_check_outlined,
  'spk_open' => Icons.assignment_outlined,
  'retur_diganti' => Icons.assignment_return_outlined,
  'permintaan_sparepart' => Icons.build_circle_outlined,
  _ => Icons.checklist_rounded,
};

class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _Panel({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: productionPanelDecoration(),
    child: child,
  );
}

class _QueueTile extends StatelessWidget {
  final MyWorkQueue queue;
  final bool selected;
  final VoidCallback onTap;
  const _QueueTile({
    required this.queue,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final count = queue.count;
    final failed = count == null;
    final busy = (count ?? 0) > 0;
    final accent = failed
        ? const Color(0xFFB91C1C)
        : busy
        ? const Color(0xFFB45309)
        : const Color(0xFF64748B);
    final hint = failed ? queue.error : _queueHint(queue.key);
    return Material(
      color: selected ? const Color(0xFFEFF6FF) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('my-work-queue-${queue.key}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Tooltip(
          message: queue.label,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? kProductionPrimary : const Color(0xFFE2E8F0),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_queueIcon(queue.key), size: 18, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        myWorkQueueShortLabel(queue),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  failed ? '!' : '$count',
                  key: ValueKey('my-work-count-${queue.key}'),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    height: 1.1,
                  ),
                ),
                if (hint.isNotEmpty)
                  Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: failed
                          ? const Color(0xFFB91C1C)
                          : const Color(0xFF64748B),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  final MyWorkItem item;
  final bool selected;
  final VoidCallback onTap;
  const _ItemTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEFF6FF) : Colors.transparent,
      child: InkWell(
        key: ValueKey('my-work-item-${item.id}'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.no,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [item.title, item.subtitle]
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                item.date,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18, color: Color(0xFF94A3B8)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Aksi tambahan di panel detail item (mis. setujui permintaan sparepart).
class MyWorkAction {
  final String key, label;
  final IconData icon;
  final bool primary;
  final Future<void> Function() run;
  const MyWorkAction({
    required this.key,
    required this.label,
    required this.icon,
    required this.run,
    this.primary = false,
  });

  MyWorkAction copyWithRun(Future<void> Function() run) => MyWorkAction(
    key: key,
    label: label,
    icon: icon,
    primary: primary,
    run: run,
  );
}

class _ItemDetail extends StatelessWidget {
  final MyWorkItem item;
  final (String, String)? target;
  final void Function((String, String) target) onOpen;
  final List<MyWorkAction> actions;
  const _ItemDetail({
    required this.item,
    required this.target,
    required this.onOpen,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final t = target;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.title,
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 2),
        SelectableText(
          item.no,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        for (final (label, value) in item.meta)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(value, style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in actions)
              a.primary
                  ? FilledButton.icon(
                      key: ValueKey(a.key),
                      onPressed: a.run,
                      icon: Icon(a.icon, size: 18),
                      label: Text(a.label),
                    )
                  : OutlinedButton.icon(
                      key: ValueKey(a.key),
                      onPressed: a.run,
                      icon: Icon(a.icon, size: 18),
                      label: Text(a.label),
                    ),
            if (t != null)
              FilledButton.icon(
                key: const ValueKey('my-work-open'),
                onPressed: () => onOpen(t),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text('Buka ${t.$2}'),
              ),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: item.no));
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(content: Text('${item.no} disalin')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Salin nomor'),
            ),
          ],
        ),
      ],
    );
  }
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
