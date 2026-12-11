// lib/features/production/bahan_baku/repository/bahan_baku_repository.dart
import 'dart:math';

import '../../../../core/network/api_client.dart';
import '../model/bahan_baku_header.dart';
import '../model/bahan_baku_pallet.dart';
import '../model/bahan_baku_pallet_detail.dart';
import '../../shared/kode_lokasi_enricher.dart';

class BahanBakuRepository {
  final ApiClient api;

  BahanBakuRepository({required this.api});

  /// Ambil daftar bahan baku header dengan pagination & search.
  /// [prefix] opsional — filter berdasarkan prefix NoBahanBaku (mis. "A."
  /// untuk kategori Proses, "AB." untuk kategori Pakai — lihat
  /// dbo.MstKategori.PrefixLabel di backend), dipakai modul Penerimaan
  /// Bahan Baku untuk memisahkan tampilan per kategori.
  Future<Map<String, dynamic>> fetchHeaders({
    int page = 1,
    int limit = 20,
    String search = '',
    bool includeUsed = false,
    String? prefix,
  }) async {
    final body = await api.getJson(
      '/api/labels/bahan-baku',
      query: {
        'page': page,
        'limit': limit,
        'search': search,
        if (includeUsed) 'includeUsed': 'true',
        if (prefix != null && prefix.isNotEmpty) 'prefix': prefix,
      },
    );

    final List<dynamic> data = body['data'] ?? [];
    final items = data
        .map((e) => BahanBakuHeader.fromJson(e as Map<String, dynamic>))
        .toList();

    final int total = (body['total'] is num)
        ? (body['total'] as num).toInt()
        : (body['meta']?['total'] ?? items.length);

    final int pageOut = body['meta']?['page'] ?? page;
    final int limitOut = body['meta']?['limit'] ?? limit;

    final int totalPages = (limitOut > 0)
        ? ((total + limitOut - 1) ~/ limitOut)
        : 1;

    return {
      'items': items,
      'page': pageOut,
      'limit': limitOut,
      'total': total,
      'totalPages': max(totalPages, 1),
    };
  }

  /// Ambil daftar pallet berdasarkan NoBahanBaku
  Future<List<BahanBakuPallet>> fetchPallets(String noBahanBaku) async {
    final body = await api.getJson(
      '/api/labels/bahan-baku/$noBahanBaku/pallet',
    );

    final List<dynamic> pallets = body['data']?['pallets'] ?? [];
    final parsed = pallets
        .map((e) => BahanBakuPallet.fromJson(e as Map<String, dynamic>))
        .toList();
    return KodeLokasiEnricher(api).enrich<BahanBakuPallet>(
      parsed,
      blokOf: (p) => p.blok,
      idOf: (p) => p.idLokasi ?? 0,
      hasKode: (p) => (p.kodeLokasi ?? '').trim().isNotEmpty,
      withKode: (p, kode) => p.copyWith(kodeLokasi: kode),
    );
  }

  /// Ambil detail pallet (list NoSak) berdasarkan NoBahanBaku dan NoPallet
  Future<List<BahanBakuPalletDetail>> fetchPalletDetails({
    required String noBahanBaku,
    required String noPallet,
  }) async {
    final body = await api.getJson(
      '/api/labels/bahan-baku/$noBahanBaku/pallet/$noPallet',
    );

    final List<dynamic> details = body['data']?['details'] ?? [];
    return details
        .map((e) => BahanBakuPalletDetail.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int?> markAsPrinted({
    required String noBahanBaku,
    required String noPallet,
  }) async {
    final encodedNoBahanBaku = Uri.encodeComponent(noBahanBaku);
    final encodedNoPallet = Uri.encodeComponent(noPallet);
    final body = await api.patchJson(
      '/api/labels/bahan-baku/$encodedNoBahanBaku/pallet/$encodedNoPallet/print',
    );
    final data = body['data'];
    if (data is Map<String, dynamic>) {
      final raw = data['HasBeenPrinted'] ?? data['hasBeenPrinted'];
      if (raw is num) return raw.toInt();
      if (raw != null) return int.tryParse('$raw');
    }
    return null;
  }

  Future<Map<String, dynamic>> updatePalletQc({
    required String noBahanBaku,
    required BahanBakuPallet pallet,
    required double? tenggelam,
    required double? density1,
    required double? density2,
    required double? density3,
  }) async {
    final body = <String, dynamic>{
      'header': {
        'IdJenisPlastik': pallet.idJenisPlastik,
        'IdWarehouse': pallet.idWarehouse,
        'IdStatus': pallet.idStatus,
        'Keterangan': (pallet.keterangan ?? '').trim(),
        'Tenggelam': tenggelam,
        'Density': density1,
        'Density2': density2,
        'Density3': density3,
        'Moisture': pallet.moisture,
        'MeltingIndex': pallet.meltingIndex,
        'Elasticity': pallet.elasticity,
      },
    };

    final encodedNoBahanBaku = Uri.encodeComponent(noBahanBaku);
    final encodedNoPallet = Uri.encodeComponent(pallet.noPallet);

    return api.putJson(
      '/api/labels/bahan-baku/$encodedNoBahanBaku/pallet/$encodedNoPallet',
      body: body,
    );
  }
}
