import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_catalog.dart';
import 'package:gym_tracker/models/workout.dart';
import 'package:gym_tracker/services/exercise_notes_service.dart';
import 'package:gym_tracker/services/live_pr_service.dart';
import 'package:gym_tracker/services/account_service.dart';
import 'package:gym_tracker/widgets/training_tools_sheet.dart';
import 'package:gym_tracker/services/workout_analytics_service.dart';
import 'package:gym_tracker/services/ai_coach_service.dart';
import 'package:gym_tracker/services/gemini_client.dart';
import 'package:gym_tracker/services/update_service.dart';

void main() {
  group('WorkoutSession & SetLog', () {
    test('suporta cargas decimais com ponto ou vírgula e calcula volume corretamente', () {
      final s1 = SetLog.fromMap({
        'isCompleted': true,
        'weight': '22,5',
        'reps': '10',
      });
      final s2 = SetLog.fromMap({
        'isCompleted': false,
        'weight': 30.0,
        'reps': 8,
      });

      expect(s1.isCompleted, isTrue);
      expect(s1.weight, 22.5);
      expect(s1.reps, 10);

      final ex = ExerciseLog(name: 'Supino Inclinado', sets: [s1, s2]);
      expect(ex.completedSetsCount, 1);
      expect(ex.totalVolume, 225.0);
    });

    test('mantém integridade na serialização local e restauração UTC', () {
      final nowUtc = DateTime.utc(2026, 12, 10, 21, 30);
      final original = WorkoutSession(
        id: 'session-123',
        name: 'Treino de Peito',
        dateUtc: nowUtc,
        updatedAtUtc: nowUtc,
        userUid: 'uid_test',
        calories: 320,
        durationMinutes: 55,
        exercises: [
          ExerciseLog(
            name: 'Supino Reto',
            sets: [SetLog(isCompleted: true, weight: 42.5, reps: 8)],
          ),
        ],
        isSynced: false,
      );

      final restored = WorkoutSession.fromMap(original.toLocalMap());
      expect(restored.id, 'session-123');
      expect(restored.calories, 320);
      expect(restored.totalVolume, 340.0);
      expect(restored.dateUtc.isUtc, isTrue);
      expect(restored.isSynced, isFalse);
    });
  });

  group('AiCoachService.calculateBmi', () {
    test('calcula IMC e faixa corretamente', () {
      final res = AiCoachService.calculateBmi(weightKg: 77.5, heightCm: 173);
      expect(res, isNotNull);
      expect(res!.value, closeTo(25.9, 0.1));
      expect(res.category, 'Sobrepeso');
    });

    test('retorna null para medidas inválidas', () {
      expect(AiCoachService.calculateBmi(weightKg: 0, heightCm: 173), isNull);
      expect(AiCoachService.calculateBmi(weightKg: 75, heightCm: 40), isNull);
    });
  });

  group('GeminiClient & AppUpdateService', () {
    test('remove cercas Markdown de JSON', () {
      const raw = '```json\n{"ok": true}\n```';
      expect(GeminiClient.stripCodeFences(raw), '{"ok": true}');
    });

    test('compara versões semânticas OTA corretamente', () {
      expect(AppUpdateService.isNewerVersion('1.4.3', '1.4.2'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.10.0', '1.9.9'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.4.2', '1.4.2'), isFalse);
      expect(AppUpdateService.isNewerVersion('1.4.1', '1.4.2'), isFalse);
    });
  });

  group('ExerciseCatalog', () {
    test('detecta grupo muscular corretamente e retorna alternativas sem repetir o atual', () {
      expect(ExerciseCatalog.detectBodyPart('Supino Inclinado na Máquina'), 'Peito');
      expect(ExerciseCatalog.detectBodyPart('Remada Unilateral com Halter (Serrote)'), 'Costas');
      expect(ExerciseCatalog.detectBodyPart('Crucifixo Inverso na Máquina'), 'Ombros');

      final alts = ExerciseCatalog.getFallbackAlternatives('Supino Inclinado na Máquina');
      expect(alts.length, 4);
      expect(alts, isNot(contains('Supino Inclinado na Máquina')));
    });
  });

  group('WorkoutAnalyticsService', () {
    test('calcula 1RM estimado (Epley), PRs e progressão por exercício', () {
      expect(WorkoutAnalyticsService.estimateOneRepMax(100, 1), 100.0);
      expect(
        WorkoutAnalyticsService.estimateOneRepMax(60, 10),
        closeTo(80.0, 0.01),
      );

      final s1 = WorkoutSession(
        id: 's1',
        name: 'Peito',
        dateUtc: DateTime.utc(2026, 12, 1, 20, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 1, 20, 0),
        userUid: 'u1',
        calories: 250,
        durationMinutes: 45,
        exercises: [
          ExerciseLog(
            name: 'Supino Inclinado na Máquina',
            sets: [
              SetLog(isCompleted: true, weight: 40, reps: 10),
              SetLog(isCompleted: true, weight: 45, reps: 8),
            ],
          ),
        ],
      );
      final s2 = WorkoutSession(
        id: 's2',
        name: 'Peito',
        dateUtc: DateTime.utc(2026, 12, 8, 20, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 8, 20, 0),
        userUid: 'u1',
        calories: 280,
        durationMinutes: 50,
        exercises: [
          ExerciseLog(
            name: 'Supino Inclinado na Máquina',
            sets: [
              SetLog(isCompleted: true, weight: 50, reps: 10),
            ],
          ),
        ],
      );

      final prs = WorkoutAnalyticsService.computeExercisePrs([s2, s1]);
      expect(prs.length, 1);
      expect(prs.first.maxWeight, 50.0);
      expect(prs.first.bestEstimated1Rm, closeTo(66.67, 0.05));
      expect(prs.first.sessionsCount, 2);

      final curve = WorkoutAnalyticsService.computeExerciseProgression(
        [s2, s1],
        'Supino Inclinado na Máquina',
      );
      expect(curve.length, 2);
      expect(curve.first.maxWeight, 45.0);
      expect(curve.last.maxWeight, 50.0);
    });

    test('calcula streak semanal consecutiva e volume por grupo nos últimos 7 dias', () {
      final refNow = DateTime(2026, 12, 10, 18, 0);
      final w1 = WorkoutSession(
        id: 'w1',
        name: 'Peito',
        dateUtc: DateTime(2026, 12, 9, 19, 0).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 9, 19, 0).toUtc(),
        userUid: 'u1',
        calories: 300,
        durationMinutes: 50,
        exercises: [
          ExerciseLog(
            name: 'Supino Vertical na Máquina',
            sets: [SetLog(isCompleted: true, weight: 50, reps: 10)],
          ),
        ],
      );
      final w2 = WorkoutSession(
        id: 'w2',
        name: 'Costas',
        dateUtc: DateTime(2026, 12, 2, 19, 0).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 2, 19, 0).toUtc(),
        userUid: 'u1',
        calories: 310,
        durationMinutes: 50,
        exercises: [
          ExerciseLog(
            name: 'Remada Unilateral com Halter (Serrote)',
            sets: [SetLog(isCompleted: true, weight: 24, reps: 12)],
          ),
        ],
      );

      final streak = WorkoutAnalyticsService.computeWeeklyStreak(
        [w1, w2],
        now: refNow,
      );
      expect(streak.currentStreakWeeks, 2);
      expect(streak.bestStreakWeeks, 2);
      expect(streak.workoutsThisWeek, 1);

      final groups = WorkoutAnalyticsService.computeMuscleGroupVolumeLast7Days(
        [w1, w2],
        now: refNow,
      );
      expect(groups.length, 1);
      expect(groups.first.muscleGroup, 'Peito');
      expect(groups.first.completedSets, 1);
      expect(groups.first.totalVolume, 500.0);

      final aiCtx = WorkoutAnalyticsService.buildAiContextSummary([w1, w2]);
      expect(aiCtx, contains('Supino Vertical na Máquina'));
      expect(aiCtx, contains('1RM est.'));
    });
  });

  group('PlateCalculator', () {
    test('calcula anilhas exatas por lado para barra olímpica e barra W', () {
      final b1 = PlateCalculator.calculate(totalWeight: 85.0, barWeight: 20.0);
      expect(b1.platesPerSide, [20.0, 10.0, 2.5]);
      expect(b1.achievedWeight, 85.0);
      expect(b1.remainderWeight, 0.0);

      final b2 = PlateCalculator.calculate(totalWeight: 32.5, barWeight: 10.0);
      expect(b2.platesPerSide, [10.0, 1.25]);
      expect(b2.achievedWeight, 32.5);
      expect(b2.remainderWeight, 0.0);
    });

    test('retorna barra vazia quando carga alvo for menor ou igual à barra', () {
      final b = PlateCalculator.calculate(totalWeight: 15.0, barWeight: 20.0);
      expect(b.platesPerSide, isEmpty);
      expect(b.achievedWeight, 20.0);
    });
  });

  group('AccountService', () {
    test('limpa apenas chaves de sessão no logout preservando históricos offline por UID', () {
      const allKeys = {
        'userName',
        'userGoal',
        'active_workout_state',
        'paused_workout_seg',
        'workout_history_uid1',
        'gym_workouts_uid1',
        'theme_mode',
      };

      final cleared = AccountService.keysToClearOnSignOut(allKeys);
      expect(cleared, containsAll(['userName', 'userGoal', 'active_workout_state', 'paused_workout_seg']));
      expect(cleared, isNot(contains('workout_history_uid1')));
      expect(cleared, isNot(contains('gym_workouts_uid1')));
      expect(cleared, isNot(contains('theme_mode')));
    });

    test('remove todas as chaves do UID na exclusão de conta sem afetar outra conta', () {
      const allKeys = {
        'userName',
        'workout_history_uid1',
        'gym_workouts_uid1',
        'gym_workouts_backup_uid1',
        'workout_title_uid1_Seg',
        'assessment_done_uid1',
        'gym_enc_body_photos_uid1',
        'workout_history_uid2',
        'theme_mode',
      };

      final cleared = AccountService.keysToClearOnAccountDelete(allKeys, 'uid1');
      expect(
        cleared,
        containsAll([
          'userName',
          'workout_history_uid1',
          'gym_workouts_uid1',
          'gym_workouts_backup_uid1',
          'workout_title_uid1_Seg',
          'assessment_done_uid1',
          'gym_enc_body_photos_uid1',
        ]),
      );
      expect(cleared, isNot(contains('workout_history_uid2')));
      expect(cleared, isNot(contains('theme_mode')));
    });
  });

  group('ExerciseNotesService & LivePrTracker', () {
    test('normaliza chaves de exercício ignorando espaços extras e caixa', () {
      expect(
        ExerciseNotesService.normalizeKey('  Supino   Inclinado  '),
        'supino inclinado',
      );
    });

    test('detecta PR de carga e 1RM sem disparar falso positivo em exercício novo', () {
      final history = [
        WorkoutSession(
          id: 'h1',
          name: 'Peito',
          dateUtc: DateTime.utc(2026, 12, 1, 20, 0),
          updatedAtUtc: DateTime.utc(2026, 12, 1, 20, 0),
          userUid: 'u1',
          calories: 250,
          durationMinutes: 45,
          exercises: [
            ExerciseLog(
              name: 'Supino Inclinado',
              sets: [SetLog(isCompleted: true, weight: 50, reps: 10)],
            ),
          ],
        ),
      ];

      final tracker = LivePrTracker.fromHistory(history);

      // Exercício inédito não dispara falso PR
      expect(
        tracker.checkAndRecordSet(
          exerciseName: 'Crucifixo Máquina',
          weight: 40,
          reps: 12,
        ),
        isNull,
      );

      // Série igual ao recorde não dispara PR
      expect(
        tracker.checkAndRecordSet(
          exerciseName: 'Supino Inclinado',
          weight: 50,
          reps: 10,
        ),
        isNull,
      );

      // Bate carga e 1RM
      final hit1 = tracker.checkAndRecordSet(
        exerciseName: 'Supino Inclinado',
        weight: 52.5,
        reps: 10,
      );
      expect(hit1, isNotNull);
      expect(hit1!.type, LivePrType.both);

      // Repetir a mesma série logo em seguida não repete alerta
      expect(
        tracker.checkAndRecordSet(
          exerciseName: 'Supino Inclinado',
          weight: 52.5,
          reps: 10,
        ),
        isNull,
      );

      // Carga maior com menos reps bate só carga
      final hit2 = tracker.checkAndRecordSet(
        exerciseName: 'Supino Inclinado',
        weight: 55,
        reps: 5,
      );
      expect(hit2, isNotNull);
      expect(hit2!.type, LivePrType.maxWeight);
    });
  });
}
