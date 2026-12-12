import 'package:flutter/foundation.dart';

import '../network/api_client.dart';
import '../services/permission_storage.dart';
import '../services/permission_rules.dart';

class PermissionViewModel extends ChangeNotifier {
  List<String> _permissions = [];

  List<String> get permissions => List.unmodifiable(_permissions);

  Future<void> loadPermissions() async {
    _permissions = await PermissionStorage.getPermissions();
    notifyListeners();
  }

  /// Muat ulang permission dari server lalu simpan ke storage — supaya
  /// perubahan grant di database (mis. permission baru yang diberikan
  /// lewat Master Permission) langsung berlaku setelah aplikasi dibuka
  /// ulang, tanpa harus login ulang. Kegagalan (offline/token kedaluwarsa)
  /// diam-diam mempertahankan daftar tersimpan.
  Future<void> refreshFromServer() async {
    try {
      final res = await ApiClient().getJson('/api/auth/me');
      final raw = res['permissions'];
      if (raw is! List) return;
      final perms = raw.map((e) => e.toString()).toList();
      await PermissionStorage.savePermissions(perms);
      _permissions = perms;
      notifyListeners();
    } catch (_) {
      // Pertahankan daftar tersimpan apa adanya.
    }
  }

  bool can(String code) => PermissionRules.allows(_permissions, code);

  void clear() {
    _permissions.clear();
    notifyListeners();
  }
}
