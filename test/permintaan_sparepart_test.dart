import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pps_tablet/core/network/api_client.dart';
import 'package:pps_tablet/features/my_work/model/my_work.dart';
import 'package:pps_tablet/features/my_work/view/my_work_screen.dart';
import 'package:pps_tablet/features/permintaan_sparepart/model/permintaan_sparepart.dart';
import 'package:pps_tablet/features/permintaan_sparepart/repository/permintaan_sparepart_repository.dart';
import 'package:pps_tablet/features/permintaan_sparepart/view/permintaan_sparepart_form_dialog.dart';
import 'package:pps_tablet/features/permintaan_sparepart/view/permintaan_sparepart_pdf.dart';

import 'my_work_test.dart' show FakeMyWorkRepository;

const _retur = ReturSparepartInfo(
  noRetur: 'L.0001',
  namaPembeli: 'AU',
  items: [
    ReturSparepartItem(
      idItem: 7,
      nama: 'DOOR SEAL CREAM KIRI',
      pcs: 3,
      pickupPcs: 1,
      sisaPcs: 2,
    ),
    ReturSparepartItem(idItem: 8, nama: 'ENGSEL', pcs: 1, sisaPcs: 0),
  ],
);

PermintaanSparepart _req(String status, {String catatan = ''}) =>
    PermintaanSparepart(
      noPermintaan: 'SPRT/12/26/0006',
      tanggal: '2026-12-09',
      noRetur: 'L.0001',
      status: status,
      namaPembeli: 'AU',
      createBy: 'admin',
      catatanTolak: catatan,
      items: const [
        PermintaanSparepartItem(
          idItem: 7,
          qty: 1,
          nama: 'DOOR SEAL CREAM KIRI',
        ),
      ],
    );

class FakeSparepartRepo extends PermintaanSparepartRepository {
  FakeSparepartRepo() : super(api: ApiClient());
  final List<String> calls = [];
  Map<int, int>? sentQty;

  @override
  Future<ReturSparepartInfo> retur(String noRetur) async => _retur;

  @override
  Future<PermintaanSparepart> detail(String no) async =>
      _req(SparepartStatus.ditolak, catatan: 'qty salah');

  @override
  Future<PermintaanSparepart> create({
    required String noRetur,
    required Map<int, int> qtyByItem,
    String keterangan = '',
  }) async {
    calls.add('create $noRetur');
    sentQty = Map.of(qtyByItem);
    return _req(SparepartStatus.menunggu);
  }

  @override
  Future<PermintaanSparepart> approve(String no) async {
    calls.add('approve $no');
    return _req(SparepartStatus.disetujui);
  }

  @override
  Future<PermintaanSparepart> reject(String no, String catatan) async {
    calls.add('reject $no $catatan');
    return _req(SparepartStatus.ditolak, catatan: catatan);
  }

  @override
  Future<PermintaanSparepart> serahkan(String no, String namaPenerima) async {
    calls.add('serahkan $no $namaPenerima');
    return _req(SparepartStatus.diserahkan);
  }
}

MyWorkItem _queueItem(String status) => MyWorkItem(
  id: 'sprt:SPRT/12/26/0006',
  no: 'SPRT/12/26/0006',
  title: SparepartStatus.label(status),
  module: 'permintaan-sparepart',
  status: status,
  noRetur: 'L.0001',
);

Future<FakeSparepartRepo> _pumpMyWork(
  WidgetTester tester, {
  required Set<String> perms,
  required String status,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final work = FakeMyWorkRepository()
    ..summaryResult = const MyWorkSummary(
      total: 2,
      queues: [
        MyWorkQueue(key: 'retur_diganti', label: 'Retur Diganti', count: 1),
        MyWorkQueue(
          key: 'permintaan_sparepart',
          label: 'Permintaan Sparepart',
          count: 1,
        ),
      ],
    )
    ..data['retur_diganti'] = [
      const MyWorkItem(
        id: 'retur:L.0001',
        no: 'L.0001',
        title: 'Retur Diganti',
        module: 'retur',
      ),
    ]
    ..data['permintaan_sparepart'] = [_queueItem(status)];
  final repo = FakeSparepartRepo();
  await tester.pumpWidget(
    MaterialApp(
      home: MyWorkScreen(
        repository: work,
        sparepartRepository: repo,
        canOpenRoute: (_) => false,
        hasPermission: perms.contains,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  testWidgets(
    'retur diganti: tombol buat permintaan hanya untuk sparepart:request',
    (tester) async {
      await _pumpMyWork(tester, perms: {}, status: SparepartStatus.menunggu);
      await tester.tap(find.byKey(const ValueKey('my-work-item-retur:L.0001')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sparepart-buat')), findsNothing);

      await _pumpMyWork(
        tester,
        perms: {'sparepart:request'},
        status: SparepartStatus.menunggu,
      );
      await tester.tap(find.byKey(const ValueKey('my-work-item-retur:L.0001')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sparepart-buat')), findsOneWidget);
    },
  );

  testWidgets('approver: setujui & tolak (catatan wajib) dari My Work', (
    tester,
  ) async {
    final repo = await _pumpMyWork(
      tester,
      perms: {'sparepart:approve'},
      status: SparepartStatus.menunggu,
    );
    await tester.tap(find.text('Permintaan sparepart'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('my-work-item-sprt:SPRT/12/26/0006')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sparepart-serahkan')), findsNothing);
    expect(find.byKey(const ValueKey('sparepart-perbaiki')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sparepart-setujui')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sparepart-setujui-ok')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['approve SPRT/12/26/0006']);

    await tester.tap(find.byKey(const ValueKey('sparepart-tolak')));
    await tester.pumpAndSettle();
    final ok = find.byKey(const ValueKey('sparepart-catatan-ok'));
    expect(tester.widget<FilledButton>(ok).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('sparepart-catatan')),
      'qty salah',
    );
    await tester.pump();
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'reject SPRT/12/26/0006 qty salah');
  });

  testWidgets('disetujui: approver menyerahkan dengan nama penerima', (
    tester,
  ) async {
    final repo = await _pumpMyWork(
      tester,
      perms: {'sparepart:approve'},
      status: SparepartStatus.disetujui,
    );
    await tester.tap(find.text('Permintaan sparepart'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('my-work-item-sprt:SPRT/12/26/0006')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sparepart-setujui')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sparepart-serahkan')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('sparepart-penerima')),
      'Budi',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sparepart-penerima-ok')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['serahkan SPRT/12/26/0006 Budi']);
  });

  testWidgets(
    'dialog buat: qty dibatasi sisa, item tanpa sisa tidak bisa ditambah',
    (tester) async {
      final repo = FakeSparepartRepo();
      PermintaanSparepart? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async =>
                  saved = await PermintaanSparepartFormDialog.show(
                    ctx,
                    repository: repo,
                    noRetur: 'L.0001',
                  ),
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();

      final simpan = find.byKey(const ValueKey('sparepart-simpan'));
      expect(tester.widget<FilledButton>(simpan).onPressed, isNull);
      final plus8 = find.byKey(const ValueKey('sparepart-plus-8'));
      expect(tester.widget<IconButton>(plus8).onPressed, isNull);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const ValueKey('sparepart-plus-7')));
        await tester.pump();
      }
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('sparepart-qty-7')))
            .controller!
            .text,
        '2',
      );
      await tester.enterText(
        find.byKey(const ValueKey('sparepart-qty-7')),
        '1',
      );
      await tester.pump();
      await tester.tap(simpan);
      await tester.pumpAndSettle();
      expect(repo.sentQty, {7: 1});
      expect(saved?.status, SparepartStatus.menunggu);
    },
  );

  test('PDF form terbentuk', () async {
    final bytes = await buildPermintaanSparepartPdf(
      _req(SparepartStatus.diserahkan),
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
