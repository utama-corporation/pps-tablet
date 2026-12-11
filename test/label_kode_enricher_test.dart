import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/network/api_client.dart';
import 'package:pps_tablet/features/label/packing/model/packing_header_model.dart';
import 'package:pps_tablet/features/label/shared/kode_lokasi_enricher.dart';

/// Fake ApiClient: hanya melayani endpoint master Mapping, blok lain
/// dikembalikan dari [dataByBlok]. Blok unik per test karena cache
/// enricher bersifat statis selama sesi.
class FakeApi extends ApiClient {
  FakeApi(this.dataByBlok, {this.failAll = false});

  final Map<String, List<Map<String, dynamic>>> dataByBlok;
  final bool failAll;
  int mappingCalls = 0;

  @override
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (path != '/api/mapping/lokasi') {
      throw Exception('endpoint tidak di-expect fake: $path');
    }
    mappingCalls++;
    if (failAll) throw Exception('network down (simulasi)');
    final blok = '${query?['blok'] ?? ''}';
    return {'data': dataByBlok[blok] ?? const []};
  }
}

PackingHeader header(String blok, String idLokasi, {String? kode}) =>
    PackingHeader.fromJson({
      'NoBJ': 'BA.1',
      'DateCreate': '',
      'Blok': blok,
      'IdLokasi': idLokasi,
      if (kode != null) 'KodeLokasi': kode,
    });

Future<List<PackingHeader>> enrich(
  FakeApi api,
  List<PackingHeader> items,
) => KodeLokasiEnricher(api).enrich<PackingHeader>(
  items,
  blokOf: (h) => h.blok,
  idOf: (h) => int.tryParse('${h.idLokasi}') ?? 0,
  hasKode: (h) => (h.kodeLokasi ?? '').trim().isNotEmpty,
  withKode: (h, kode) => h.copyWith(kodeLokasi: kode),
);

void main() {
  test('kolom LOKASI terganti KodeLokasi master (kasus BA.../U36 -> U1_J)', () async {
    final api = FakeApi({
      'U': [
        {'IdLokasi': 1, 'KodeLokasi': 'U1'},
        {'IdLokasi': 36, 'KodeLokasi': 'U1_J'},
      ],
    });
    final items = [header('U', '36'), header('U', '1')];

    final result = await enrich(api, items);

    expect(result[0].blok, 'U');
    expect(result[0].idLokasi, '36');
    expect(result[0].kodeLokasi, 'U1_J');
    expect(result[0].lokasiDisplay, 'U1_J');
    expect(result[1].lokasiDisplay, 'U1');
  });

  test('kode dari backend menang dan master tidak di-fetch', () async {
    final api = FakeApi({
      'ZE9': [
        {'IdLokasi': 36, 'KodeLokasi': 'MASTER'},
      ],
    });
    final result = await enrich(api, [header('ZE9', '36', kode: 'BACKEND')]);

    expect(result.single.kodeLokasi, 'BACKEND');
    expect(api.mappingCalls, 0);
  });

  test('master gagal diunduh: item dikembalikan apa adanya (fallback lama)', () async {
    final api = FakeApi(const {}, failAll: true);
    final items = [header('ZE8', '36')];

    final result = await enrich(api, items);

    expect(identical(result, items), isTrue);
    expect(result.single.lokasiDisplay, 'ZE836');
  });

  test('blok yang sama tidak di-fetch dua kali (cache sesi)', () async {
    final api = FakeApi({
      'ZC1': [
        {'IdLokasi': 7, 'KodeLokasi': 'ZC1_A'},
      ],
    });
    await enrich(api, [header('ZC1', '7')]);
    final second = await enrich(api, [header('ZC1', '7')]);

    expect(second.single.lokasiDisplay, 'ZC1_A');
    expect(api.mappingCalls, 1);
  });
}
