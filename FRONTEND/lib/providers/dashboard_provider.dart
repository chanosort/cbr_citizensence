import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/api_service.dart';

class DashboardProvider extends ChangeNotifier {
  DashboardProvider(this._api);
  final ApiService _api;

  DashboardData? data;
  CitizenDashboardStats? citizenStats;
  int citizenChartDays = 14;
  bool loading = false;
  bool citizenStatsLoading = false;
  String? error;
  String? citizenStatsError;
  int _citizenRequestVersion = 0;

  Future<void> load({bool forceClear = false}) async {
    if (forceClear) {
      data = null;
    }
    loading = data == null;
    error = null;
    notifyListeners();
    try {
      data = await _api.dashboard();
    } on ApiException catch (e) {
      if (data == null) {
        error = e.message;
      }
    } catch (_) {
      if (data == null) {
        error = 'Unable to load the dashboard. Please try again.';
      }
    }
    loading = false;
    notifyListeners();
  }

  Future<void> loadCitizenStats({int? days, bool forceClear = false}) async {
    final requestVersion = ++_citizenRequestVersion;
    if (days != null) citizenChartDays = days;
    if (forceClear) citizenStats = null;
    citizenStatsLoading = citizenStats == null;
    citizenStatsError = null;
    notifyListeners();
    try {
      final result = await _api.citizenDashboardStats(days: citizenChartDays);
      if (requestVersion == _citizenRequestVersion) citizenStats = result;
    } on ApiException catch (e) {
      if (requestVersion == _citizenRequestVersion && citizenStats == null) {
        citizenStatsError = e.message;
      }
    } catch (_) {
      if (requestVersion == _citizenRequestVersion && citizenStats == null) {
        citizenStatsError = 'Unable to load your analytics. Please try again.';
      }
    }
    if (requestVersion == _citizenRequestVersion) {
      citizenStatsLoading = false;
      notifyListeners();
    }
  }
}
