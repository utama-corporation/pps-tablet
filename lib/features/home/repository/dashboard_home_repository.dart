import '../../../core/network/api_client.dart';
import '../model/dashboard_home.dart';

/// Ringkasan analytics `/api/dashboard/home`: kartu domain dengan delta,
/// tren harian, dan aktivitas hari ini untuk [range] hari s.d. kemarin.
class DashboardHomeRepository {
  final ApiClient api;
  const DashboardHomeRepository({required this.api});

  Future<DashHome> home(int range, {String? from, String? to}) async {
    final Map<String, dynamic> data;
    try {
      data = await api.getJson(
        '/api/dashboard/home',
        query: {
          'range': '$range',
          if (from != null) 'from': from,
          if (to != null) 'to': to,
        },
      );
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(0, 'Ringkasan dashboard belum dapat dimuat.');
    }
    final body = data['data'];
    if (body is! Map<String, dynamic>) {
      throw ApiException(0, 'Format ringkasan dashboard tidak sesuai.');
    }
    return DashHome(body);
  }

  /// Payload Scheduler satu area untuk [date] (`YYYY-MM-DD`): `entries`
  /// (dengan field `published`), `conflicts`, `canManage`. Dipakai ringkasan
  /// jadwal hari ini di Dashboard; area tanpa izin melempar ApiException
  /// dan pemanggil mengabaikannya.
  Future<Map<String, dynamic>> schedulerDay(String area, String date) async {
    final data = await api.getJson(
      '/api/scheduler/$area',
      query: {'date': date},
    );
    final body = data['data'];
    if (body is! Map<String, dynamic>) {
      throw ApiException(0, 'Format jadwal tidak sesuai.');
    }
    return body;
  }
}
