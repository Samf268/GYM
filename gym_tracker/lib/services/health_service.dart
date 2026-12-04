import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

class HealthService {
  static final Health _health = Health();

  static final List<HealthDataType> _types = [
    HealthDataType.WORKOUT,
    HealthDataType.TOTAL_CALORIES_BURNED,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.STEPS,
  ];

  static final List<HealthDataAccess> _permissions = [
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ_WRITE,
    HealthDataAccess.READ,
  ];

  /// Configura e solicita permissão ao Google Health Connect
  static Future<bool> requestPermissions() async {
    if (kIsWeb) return false;

    try {
      await _health.configure();
      
      bool? hasPermissions = await _health.hasPermissions(_types, permissions: _permissions);
      if (hasPermissions != true) {
        bool authorized = await _health.requestAuthorization(_types, permissions: _permissions);
        return authorized;
      }
      return true;
    } catch (e) {
      debugPrint('Erro ao solicitar permissões do Health Connect: $e');
      return false;
    }
  }

  /// Grava a sessão de musculação com as calorias calculadas pela IA no Google Health Connect
  static Future<bool> saveWorkout({
    required String title,
    required DateTime startTime,
    required DateTime endTime,
    required int caloriesBurned,
  }) async {
    if (kIsWeb) return false;

    try {
      await _health.configure();

      bool? hasPerms = await _health.hasPermissions(_types, permissions: _permissions);
      if (hasPerms != true) {
        await _health.requestAuthorization(_types, permissions: _permissions);
      }

      if (endTime.difference(startTime).inSeconds < 60) {
        startTime = endTime.subtract(const Duration(minutes: 1));
      }

      final int estimatedCalories = caloriesBurned > 0 ? caloriesBurned : 50;

      // 1. Grava explicitamente as calorias ativas no intervalo do treino
      try {
        await _health.writeHealthData(
          value: estimatedCalories.toDouble(),
          type: HealthDataType.ACTIVE_ENERGY_BURNED,
          startTime: startTime,
          endTime: endTime,
          unit: HealthDataUnit.KILOCALORIE,
        );
      } catch (e) {
        debugPrint('Aviso ao gravar calorias isoladas: $e');
      }

      // 2. Grava a sessão de treino com as calorias da IA acopladas
      bool success = await _health.writeWorkoutData(
        activityType: HealthWorkoutActivityType.STRENGTH_TRAINING,
        title: title,
        start: startTime,
        end: endTime,
        totalEnergyBurned: estimatedCalories,
        totalEnergyBurnedUnit: HealthDataUnit.KILOCALORIE,
      );

      // 3. Fallback caso o aparelho bloqueie o totalEnergyBurned
      if (!success) {
        success = await _health.writeWorkoutData(
          activityType: HealthWorkoutActivityType.STRENGTH_TRAINING,
          title: title,
          start: startTime,
          end: endTime,
        );
      }

      return success;
    } catch (e) {
      debugPrint('Erro ao exportar treino para o Google Health: $e');
      return false;
    }
  }

  /// Busca o total de passos do dia sem somar aplicativos duplicados
  static Future<int> getTodaySteps() async {
    if (kIsWeb) return 0;

    try {
      await _health.configure();
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);

      // Busca os registos detalhados de passos de hoje
      List<HealthDataPoint> points = await _health.getHealthDataFromTypes(
        types: [HealthDataType.STEPS],
        startTime: midnight,
        endTime: now,
      );

      if (points.isEmpty) {
        int? fallbackSteps = await _health.getTotalStepsInInterval(midnight, now);
        return fallbackSteps ?? 0;
      }

      // Remove registos idênticos duplicados
      points = _health.removeDuplicates(points);

      // Agrupa o total de passos por aplicativo de origem (para não somar Fitbit + Google Fit + Samsung Health)
      final Map<String, int> stepsBySource = {};

      for (final p in points) {
        final String source = (p.sourceName.isNotEmpty ? p.sourceName : p.sourceId).toLowerCase();
        int val = 0;

        if (p.value is NumericHealthValue) {
          val = (p.value as NumericHealthValue).numericValue.round();
        } else {
          val = int.tryParse(p.value.toString()) ?? 0;
        }

        stepsBySource[source] = (stepsBySource[source] ?? 0) + val;
      }

      debugPrint('Passos por fonte no Health Connect: $stepsBySource');

      // 1ª Prioridade: Se o Fitbit tiver enviado passos hoje, usa exatamente o valor do Fitbit
      for (final entry in stepsBySource.entries) {
        if (entry.key.contains('fitbit')) {
          return entry.value;
        }
      }

      // 2ª Prioridade: Google Fit
      for (final entry in stepsBySource.entries) {
        if (entry.key.contains('fitness') || entry.key.contains('google')) {
          return entry.value;
        }
      }

      // 3ª Prioridade: Samsung Health
      for (final entry in stepsBySource.entries) {
        if (entry.key.contains('shealth') || entry.key.contains('samsung')) {
          return entry.value;
        }
      }

      // Caso seja outra fonte única, retorna a primeira sem somar fontes diferentes
      return stepsBySource.values.first;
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