import '../data/exercise_catalog.dart';
import '../models/workout.dart';

class ExercisePr {
  final String exerciseName;
  final String muscleGroup;
  final double maxWeight;
  final int maxWeightReps;
  final DateTime maxWeightDateLocal;
  final double bestEstimated1Rm;
  final double best1RmWeight;
  final int best1RmReps;
  final DateTime best1RmDateLocal;
  final int sessionsCount;

  const ExercisePr({
    required this.exerciseName,
    required this.muscleGroup,
    required this.maxWeight,
    required this.maxWeightReps,
    required this.maxWeightDateLocal,
    required this.bestEstimated1Rm,
    required this.best1RmWeight,
    required this.best1RmReps,
    required this.best1RmDateLocal,
    required this.sessionsCount,
  });
}

class ExerciseProgressPoint {
  final DateTime dateLocal;
  final double maxWeight;
  final double estimated1Rm;
  final double volume;

  const ExerciseProgressPoint({
    required this.dateLocal,
    required this.maxWeight,
    required this.estimated1Rm,
    required this.volume,
  });
}

class MuscleGroupVolume {
  final String muscleGroup;
  final int completedSets;
  final double totalVolume;

  const MuscleGroupVolume({
    required this.muscleGroup,
    required this.completedSets,
    required this.totalVolume,
  });
}

class WeeklyStreakStats {
  final int currentStreakWeeks;
  final int bestStreakWeeks;
  final int workoutsThisWeek;
  final int totalWorkouts;

  const WeeklyStreakStats({
    required this.currentStreakWeeks,
    required this.bestStreakWeeks,
    required this.workoutsThisWeek,
    required this.totalWorkouts,
  });
}

class _PrAccumulator {
  String displayName;
  double maxWeight = 0;
  int maxWeightReps = 0;
  DateTime maxWeightDateLocal;
  double best1Rm = 0;
  double best1RmWeight = 0;
  int best1RmReps = 0;
  DateTime best1RmDateLocal;
  int sessionsCount = 0;

  _PrAccumulator(this.displayName, DateTime initialDate)
      : maxWeightDateLocal = initialDate,
        best1RmDateLocal = initialDate;
}

class _MuscleAccumulator {
  int sets = 0;
  double volume = 0;
}

class WorkoutAnalyticsService {
  /// Estimativa de 1RM: Epley até 10 reps e Brzycki (teto em 15 reps) para evitar superestimativa
  static double estimateOneRepMax(double weight, int reps) {
    if (weight <= 0 || reps <= 0) return 0.0;
    if (reps == 1) return weight;
    if (reps <= 10) {
      return weight * (1.0 + (reps / 30.0));
    }
    final int cappedReps = reps > 15 ? 15 : reps;
    return weight * (36.0 / (37.0 - cappedReps));
  }

  /// Normaliza uma data local para a segunda-feira daquela semana em UTC (imune a horário de verão)
  static DateTime _weekStartKey(DateTime localDate) {
    final dayOnly = DateTime.utc(localDate.year, localDate.month, localDate.day);
    return dayOnly.subtract(Duration(days: dayOnly.weekday - 1));
  }

  /// Calcula streak semanal (semanas consecutivas com treino) e frequência da semana atual
  static WeeklyStreakStats computeWeeklyStreak(
    List<WorkoutSession> history, {
    DateTime? now,
  }) {
    if (history.isEmpty) {
      return const WeeklyStreakStats(
        currentStreakWeeks: 0,
        bestStreakWeeks: 0,
        workoutsThisWeek: 0,
        totalWorkouts: 0,
      );
    }

    final currentLocal = now ?? DateTime.now();
    final currentWeek = _weekStartKey(currentLocal);
    final previousWeek = currentWeek.subtract(const Duration(days: 7));

    final Set<DateTime> trainedWeeks = {};
    int workoutsThisWeek = 0;

    for (final session in history) {
      final weekKey = _weekStartKey(session.localDate);
      trainedWeeks.add(weekKey);
      if (weekKey == currentWeek) {
        workoutsThisWeek++;
      }
    }

    // Streak ativa: considera a semana atual ou a imediatamente anterior (para não zerar na segunda cedo)
    int currentStreak = 0;
    DateTime? cursor;
    if (trainedWeeks.contains(currentWeek)) {
      cursor = currentWeek;
    } else if (trainedWeeks.contains(previousWeek)) {
      cursor = previousWeek;
    }

    while (cursor != null && trainedWeeks.contains(cursor)) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 7));
    }

    // Melhor sequência histórica de semanas seguidas
    final sortedWeeks = trainedWeeks.toList()..sort();
    int bestStreak = 0;
    int run = 0;
    DateTime? lastWeek;
    for (final w in sortedWeeks) {
      if (lastWeek == null || w.difference(lastWeek).inDays == 7) {
        run++;
      } else {
        run = 1;
      }
      if (run > bestStreak) bestStreak = run;
      lastWeek = w;
    }

    return WeeklyStreakStats(
      currentStreakWeeks: currentStreak,
      bestStreakWeeks: bestStreak,
      workoutsThisWeek: workoutsThisWeek,
      totalWorkouts: history.length,
    );
  }

  /// Calcula séries válidas e tonelagem por grupo muscular nos últimos 7 dias
  static List<MuscleGroupVolume> computeMuscleGroupVolumeLast7Days(
    List<WorkoutSession> history, {
    DateTime? now,
  }) {
    final currentLocal = now ?? DateTime.now();
    final cutoff = DateTime(
      currentLocal.year,
      currentLocal.month,
      currentLocal.day,
    ).subtract(const Duration(days: 6));

    final Map<String, _MuscleAccumulator> byGroup = {};

    for (final session in history) {
      final d = session.localDate;
      final sessionDay = DateTime(d.year, d.month, d.day);
      if (sessionDay.isBefore(cutoff)) continue;

      for (final ex in session.exercises) {
        int validSets = 0;
        double exVolume = 0;
        for (final s in ex.sets) {
          if (s.isCompleted) {
            validSets++;
            exVolume += s.weight * s.reps;
          }
        }
        if (validSets == 0) continue;

        final group = ExerciseCatalog.detectBodyPart(ex.name);
        final acc = byGroup.putIfAbsent(group, _MuscleAccumulator.new);
        acc.sets += validSets;
        acc.volume += exVolume;
      }
    }

    final List<MuscleGroupVolume> result = byGroup.entries
        .map(
          (e) => MuscleGroupVolume(
            muscleGroup: e.key,
            completedSets: e.value.sets,
            totalVolume: e.value.volume,
          ),
        )
        .toList();

    result.sort((a, b) {
      final byVol = b.totalVolume.compareTo(a.totalVolume);
      if (byVol != 0) return byVol;
      return b.completedSets.compareTo(a.completedSets);
    });

    return result;
  }

  /// Detecta automaticamente PRs (maior carga e maior 1RM estimado) por exercício
  static List<ExercisePr> computeExercisePrs(List<WorkoutSession> history) {
    final Map<String, _PrAccumulator> map = {};

    // Percorre do mais antigo para o mais recente para manter o nome mais atual
    final chronological = List<WorkoutSession>.from(history)
      ..sort((a, b) => a.dateUtc.compareTo(b.dateUtc));

    for (final session in chronological) {
      final localDate = session.localDate;
      final Set<String> seenInSession = {};

      for (final ex in session.exercises) {
        final display = ex.name.trim();
        final key = display.toLowerCase();
        if (key.isEmpty) continue;

        bool hasCompletedWithLoad = false;
        for (final s in ex.sets) {
          if (!s.isCompleted || s.weight <= 0 || s.reps <= 0) continue;
          hasCompletedWithLoad = true;

          final acc = map.putIfAbsent(
            key,
            () => _PrAccumulator(display, localDate),
          );
          acc.displayName = display;

          final est1Rm = estimateOneRepMax(s.weight, s.reps);
          if (s.weight > acc.maxWeight ||
              (s.weight == acc.maxWeight && s.reps > acc.maxWeightReps)) {
            acc.maxWeight = s.weight;
            acc.maxWeightReps = s.reps;
            acc.maxWeightDateLocal = localDate;
          }
          if (est1Rm > acc.best1Rm) {
            acc.best1Rm = est1Rm;
            acc.best1RmWeight = s.weight;
            acc.best1RmReps = s.reps;
            acc.best1RmDateLocal = localDate;
          }
        }

        if (hasCompletedWithLoad && seenInSession.add(key)) {
          map[key]!.sessionsCount++;
        }
      }
    }

    final prs = map.values
        .where((a) => a.maxWeight > 0)
        .map(
          (a) => ExercisePr(
            exerciseName: a.displayName,
            muscleGroup: ExerciseCatalog.detectBodyPart(a.displayName),
            maxWeight: a.maxWeight,
            maxWeightReps: a.maxWeightReps,
            maxWeightDateLocal: a.maxWeightDateLocal,
            bestEstimated1Rm: a.best1Rm,
            best1RmWeight: a.best1RmWeight,
            best1RmReps: a.best1RmReps,
            best1RmDateLocal: a.best1RmDateLocal,
            sessionsCount: a.sessionsCount,
          ),
        )
        .toList();

    prs.sort((a, b) {
      final by1Rm = b.bestEstimated1Rm.compareTo(a.bestEstimated1Rm);
      if (by1Rm != 0) return by1Rm;
      return b.maxWeight.compareTo(a.maxWeight);
    });

    return prs;
  }

  /// Retorna a curva cronológica de carga máxima e 1RM estimado de um exercício específico
  static List<ExerciseProgressPoint> computeExerciseProgression(
    List<WorkoutSession> history,
    String exerciseName,
  ) {
    final target = exerciseName.trim().toLowerCase();
    if (target.isEmpty) return const [];

    final chronological = List<WorkoutSession>.from(history)
      ..sort((a, b) => a.dateUtc.compareTo(b.dateUtc));

    final List<ExerciseProgressPoint> points = [];

    for (final session in chronological) {
      double sessionMaxWeight = 0;
      double sessionBest1Rm = 0;
      double sessionVolume = 0;

      for (final ex in session.exercises) {
        if (ex.name.trim().toLowerCase() != target) continue;
        for (final s in ex.sets) {
          if (!s.isCompleted || s.weight <= 0 || s.reps <= 0) continue;
          if (s.weight > sessionMaxWeight) sessionMaxWeight = s.weight;
          final est1Rm = estimateOneRepMax(s.weight, s.reps);
          if (est1Rm > sessionBest1Rm) sessionBest1Rm = est1Rm;
          sessionVolume += s.weight * s.reps;
        }
      }

      if (sessionMaxWeight > 0) {
        points.add(
          ExerciseProgressPoint(
            dateLocal: session.localDate,
            maxWeight: sessionMaxWeight,
            estimated1Rm: sessionBest1Rm,
            volume: sessionVolume,
          ),
        );
      }
    }

    return points;
  }

  /// Gera resumo conciso do histórico recente e PRs para enriquecer os prompts da IA
  static String buildAiContextSummary(
    List<WorkoutSession> history, {
    int maxRecentSessions = 5,
    int maxPrs = 8,
  }) {
    if (history.isEmpty) {
      return 'Histórico recente: ainda não há treinos concluídos registrados.';
    }

    final streak = computeWeeklyStreak(history);
    final groups = computeMuscleGroupVolumeLast7Days(history);
    final prs = computeExercisePrs(history);

    final buffer = StringBuffer();
    buffer.writeln(
      'Consistência: ${streak.currentStreakWeeks} semana(s) consecutiva(s) ativa(s), '
      '${streak.workoutsThisWeek} treino(s) nesta semana, ${streak.totalWorkouts} no total.',
    );

    if (groups.isNotEmpty) {
      final groupSummary = groups
          .map((g) => '${g.muscleGroup} (${g.completedSets} séries)')
          .join(', ');
      buffer.writeln('Volume dos últimos 7 dias por grupo: $groupSummary.');
    }

    final recent = List<WorkoutSession>.from(history)
      ..sort((a, b) => b.dateUtc.compareTo(a.dateUtc));
    buffer.writeln('Últimos treinos realizados:');
    for (final s in recent.take(maxRecentSessions)) {
      final d = s.localDate;
      final dateStr =
          '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
      final exNames = s.exercises.take(4).map((e) => e.name).join(', ');
      buffer.writeln(
        '- $dateStr | ${s.name} (${s.totalVolume.round()} kg): $exNames',
      );
    }

    if (prs.isNotEmpty) {
      buffer.writeln('Recordes pessoais (PRs / 1RM estimado):');
      for (final pr in prs.take(maxPrs)) {
        buffer.writeln(
          '- ${pr.exerciseName}: máx ${pr.maxWeight.toStringAsFixed(1)} kg x ${pr.maxWeightReps} '
          '(1RM est. ${pr.bestEstimated1Rm.toStringAsFixed(1)} kg)',
        );
      }
    }

    return buffer.toString().trim();
  }
}
