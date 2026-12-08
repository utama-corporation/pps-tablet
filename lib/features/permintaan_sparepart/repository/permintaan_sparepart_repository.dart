import '../../../core/network/api_client.dart';
import '../model/permintaan_sparepart.dart';

/// `/api/permintaan-sparepart`. NoPermintaan berisi "/" (SPRT/12/26/0001),
/// jadi selalu di-encode sebagai satu segmen path.
class PermintaanSparepartRepository {
  final ApiClient api;
  const PermintaanSparepartRepository({required this.api});

  static const _base = '/api/permintaan-sparepart';
  static String _seg(String v) => Uri.encodeComponent(v);

  Map<String, dynamic> _data(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is! Map<String, dynamic>) {
      throw ApiException(0, 'Format permintaan sparepart tidak sesuai.');
    }
    return data;
  }

  static List<Map<String, int>> _items(Map<int, int> qtyByItem) => [
    for (final e in qtyByItem.entries)
      if (e.value > 0) {'idItem': e.key, 'qty': e.value},
  ];

  Future<ReturSparepartInfo> retur(String noRetur) async =>
      ReturSparepartInfo.fromJson(
        _data(await api.getJson('$_base/retur/${_seg(noRetur)}')),
      );

  Future<PermintaanSparepart> detail(String no) async =>
      PermintaanSparepart.fromJson(
        _data(await api.getJson('$_base/${_seg(no)}')),
      );

  Future<PermintaanSparepart> create({
    required String noRetur,
    required Map<int, int> qtyByItem,
    String keterangan = '',
  }) async => PermintaanSparepart.fromJson(
    _data(
      await api.postJson(
        _base,
        body: {
          'noRetur': noRetur,
          'keterangan': keterangan,
          'items': _items(qtyByItem),
        },
      ),
    ),
  );

  Future<PermintaanSparepart> update(
    String no, {
    required Map<int, int> qtyByItem,
    String keterangan = '',
  }) async => PermintaanSparepart.fromJson(
    _data(
      await api.putJson(
        '$_base/${_seg(no)}',
        body: {'keterangan': keterangan, 'items': _items(qtyByItem)},
      ),
    ),
  );

  Future<PermintaanSparepart> approve(String no) async =>
      PermintaanSparepart.fromJson(
        _data(await api.postJson('$_base/${_seg(no)}/approve')),
      );

  Future<PermintaanSparepart> reject(String no, String catatan) async =>
      PermintaanSparepart.fromJson(
        _data(
          await api.postJson(
            '$_base/${_seg(no)}/reject',
            body: {'catatan': catatan},
          ),
        ),
      );

  Future<PermintaanSparepart> serahkan(String no, String namaPenerima) async =>
      PermintaanSparepart.fromJson(
        _data(
          await api.postJson(
            '$_base/${_seg(no)}/serahkan',
            body: {'namaPenerima': namaPenerima},
          ),
        ),
      );
}
