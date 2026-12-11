import '../models/workout.dart';
import 'exercise_notes_service.dart';
import 'workout_analytics_service.dart';

enum LivePrType { maxWeight, estimated1Rm, both }

class LivePrHit {
  final String exerciseName;
  final LivePrType type;
  final double newWeight;
  final int newReps;
  final double newEstimated1Rm;
  final double previousWeight;
  final double previousEstimated1Rm;

  const LivePrHit({
    required this.exerciseName,
    required this.type,
    required this.newWeight,
    required this.newReps,
    required this.newEstimated1Rm,
    required this.previousWeight,
    required this.previousEstimated1Rm,
  });

  String _fmt(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String get headline {
    switch (type) {
      case LivePrType.both:
        return 'Novo PR de carga e 1RM!';
      case LivePrType.maxWeight:
        return 'Novo PR de carga!';
      case LivePrType.estimated1Rm:
        return 'Novo PR de 1RM estimado!';
    }
  }

  String get detail {
    return '$exerciseName: ${_fmt(newWeight)} kg × $newReps '
        '(1RM est. ${_fmt(newEstimated1Rm)} kg)';
  }
}

class _PrBaseline {
  double maxWeight;
  double bestEstimated1Rm;

  _PrBaseline({
    required this.maxWeight,
    required this.bestEstimated1Rm,
  });
}

class LivePrTracker {
  final Map<String, _PrBaseline> _baselines;

  LivePrTracker._(this._baselines);

  factory LivePrTracker.fromHistory(List<WorkoutSession> history) {
    final prs = WorkoutAnalyticsService.computeExercisePrs(history);
    final Map<String, _PrBaseline> map = {};
    for (final pr in prs) {
      final key = ExerciseNotesService.normalizeKey(pr.exerciseName);
      if (key.isEmpty) continue;
      map[key] = _PrBaseline(
        maxWeight: pr.maxWeight,
        bestEstimated1Rm: pr.bestEstimated1Rm,
      );
    }
    return LivePrTracker._(map);
  }

  /// Verifica se a série bateu o recorde histórico e atualiza o teto da sessão
  LivePrHit? checkAndRecordSet({
    required String exerciseName,
    required double weight,
    required int reps,
  }) {
    if (weight <= 0 || reps <= 0) return null;

    final key = ExerciseNotesService.normalizeKey(exerciseName);
    if (key.isEmpty) return null;

    final baseline = _baselines[key];
    // Primeira vez absoluta no exercício: não dispara alerta falso de PR
    if (baseline == null) return null;

    final double new1Rm = WorkoutAnalyticsService.estimateOneRepMax(weight, reps);
    final bool beatWeight = weight > baseline.maxWeight + 0.001;
    final bool beat1Rm = new1Rm > baseline.bestEstimated1Rm + 0.05;

    if (!beatWeight && !beat1Rm) return null;

    final double prevWeight = baseline.maxWeight;
    final double prev1Rm = baseline.bestEstimated1Rm;

    if (beatWeight) baseline.maxWeight = weight;
    if (beat1Rm) baseline.bestEstimated1Rm = new1Rm;

    final LivePrType type = (beatWeight && beat1Rm)
        ? LivePrType.both
        : (beatWeight ? LivePrType.maxWeight : LivePrType.estimated1Rm);

    return LivePrHit(
      exerciseName: exerciseName.trim(),
      type: type,
      newWeight: weight,
      newReps: reps,
      newEstimated1Rm: new1Rm,
      previousWeight: prevWeight,
      previousEstimated1Rm: prev1Rm,
    );
  }
}
