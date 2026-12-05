import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/core/network/api_client.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/features/mapping/repository/mapping_repository.dart';
import 'package:pps_tablet/features/mapping/view_model/mapping_layout_view_model.dart';

class _FakeRepo extends MappingRepository {
  _FakeRepo() : super(api: ApiClient());

  @override
  Future<Map<String, dynamic>?> fetchLayout(String blok) async => null;
}

MappingLokasi lok(int id, {int? induk, String? kode}) => MappingLokasi.fromJson({
  'IdLokasi': id,
  'Blok': 'U',
  'Enable': true,
  if (kode != null) 'KodeLokasi': kode,
  'IdLokasiInduk': induk,
});

void main() {
  MappingLayoutViewModel vmOf(List<MappingLokasi> list) =>
      MappingLayoutViewModel(blok: 'U', lokasiList: list, repository: _FakeRepo());

  test('sublokasi tidak muncul di sidebar, ikut induknya', () async {
    final vm = vmOf([
      lok(1, kode: 'U1'),
      lok(83, induk: 1, kode: 'U1_A'),
      lok(84, induk: 1, kode: 'U1_B'),
      lok(2, kode: 'U2'),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(vm.availableLokasi.map((l) => l.idLokasi), [1, 2]);
    expect(vm.sublokasiMap[1]!.map((l) => l.label), ['U1_A', 'U1_B']);

    vm.placeLokasi(0, 0, vm.availableLokasi.first);
    expect(vm.availableLokasi.map((l) => l.idLokasi), [2]);
  });

  test('sublokasi yang induknya tidak ada tetap bisa ditempatkan', () async {
    final vm = vmOf([lok(1), lok(5, induk: 99)]);
    await Future<void>.delayed(Duration.zero);
    expect(vm.availableLokasi.map((l) => l.idLokasi), [1, 5]);
  });
}
