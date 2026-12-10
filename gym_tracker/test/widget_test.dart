import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_catalog.dart';
import 'package:gym_tracker/models/workout.dart';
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
}
