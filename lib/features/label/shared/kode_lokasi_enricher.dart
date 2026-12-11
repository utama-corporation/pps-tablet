import '../../../core/network/api_client.dart';

/// Melengkapi `KodeLokasi` pada item label dari master Mapping.
///
/// Endpoint list label (`/api/labels/*`) saat ini hanya mengirim
/// `Blok` + `IdLokasi`, bukan `KodeLokasi`, sehingga kolom LOKASI di
/// tabel label belum bisa menampilkan kode lokasi (mis. sublokasi
/// `U1_A` tampil sebagai `U83`). Enricher ini mengambil peta
/// `IdLokasi -> KodeLokasi` per blok dari `/api/mapping/lokasi`
/// (endpoint yang sama dengan menu Mapping) dan mengisikannya ke item
/// yang belum punya kode — nilai dari backend selalu diprioritaskan
/// bila kelak endpoint label mengirimnya sendiri.
///
/// Hasil per blok di-cache statis selama sesi aplikasi (peta master
/// jarang berubah; restart aplikasi menyegarkannya). Kegagalan network
/// / izin diam-diam diabaikan: item dikembalikan apa adanya sehingga
/// tampilan jatuh ke gabungan `Blok+IdLokasi` seperti sebelumnya.
class KodeLokasiEnricher {
  KodeLokasiEnricher([ApiClient? api]) : _api = api ?? ApiClient();

  final ApiClient _api;

  /// "Blok|IdLokasi" -> KodeLokasi, dari master Mapping.
  static final Map<String, String> _cache = {};

  /// Blok yang sudah berhasil diambil dari master pada sesi ini.
  static final Set<String> _fetchedBloks = {};

  /// Request master yang sedang berjalan per blok (anti dobel-fetch).
  static final Map<String, Future<void>> _inflight = {};

  /// Kembalikan salinan [items] dengan `KodeLokasi` terisi dari master
  /// untuk item yang belum memilikinya. [blokOf]/[idOf] membaca kunci
  /// lokasi item, [hasKode] memeriksa kode yang sudah ada, dan
  /// [withKode] membuat salinan item dengan kode terisi.
  Future<List<T>> enrich<T>(
    List<T> items, {
    required String? Function(T) blokOf,
    required int Function(T) idOf,
    required bool Function(T) hasKode,
    required T Function(T, String) withKode,
  }) async {
    try {
      final bloks = <String>{};
      for (final item in items) {
        if (hasKode(item)) continue;
        final blok = (blokOf(item) ?? '').trim();
        if (blok.isNotEmpty) bloks.add(blok);
      }
      for (final blok in bloks) {
        await _ensureBlok(blok);
      }
      if (_cache.isEmpty) return items;

      var changed = false;
      final result = <T>[];
      for (final item in items) {
        if (hasKode(item)) {
          result.add(item);
          continue;
        }
        final key = '${(blokOf(item) ?? '').trim()}|${idOf(item)}';
        final kode = _cache[key];
        if (kode != null && kode.isNotEmpty) {
          result.add(withKode(item, kode));
          changed = true;
        } else {
          result.add(item);
        }
      }
      return changed ? result : items;
    } catch (_) {
      return items;
    }
  }

  Future<void> _ensureBlok(String blok) async {
    if (_fetchedBloks.contains(blok)) return;
    final existing = _inflight[blok];
    if (existing != null) {
      await existing;
      return;
    }
    final future = _fetchBlok(blok);
    _inflight[blok] = future;
    try {
      await future;
    } finally {
      _inflight.remove(blok);
    }
  }

  Future<void> _fetchBlok(String blok) async {
    try {
      final body = await _api.getJson(
        '/api/mapping/lokasi',
        query: {'blok': blok},
      );
      final data = body['data'];
      if (data is List) {
        for (final entry in data) {
          if (entry is! Map) continue;
          final json = Map<String, dynamic>.from(entry);
          final id =
              (json['IdLokasi'] as num?)?.toInt() ??
              int.tryParse('${json['IdLokasi']}');
          final kode =
              (json['KodeLokasi'] ?? json['kodeLokasi'])
                  ?.toString()
                  .trim() ??
              '';
          if (id != null && kode.isNotEmpty) {
            _cache['$blok|$id'] = kode;
          }
        }
      }
      _fetchedBloks.add(blok);
    } catch (_) {
      // Jangan tandai fetched: dicoba lagi pada pemanggilan berikutnya.
    }
  }
}
