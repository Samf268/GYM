typedef JsonMap = Map<String, dynamic>;

class SetLog {
  bool isCompleted;
  double weight;
  int reps;

  SetLog({
    required this.isCompleted,
    required this.weight,
    required this.reps,
  });

  SetLog copyWith({
    bool? isCompleted,
    double? weight,
    int? reps,
  }) {
    return SetLog(
      isCompleted: isCompleted ?? this.isCompleted,
      weight: weight ?? this.weight,
      reps: reps ?? this.reps,
    );
  }

  JsonMap toMap() => {
        'isCompleted': isCompleted,
        'weight': weight,
        'reps': reps,
      };

  factory SetLog.fromMap(Map raw) {
    final bool done =
        raw['isCompleted'] == true || raw['isCompleted'] == 'true';
    final double parsedWeight = double.tryParse(
          raw['weight']?.toString().replaceAll(',', '.') ?? '0',
        ) ??
        0.0;
    final int parsedReps = int.tryParse(raw['reps']?.toString() ?? '0') ?? 0;

    return SetLog(
      isCompleted: done,
      weight: parsedWeight,
      reps: parsedReps,
    );
  }
}

class ExerciseLog {
  String name;
  List<SetLog> sets;

  ExerciseLog({
    required this.name,
    required this.sets,
  });

  double get totalVolume {
    double sum = 0.0;
    for (final s in sets) {
      if (s.isCompleted) {
        sum += s.weight * s.reps;
      }
    }
    return sum;
  }

  int get completedSetsCount => sets.where((s) => s.isCompleted).length;

  JsonMap toMap() => {
        'name': name,
        'sets': sets.map((s) => s.toMap()).toList(),
      };

  factory ExerciseLog.fromMap(Map raw) {
    final List<SetLog> parsedSets = [];
    if (raw['sets'] is List) {
      for (final item in (raw['sets'] as List)) {
        if (item is Map) {
          parsedSets.add(SetLog.fromMap(item));
        }
      }
    }
    return ExerciseLog(
      name: raw['name']?.toString() ?? 'Exercício',
      sets: parsedSets,
    );
  }
}

class WorkoutSession {
  final String id;
  final String name;
  final DateTime dateUtc;
  final DateTime updatedAtUtc;
  final String userUid;
  final int calories;
  final int durationMinutes;
  final List<ExerciseLog> exercises;
  final bool isSynced;

  const WorkoutSession({
    required this.id,
    required this.name,
    required this.dateUtc,
    required this.updatedAtUtc,
    required this.userUid,
    required this.calories,
    required this.durationMinutes,
    required this.exercises,
    this.isSynced = false,
  });

  String get dateIso => dateUtc.toUtc().toIso8601String();
  String get updatedAtIso => updatedAtUtc.toUtc().toIso8601String();
  DateTime get localDate => dateUtc.toLocal();

  String get legacyDedupeKey =>
      '${dateUtc.millisecondsSinceEpoch}_${_stableSlug(name)}';

  bool get isLegacyLocalId => id.startsWith('legacy_');

  double get totalVolume =>
      exercises.fold(0.0, (sum, ex) => sum + ex.totalVolume);

  int get completedSetsCount =>
      exercises.fold(0, (sum, ex) => sum + ex.completedSetsCount);

  WorkoutSession copyWith({
    String? id,
    String? name,
    DateTime? dateUtc,
    DateTime? updatedAtUtc,
    String? userUid,
    int? calories,
    int? durationMinutes,
    List<ExerciseLog>? exercises,
    bool? isSynced,
  }) {
    return WorkoutSession(
      id: id ?? this.id,
      name: name ?? this.name,
      dateUtc: dateUtc ?? this.dateUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      userUid: userUid ?? this.userUid,
      calories: calories ?? this.calories,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      exercises: exercises ?? this.exercises,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  JsonMap toLocalMap() => {
        'id': id,
        'name': name,
        'dateIso': dateIso,
        'updatedAtIso': updatedAtIso,
        'userUid': userUid,
        'calories': calories,
        'durationMinutes': durationMinutes,
        'exercises': exercises.map((e) => e.toMap()).toList(),
        'isSynced': isSynced,
      };

  JsonMap toFirestoreMap() => {
        'id': id,
        'name': name,
        'dateIso': dateIso,
        'updatedAtIso': updatedAtIso,
        'userUid': userUid,
        'calories': calories,
        'durationMinutes': durationMinutes,
        'exercises': exercises.map((e) => e.toMap()).toList(),
      };

  factory WorkoutSession.fromMap(
    Map raw, {
    String? fallbackId,
    bool defaultSynced = false,
  }) {
    final String parsedName = raw['name']?.toString() ?? 'Treino';
    final DateTime parsedDate = _parseUtcDate(raw['dateIso']) ??
        DateTime.now().toUtc();
    final DateTime parsedUpdated =
        _parseUtcDate(raw['updatedAtIso']) ?? parsedDate;

    final String rawId = (raw['id']?.toString() ?? '').trim();
    final String resolvedId = rawId.isNotEmpty
        ? rawId
        : (fallbackId != null && fallbackId.trim().isNotEmpty)
            ? fallbackId.trim()
            : 'legacy_${parsedDate.millisecondsSinceEpoch}_${_stableSlug(parsedName)}';

    final List<ExerciseLog> parsedExercises = [];
    if (raw['exercises'] is List) {
      for (final item in (raw['exercises'] as List)) {
        if (item is Map) {
          parsedExercises.add(ExerciseLog.fromMap(item));
        }
      }
    }

    return WorkoutSession(
      id: resolvedId,
      name: parsedName,
      dateUtc: parsedDate,
      updatedAtUtc: parsedUpdated,
      userUid: raw['userUid']?.toString() ?? 'default',
      calories: int.tryParse(raw['calories']?.toString() ?? '0') ?? 0,
      durationMinutes:
          int.tryParse(raw['durationMinutes']?.toString() ?? '0') ?? 0,
      exercises: parsedExercises,
      isSynced: raw['isSynced'] == true || defaultSynced,
    );
  }

  static DateTime? _parseUtcDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc();
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      return parsed?.toUtc();
    }
    try {
      final dynamic dt = (value as dynamic).toDate();
      if (dt is DateTime) return dt.toUtc();
    } catch (_) {}
    return null;
  }

  static String _stableSlug(String input) {
    final lower = input.trim().toLowerCase();
    final cleaned = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return cleaned.isEmpty ? 'treino' : cleaned;
  }
}
