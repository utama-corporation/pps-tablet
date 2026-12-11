import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/network/api_client.dart';
import 'package:pps_tablet/features/mapping/model/mapping_label_model.dart';
import 'package:pps_tablet/features/mapping/repository/mapping_repository.dart';
import 'package:pps_tablet/features/stock_opname_v2/model/so_v2_label_row.dart';
import 'package:pps_tablet/mobile/features/stock_opname_v2/model/so_v2_failed_scan.dart';

/// Fake ApiClient untuk repository Mapping: melayani endpoint history
/// label dan master lokasi (untuk enrichment KodeLokasi).
class FakeMappingApi extends ApiClient {
  @override
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (path.contains('/api/label/history-lokasi/')) {
      return {
        'labelCode': 'BA.1',
        'history': [
          {
            'eventTime': '2026-09-08T14:31:37.054Z',
            'actorId': 'sa',
            'actorUsername': null,
            'beforeBlok': 'U',
            'beforeIdLokasi': 35,
            'afterBlok': 'U',
            'afterIdLokasi': 36,
          },
        ],
      };
    }
    if (path == '/api/mapping/lokasi') {
      return {
        'data': [
          {'IdLokasi': 35, 'KodeLokasi': 'U1_I'},
          {'IdLokasi': 36, 'KodeLokasi': 'U1_J'},
        ],
      };
    }
    throw Exception('endpoint tidak di-expect fake: $path');
  }
}

void main() {
  group('MappingLabelHistoryItem (audit trail perpindahan)', () {
    test('actorDisplay: username kosong -> fallback actorId (kasus "sa")', () {
      final item = MappingLabelHistoryItem.fromJson({
        'eventTime': '2026-09-08T14:31:37.054Z',
        'actorId': 'sa',
        'actorUsername': null,
        'beforeBlok': 'U',
        'beforeIdLokasi': 35,
        'afterBlok': 'U',
        'afterIdLokasi': 36,
      });
      expect(item.actorDisplay, 'sa');
    });

    test('actorDisplay: username menang bila terisi', () {
      final item = MappingLabelHistoryItem.fromJson({
        'actorId': '165',
        'actorUsername': 'azi',
        'beforeBlok': 'U',
        'beforeIdLokasi': 17,
        'afterBlok': 'U',
        'afterIdLokasi': 36,
      });
      expect(item.actorDisplay, 'azi');
    });

    test('fetchLabelHistory meng-enrich KodeLokasi before/after dari master', () async {
      final repo = MappingRepository(api: FakeMappingApi());
      final result = await repo.fetchLabelHistory('BA.1');
      final item = result.history.single;

      expect(item.beforeKodeLokasi, 'U1_I');
      expect(item.afterKodeLokasi, 'U1_J');
      expect(item.actorDisplay, 'sa');
      // Kunci lokasi tetap dipertahankan mentah untuk data.
      expect(item.beforeBlok, 'U');
      expect(item.afterIdLokasi, 36);
    });
  });

  group('SoV2LabelRow (jejak scan & hapus mismatch)', () {
    SoV2LabelRow parse(Map<String, dynamic> extra) =>
        SoV2LabelRow.fromJson({'NoSO': 'SO.1', 'NoBJ': 'BA.1', ...extra});

    test('ScannedByUsername ter-parse dan tidak tampil sebagai field generik', () {
      final row = parse({
        'isScanned': 1,
        'isLocationMismatch': true,
        'ScannedKodeLokasi': 'K7',
        'ScannedByUsername': 'azi',
        'ScannedAt': '2026-09-08T14:31:37.000Z',
      });
      expect(row.scannedByUsername, 'azi');
      expect(row.scannedAt, '2026-09-08T14:31:37.000Z');
      expect(
        row.secondaryEntries.map((e) => e.key),
        isNot(contains('ScannedByUsername')),
      );
      expect(
        row.secondaryEntries.map((e) => e.key),
        isNot(contains('ScannedAt')),
      );
    });

    test('InputSource ter-parse (manual) dan ikut markScanned', () {
      final row = parse({
        'isScanned': 1,
        'isLocationMismatch': true,
        'InputSource': 'manual',
      });
      expect(row.inputSource, 'manual');
      expect(
        row.secondaryEntries.map((e) => e.key),
        isNot(contains('InputSource')),
      );

      final scanned = parse(const {}).markScanned(inputSource: 'manual');
      expect(scanned.inputSource, 'manual');
    });

    test('markScanned menyimpan pelaku; unmarkScanned menyimpan penghapus', () {
      final scanned = parse(const {}).markScanned(
        isLocationMismatch: true,
        scannedKodeLokasi: 'K7',
        scannedByUsername: 'azi',
        scannedAt: '2026-09-08T14:31:37.000Z',
      );
      expect(scanned.isScanned, isTrue);
      expect(scanned.scannedByUsername, 'azi');
      expect(scanned.scannedAt, '2026-09-08T14:31:37.000Z');
      expect(scanned.deletedByUsername, isNull);

      final deleted = scanned.unmarkScanned(deletedByUsername: 'jeconiah');
      expect(deleted.isScanned, isFalse);
      expect(deleted.scannedByUsername, isNull);
      expect(deleted.deletedByUsername, 'jeconiah');
    });
  });

  group('SoV2FailedScan inputSource', () {
    SoV2FailedScan entry(Map<String, dynamic> json) =>
        SoV2FailedScan.fromJson({
          'stockOpnameNo': 'SO.1',
          'labelNo': 'BA.1',
          'blok': 'U',
          'locationId': 41,
          'reason': 'auth',
          'message': 'ditolak',
          'createdAt': '2026-09-08T14:31:37.000Z',
          'lastAttemptAt': '2026-09-08T14:31:37.000Z',
          ...json,
        });

    test('manual tersimpan & bertahan melewati toJson/fromJson (retry)', () {
      final e = entry({'inputSource': 'manual'});
      expect(e.inputSource, 'manual');
      expect(SoV2FailedScan.fromJson(e.toJson()).inputSource, 'manual');
      expect(e.copyWith(message: 'baru').inputSource, 'manual');
    });

    test('data lama tanpa field inputSource dianggap scan', () {
      expect(entry(const {}).inputSource, 'scan');
    });
  });
}
