// lib/features/reject/repository/reject_repository.dart

import 'dart:convert';

import '../../../../core/network/api_client.dart';
import '../model/reject_header_model.dart';
import '../../shared/kode_lokasi_enricher.dart';
import '../model/reject_partial_model.dart';

// ignore_for_file: avoid_print

class RejectRepository {
  final ApiClient api;

  RejectRepository({required this.api});

  // Helper untuk ambil pesan error yang lebih ramah dari ApiException
  String _friendlyError(ApiException e, String defaultMsg) {
    try {
      if (e.responseBody == null || e.responseBody!.isEmpty) {
        return '$defaultMsg (status: ${e.statusCode})';
      }

      final decoded = json.decode(e.responseBody!) as Map<String, dynamic>;
      final msg = (decoded['message'] ?? decoded['error'])?.toString();

      if (msg == null || msg.isEmpty) {
        return '$defaultMsg (status: ${e.statusCode})';
      }
      return '$msg (status: ${e.statusCode})';
    } catch (_) {
      return '$defaultMsg (status: ${e.statusCode})';
    }
  }

  // =======================================================================
  // GET /api/labels/reject?page=&limit=&search=
  // =======================================================================
  Future<Map<String, dynamic>> fetchHeaders({
    int page = 1,
    int limit = 20,
    String search = '',
    bool includeUsed = false,
  }) async {
    try {
      final body = await api.getJson(
        '/api/labels/reject',
        query: {
          'page': page,
          'limit': limit,
          if (search.trim().isNotEmpty) 'search': search.trim(),
          if (includeUsed) 'includeUsed': 'true',
        },
      );

      // 🔴 MASALAH: Asumsi body['data'] selalu List
      // Backend bisa return Map atau List tergantung kondisi
      final dynamic rawData = body['data'];
      final List<dynamic> raw;

      if (rawData is List) {
        raw = rawData;
      } else if (rawData is Map<String, dynamic>) {
        // Jika backend return single object, wrap dalam List
        raw = [rawData];
      } else {
        raw = [];
      }

      final items = raw
          .whereType<Map<String, dynamic>>() // 🟢 Filter hanya Map yang valid
          .map((e) => RejectHeader.fromJson(e))
          .toList();
      final enrichedItems = await KodeLokasiEnricher(api).enrich<RejectHeader>(
        items,
        blokOf: (h) => h.blok,
        idOf: (h) => int.tryParse('${h.idLokasi}') ?? 0,
        hasKode: (h) => (h.kodeLokasi ?? '').trim().isNotEmpty,
        withKode: (h, kode) => h.copyWith(kodeLokasi: kode),
      );

      final meta = (body['meta'] as Map<String, dynamic>?) ?? const {};
      return {
        'items': enrichedItems,
        'page': meta['page'] ?? page,
        'limit': meta['limit'] ?? limit,
        'total': meta['total'] ?? items.length,
        'totalPages': meta['totalPages'] ?? 1,
      };
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal fetch Reject'),
      );
    }
  }

  // =======================================================================
  // POST /api/labels/reject
  // =======================================================================
  Future<Map<String, dynamic>> createReject(
      Map<String, dynamic> body,
      ) async {
    // Guard: outputCode wajib
    final oc = (body['outputCode'] ?? '').toString().trim();
    if (oc.isEmpty) {
      throw Exception(
        'outputCode wajib diisi (S., BH., BI., BJ., J.)',
      );
    }

    // 🟢 TAMBAHAN: Validasi prefix
    final validPrefixes = ['S.', 'BH.', 'BI.', 'BJ.', 'J.'];
    final hasValidPrefix = validPrefixes.any((p) => oc.startsWith(p));

    if (!hasValidPrefix) {
      throw Exception(
        'outputCode harus dimulai dengan salah satu: ${validPrefixes.join(", ")}',
      );
    }

    try {
      final res = await api.postJson(
        '/api/labels/reject',
        body: body,
      );

      // 🟢 TAMBAHAN: Defensive parsing untuk response
      // Backend mungkin return structure berbeda
      if (res['data'] == null) {
        throw Exception('Response tidak mengandung data');
      }

      return res;
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal membuat Reject'),
      );
    }
  }

  // =======================================================================
  // PUT /api/labels/reject/:noReject
  // =======================================================================
  Future<Map<String, dynamic>> updateReject(
      String noReject,
      Map<String, dynamic> body,
      ) async {
    // 🟢 TAMBAHAN: Validasi noReject tidak kosong
    if (noReject.trim().isEmpty) {
      throw Exception('NoReject tidak boleh kosong');
    }

    if (body.isEmpty) {
      throw Exception('Tidak ada field yang diubah.');
    }

    try {
      final res = await api.putJson(
        '/api/labels/reject/${Uri.encodeComponent(noReject)}',
        body: body,
      );
      return res;
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal update Reject'),
      );
    }
  }

  // =======================================================================
  // DELETE /api/labels/reject/:noReject
  // =======================================================================
  Future<Map<String, dynamic>> deleteReject(
      String noReject,
      ) async {
    // 🟢 TAMBAHAN: Validasi noReject tidak kosong
    if (noReject.trim().isEmpty) {
      throw Exception('NoReject tidak boleh kosong');
    }

    try {
      final res = await api.deleteJson(
        '/api/labels/reject/${Uri.encodeComponent(noReject)}',
      );
      return res;
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal menghapus Reject'),
      );
    }
  }

  // =======================================================================
  // GET outputs/reject by various production sources
  // =======================================================================

  Future<List<RejectOutputItem>> fetchOutputsByInjectNoProduksi(
    String noProduksi,
  ) async {
    try {
      final body = await api.getJson(
        '/api/production/inject/$noProduksi/outputs/reject',
      );
      final List<dynamic> data = body['data'] ?? [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => RejectOutputItem.fromJson(e))
          .where((o) => o.noReject.isNotEmpty)
          .toList();
    } on ApiException catch (e) {
      throw Exception(_friendlyError(e, 'Gagal fetch output reject inject'));
    }
  }

  Future<List<RejectOutputItem>> fetchOutputsByHotStampNoProduksi(
    String noProduksi,
  ) async {
    try {
      final body = await api.getJson(
        '/api/production/hot-stamp/$noProduksi/outputs/reject',
      );
      final List<dynamic> data = body['data'] ?? [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => RejectOutputItem.fromJson(e))
          .where((o) => o.noReject.isNotEmpty)
          .toList();
    } on ApiException catch (e) {
      throw Exception(_friendlyError(e, 'Gagal fetch output reject hot stamp'));
    }
  }

  Future<List<RejectOutputItem>> fetchOutputsByKeyFittingNoProduksi(
    String noProduksi,
  ) async {
    try {
      final body = await api.getJson(
        '/api/production/key-fitting/$noProduksi/outputs/reject',
      );
      final List<dynamic> data = body['data'] ?? [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => RejectOutputItem.fromJson(e))
          .where((o) => o.noReject.isNotEmpty)
          .toList();
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal fetch output reject pasang kunci'),
      );
    }
  }

  Future<List<RejectOutputItem>> fetchOutputsBySpannerNoProduksi(
    String noProduksi,
  ) async {
    try {
      final body = await api.getJson(
        '/api/production/spanner/$noProduksi/outputs/reject',
      );
      final List<dynamic> data = body['data'] ?? [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => RejectOutputItem.fromJson(e))
          .where((o) => o.noReject.isNotEmpty)
          .toList();
    } on ApiException catch (e) {
      throw Exception(_friendlyError(e, 'Gagal fetch output reject spanner'));
    }
  }

  Future<List<RejectOutputItem>> fetchOutputsBySortirRejectNoBJSortir(
    String noBJSortir,
  ) async {
    try {
      final body = await api.getJson(
        '/api/production/sortir-reject/$noBJSortir/outputs/reject',
      );
      final List<dynamic> data = body['data'] ?? [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => RejectOutputItem.fromJson(e))
          .where((o) => o.noReject.isNotEmpty)
          .toList();
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Gagal fetch output reject sortir reject'),
      );
    }
  }

  // =======================================================================
  // PATCH /api/labels/reject/:noReject/print
  // =======================================================================
  Future<int?> markAsPrinted(String noReject) async {
    try {
      final body = await api.patchJson(
        '/api/labels/reject/${Uri.encodeComponent(noReject)}/print',
      );
      print('PATCH Mark As Printed Reject: $noReject');
      final data = body['data'];
      if (data is Map<String, dynamic>) {
        final raw = data['HasBeenPrinted'] ?? data['hasBeenPrinted'];
        if (raw is num) return raw.toInt();
        if (raw != null) return int.tryParse('$raw');
      }
      return null;
    } on ApiException catch (e) {
      throw Exception(_friendlyError(e, 'Gagal mark as printed reject'));
    }
  }

  // =======================================================================
  // PATCH /api/labels/reject/:noReject/reset-print
  // =======================================================================
  Future<int?> resetPrintStatus(String noReject) async {
    try {
      final body = await api.patchJson(
        '/api/labels/reject/${Uri.encodeComponent(noReject)}/reset-print',
      );
      final data = body['data'];
      if (data is Map<String, dynamic>) {
        final raw = data['HasBeenPrinted'] ?? data['hasBeenPrinted'];
        if (raw is num) return raw.toInt();
        if (raw != null) return int.tryParse('$raw');
      }
      return null;
    } on ApiException catch (e) {
      throw Exception(_friendlyError(e, 'Gagal reset status print reject'));
    }
  }

  // =======================================================================
  // GET /api/labels/reject/partials/:noreject
  // =======================================================================
  Future<RejectPartialInfo> fetchPartialInfo({
    required String noReject,
  }) async {
    // 🟢 TAMBAHAN: Validasi noReject tidak kosong
    if (noReject.trim().isEmpty) {
      throw Exception('NoReject tidak boleh kosong');
    }

    try {
      final body = await api.getJson(
        '/api/labels/reject/partials/${Uri.encodeComponent(noReject)}',
      );

      return RejectPartialInfo.fromEnvelope(body);
    } on ApiException catch (e) {
      throw Exception(
        _friendlyError(e, 'Failed to fetch reject partial info'),
      );
    }
  }
}
