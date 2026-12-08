import '../../../core/network/api_client.dart';
import '../model/kpi.dart';

/// `/api/kpi`: KPI bulan berjalan s.d. [tanggal] (YYYY-MM-DD), atau rentang
/// bebas `from`–`to` bila keduanya diberikan.
class KpiRepository {
  final ApiClient api;
  const KpiRepository({required this.api});

  Future<KpiResult> load(String tanggal) => _fetch({'tanggal': tanggal});

  Future<KpiResult> loadRange(String from, String to) =>
      _fetch({'from': from, 'to': to});

  Future<KpiResult> _fetch(Map<String, String> query) async {
    final data = await api.getJson('/api/kpi', query: query);
    final body = data['data'];
    if (body is! Map<String, dynamic>) {
      throw ApiException(0, 'Format KPI tidak sesuai.');
    }
    return KpiResult.fromJson(body);
  }
}
