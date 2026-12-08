/// Model permintaan sparepart retur (`/api/permintaan-sparepart`).
library;

String _str(dynamic v) => v == null ? '' : '$v'.trim();
int _int(dynamic v) =>
    v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

List<Map<String, dynamic>> _maps(dynamic v) =>
    (v as List? ?? const []).whereType<Map<String, dynamic>>().toList();

/// Status permintaan, sama dengan kolom `Status` di backend.
abstract final class SparepartStatus {
  static const menunggu = 'MENUNGGU';
  static const disetujui = 'DISETUJUI';
  static const ditolak = 'DITOLAK';
  static const diserahkan = 'DISERAHKAN';

  static String label(String s) => switch (s) {
    menunggu => 'Menunggu approval',
    disetujui => 'Disetujui, siap diserahkan',
    ditolak => 'Ditolak, perlu diperbaiki',
    diserahkan => 'Sudah diserahkan',
    _ => s,
  };
}

/// Item DIGANTI pada retur beserta sisa pcs yang masih boleh diminta.
class ReturSparepartItem {
  final int idItem, pcs, pickupPcs, dimintaPcs, sisaPcs;
  final String nama, kategori, remark;
  const ReturSparepartItem({
    required this.idItem,
    required this.nama,
    this.kategori = '',
    this.remark = '',
    this.pcs = 0,
    this.pickupPcs = 0,
    this.dimintaPcs = 0,
    this.sisaPcs = 0,
  });
  ReturSparepartItem.fromJson(Map<String, dynamic> r)
    : idItem = _int(r['idItem']),
      nama = _str(r['nama']),
      kategori = _str(r['kategori']),
      remark = _str(r['remark']),
      pcs = _int(r['pcs']),
      pickupPcs = _int(r['pickupPcs']),
      dimintaPcs = _int(r['dimintaPcs']),
      sisaPcs = _int(r['sisaPcs']);
}

/// Ringkas permintaan yang sudah ada untuk satu retur.
class ReturSparepartRequest {
  final String noPermintaan, tanggal, status, catatanTolak;
  const ReturSparepartRequest({
    required this.noPermintaan,
    this.tanggal = '',
    this.status = '',
    this.catatanTolak = '',
  });
  ReturSparepartRequest.fromJson(Map<String, dynamic> r)
    : noPermintaan = _str(r['noPermintaan']),
      tanggal = _str(r['tanggal']),
      status = _str(r['status']),
      catatanTolak = _str(r['catatanTolak']);
}

/// Data retur untuk dialog buat/perbaiki permintaan.
class ReturSparepartInfo {
  final String noRetur, tanggal, namaPembeli, keterangan;
  final bool bisaDiminta;
  final List<ReturSparepartItem> items;
  final List<ReturSparepartRequest> permintaan;
  const ReturSparepartInfo({
    required this.noRetur,
    this.tanggal = '',
    this.namaPembeli = '',
    this.keterangan = '',
    this.bisaDiminta = true,
    this.items = const [],
    this.permintaan = const [],
  });
  ReturSparepartInfo.fromJson(Map<String, dynamic> r)
    : noRetur = _str(r['noRetur']),
      tanggal = _str(r['tanggal']),
      namaPembeli = _str(r['namaPembeli']),
      keterangan = _str(r['keterangan']),
      bisaDiminta = r['bisaDiminta'] != false,
      items = [for (final m in _maps(r['items'])) ReturSparepartItem.fromJson(m)],
      permintaan = [
        for (final m in _maps(r['permintaan'])) ReturSparepartRequest.fromJson(m),
      ];
}

class PermintaanSparepartItem {
  final int idItem, qty;
  final String nama, kategori, remark;
  const PermintaanSparepartItem({
    required this.idItem,
    required this.qty,
    required this.nama,
    this.kategori = '',
    this.remark = '',
  });
  PermintaanSparepartItem.fromJson(Map<String, dynamic> r)
    : idItem = _int(r['idItem']),
      qty = _int(r['qty']),
      nama = _str(r['nama']),
      kategori = _str(r['kategori']),
      remark = _str(r['remark']);
}

class PermintaanSparepart {
  final String noPermintaan, tanggal, noRetur, status, keterangan, namaPembeli;
  final String createBy, approvedBy, rejectedBy, catatanTolak;
  final String diserahkanBy, diserahkanAt, namaPenerima;
  final List<PermintaanSparepartItem> items;
  const PermintaanSparepart({
    required this.noPermintaan,
    this.tanggal = '',
    this.noRetur = '',
    this.status = '',
    this.keterangan = '',
    this.namaPembeli = '',
    this.createBy = '',
    this.approvedBy = '',
    this.rejectedBy = '',
    this.catatanTolak = '',
    this.diserahkanBy = '',
    this.diserahkanAt = '',
    this.namaPenerima = '',
    this.items = const [],
  });
  PermintaanSparepart.fromJson(Map<String, dynamic> r)
    : noPermintaan = _str(r['noPermintaan']),
      tanggal = _str(r['tanggal']),
      noRetur = _str(r['noRetur']),
      status = _str(r['status']),
      keterangan = _str(r['keterangan']),
      namaPembeli = _str(r['namaPembeli']),
      createBy = _str(r['createBy']),
      approvedBy = _str(r['approvedBy']),
      rejectedBy = _str(r['rejectedBy']),
      catatanTolak = _str(r['catatanTolak']),
      diserahkanBy = _str(r['diserahkanBy']),
      diserahkanAt = _str(r['diserahkanAt']),
      namaPenerima = _str(r['namaPenerima']),
      items = [
        for (final m in _maps(r['items'])) PermintaanSparepartItem.fromJson(m),
      ];

  int get totalQty => items.fold(0, (s, i) => s + i.qty);
}
