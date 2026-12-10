import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HealthService {
  static final Health _health = Health();

  static const String _prefSyncWorkouts = 'health_sync_workouts_enabled';
  static const String _prefWriteEstimatedCalories =
      'health_write_estimated_calories';
  static const String _prefStepsSource = 'health_preferred_steps_source';

  static const Map<String, String> stepsSourceLabels = {
    'auto': 'Automático (maior fonte única)',
    'fitbit': 'Fitbit',
    'google_fit': 'Google Fit',
    'samsung': 'Samsung Health',
  };

  /// Tipos exatamente alinhados às permissões declaradas no AndroidManifest.xml
  static final List<HealthDataType> _types = [
    HealthDataType.WORKOUT,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.STEPS,
  ];

  static final List<HealthDataAccess> _permissions = [
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ,
  ];

  static Future<bool> isWorkoutSyncEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefSyncWorkouts) ?? true;
  }

  static Future<void> setWorkoutSyncEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefSyncWorkouts, enabled);
  }

  /// Por padrão, desativado para não misturar calorias estimadas por IA com medições reais
  static Future<bool> isEstimatedCaloriesEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefWriteEstimatedCalories) ?? false;
  }

  static Future<void> setEstimatedCaloriesEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefWriteEstimatedCalories, enabled);
  }

  static Future<String> getPreferredStepsSource() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefStepsSource) ?? 'auto';
    return stepsSourceLabels.containsKey(saved) ? saved : 'auto';
  }

  static Future<void> setPreferredStepsSource(String sourceKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefStepsSource, sourceKey);
  }

  /// Configura e solicita permissão ao Google Health Connect
  static Future<bool> requestPermissions() async {
    if (kIsWeb) return false;

    try {
      await _health.configure();

      final bool? hasPerms =
          await _health.hasPermissions(_types, permissions: _permissions);
      if (hasPerms != true) {
        return await _health.requestAuthorization(
          _types,
          permissions: _permissions,
        );
      }
      return true;
    } catch (e) {
      debugPrint('Erro ao solicitar permissões do Health Connect: $e');
      return false;
    }
  }

  /// Grava a sessão de musculação no Health Connect (sem duplicar calorias nem inventar valor fixo)
  static Future<bool> saveWorkout({
    required String title,
    required DateTime startTime,
    required DateTime endTime,
    required int caloriesBurned,
  }) async {
    if (kIsWeb) return false;
    if (!await isWorkoutSyncEnabled()) return false;

    try {
      await _health.configure();

      final bool? hasPerms =
          await _health.hasPermissions(_types, permissions: _permissions);
      if (hasPerms != true) {
        return false;
      }

      if (endTime.difference(startTime).inSeconds < 60) {
        startTime = endTime.subtract(const Duration(minutes: 1));
      }

      final bool includeCalories =
          await isEstimatedCaloriesEnabled() && caloriesBurned > 0;

      bool success = includeCalories
          ? await _health.writeWorkoutData(
              activityType: HealthWorkoutActivityType.STRENGTH_TRAINING,
              title: title,
              start: startTime,
              end: endTime,
              totalEnergyBurned: caloriesBurned,
              totalEnergyBurnedUnit: HealthDataUnit.KILOCALORIE,
            )
          : await _health.writeWorkoutData(
              activityType: HealthWorkoutActivityType.STRENGTH_TRAINING,
              title: title,
              start: startTime,
              end: endTime,
            );

      if (!success && includeCalories) {
        success = await _health.writeWorkoutData(
          activityType: HealthWorkoutActivityType.STRENGTH_TRAINING,
          title: title,
          start: startTime,
          end: endTime,
        );
      }

      return success;
    } catch (e) {
      debugPrint('Erro ao exportar treino para o Google Health Connect: $e');
      return false;
    }
  }

  /// Busca o total de passos do dia usando a fonte configurada (sem somar apps duplicados)
  static Future<int> getTodaySteps() async {
    if (kIsWeb) return 0;

    try {
      await _health.configure();
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);

      List<HealthDataPoint> points = await _health.getHealthDataFromTypes(
        types: [HealthDataType.STEPS],
        startTime: midnight,
        endTime: now,
      );

      if (points.isEmpty) {
        return await _health.getTotalStepsInInterval(midnight, now) ?? 0;
      }

      points = _health.removeDuplicates(points);

      final Map<String, int> stepsBySource = {};
      for (final p in points) {
        final String source =
            (p.sourceName.isNotEmpty ? p.sourceName : p.sourceId).toLowerCase();
        int val = 0;

        if (p.value is NumericHealthValue) {
          val = (p.value as NumericHealthValue).numericValue.round();
        } else {
          val = int.tryParse(p.value.toString()) ?? 0;
        }

        stepsBySource[source] = (stepsBySource[source] ?? 0) + val;
      }

      if (stepsBySource.isEmpty) return 0;
      debugPrint('Passos por fonte no Health Connect: $stepsBySource');

      final preferred = await getPreferredStepsSource();
      int? pickByTokens(List<String> tokens) {
        for (final entry in stepsBySource.entries) {
          if (tokens.any((t) => entry.key.contains(t))) {
            return entry.value;
          }
        }
        return null;
      }

      if (preferred == 'fitbit') {
        final v = pickByTokens(const ['fitbit']);
        if (v != null) return v;
      } else if (preferred == 'google_fit') {
        final v = pickByTokens(const ['fitness', 'google']);
        if (v != null) return v;
      } else if (preferred == 'samsung') {
        final v = pickByTokens(const ['shealth', 'samsung']);
        if (v != null) return v;
      }

      // Modo automático ou fallback: retorna a maior fonte única (nunca soma fontes duplicadas)
      int best = 0;
      for (final v in stepsBySource.values) {
        if (v > best) best = v;
      }
      return best;
    } catch (e) {
      debugPrint('Erro ao ler passos filtrados: $e');
      try {
        final now = DateTime.now();
        final midnight = DateTime(now.year, now.month, now.day);
        return await _health.getTotalStepsInInterval(midnight, now) ?? 0;
      } catch (_) {
        return 0;
      }
    }
  }
}
