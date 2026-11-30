import 'package:flutter_test/flutter_test.dart';
import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';
import 'package:pps_tablet/mobile/features/mapping_v2/model/mapping_v2_models.dart';

void main() {
  MappingLokasi lokasi(int id, String? kode) => MappingLokasi.fromJson({
        'IdLokasi': id,
        'Blok': 'PL1',
        'Enable': true,
        if (kode != null) 'KodeLokasi': kode,
      });

  test('label uses KodeLokasi, falls back to blok + id', () {
    expect(lokasi(1, 'PL101').label, 'PL101');
    expect(lokasi(1, 'PL101').kodeLokasi, 'PL101');
    expect(lokasi(1, '  ').label, 'PL11');
    expect(lokasi(1, null).label, 'PL11');
  });

  test('natural order compares numbers as numbers', () {
    final kode = ['PL1-10', 'PL2-1', 'PL1-2', 'PL1-1', 'PL1-11'];
    kode.sort(compareNatural);
    expect(kode, ['PL1-1', 'PL1-2', 'PL1-10', 'PL1-11', 'PL2-1']);
    final custom = ['PL110', 'PL102', 'PL101', 'PL111'];
    custom.sort(compareNatural);
    expect(custom, ['PL101', 'PL102', 'PL110', 'PL111']);
  });

  test('phone mapping v2 uses the same label rule', () {
    final withKode = MappingV2Lokasi.fromJson({
      'IdLokasi': 3,
      'Blok': 'PK4',
      'Enable': true,
      'KodeLokasi': 'PK4-3',
    });
    final withoutKode = MappingV2Lokasi.fromJson({
      'IdLokasi': 3,
      'Blok': 'PK4',
      'Enable': true,
    });
    expect(withKode.label, 'PK4-3');
    expect(withoutKode.label, 'PK43');
  });
}
