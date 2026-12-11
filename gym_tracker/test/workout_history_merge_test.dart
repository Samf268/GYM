import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/models/workout.dart';
import 'package:gym_tracker/services/gemini_client.dart';
import 'package:gym_tracker/services/workout_analytics_service.dart';
import 'package:gym_tracker/services/workout_history_service.dart';

WorkoutSession _session({
  required String id,
  required String name,
  required DateTime dateUtc,
  required DateTime updatedAtUtc,
  int calories = 250,
  bool isSynced = true,
}) {
  return WorkoutSession(
    id: id,
    name: name,
    dateUtc: dateUtc,
    updatedAtUtc: updatedAtUtc,
    userUid: 'u1',
    calories: calories,
    durationMinutes: 45,
    exercises: [
      ExerciseLog(
        name: 'Supino Reto',
        sets: [SetLog(isCompleted: true, weight: 60, reps: 10)],
      ),
    ],
    isSynced: isSynced,
  );
}

void main() {
  group('WorkoutHistoryService.mergeHistories', () {
    test('preserva treino offline-only e enfileira upload sem apagar treinos da nuvem', () {
      final cloudOnly = _session(
        id: 'cloud-1',
        name: 'Costas',
        dateUtc: DateTime.utc(2026, 12, 8, 20, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 8, 21, 0),
      );
      final localOffline = _session(
        id: 'local-offline-1',
        name: 'Peito',
        dateUtc: DateTime.utc(2026, 12, 10, 20, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 10, 21, 0),
        isSynced: false,
      );

      final result = WorkoutHistoryService.mergeHistories(
        localSessions: [localOffline],
        cloudSessions: [cloudOnly],
        deletedIds: const {},
      );

      expect(result.mergedSessions.map((s) => s.id), ['local-offline-1', 'cloud-1']);
      expect(result.pendingUploads.map((s) => s.id), ['local-offline-1']);
    });

    test('resolve conflito por timestamp: local não sincronizado mais novo vence; nuvem mais nova vence', () {
      final date = DateTime.utc(2026, 12, 9, 20, 0);

      // Caso A: edição local não sincronizada mais recente vence
      final cloudOld = _session(
        id: 'shared-1',
        name: 'Pernas',
        dateUtc: date,
        updatedAtUtc: DateTime.utc(2026, 12, 9, 21, 0),
        calories: 300,
      );
      final localNewer = _session(
        id: 'shared-1',
        name: 'Pernas',
        dateUtc: date,
        updatedAtUtc: DateTime.utc(2026, 12, 9, 21, 15),
        calories: 380,
        isSynced: false,
      );

      final resA = WorkoutHistoryService.mergeHistories(
        localSessions: [localNewer],
        cloudSessions: [cloudOld],
        deletedIds: const {},
      );
      expect(resA.mergedSessions.single.calories, 380);
      expect(resA.pendingUploads.length, 1);

      // Caso B: versão da nuvem mais recente vence e não reenvia local antigo
      final cloudNewer = _session(
        id: 'shared-2',
        name: 'Ombros',
        dateUtc: date,
        updatedAtUtc: DateTime.utc(2026, 12, 9, 22, 0),
        calories: 410,
      );
      final localOlder = _session(
        id: 'shared-2',
        name: 'Ombros',
        dateUtc: date,
        updatedAtUtc: DateTime.utc(2026, 12, 9, 21, 0),
        calories: 200,
        isSynced: false,
      );

      final resB = WorkoutHistoryService.mergeHistories(
        localSessions: [localOlder],
        cloudSessions: [cloudNewer],
        deletedIds: const {},
      );
      expect(resB.mergedSessions.single.calories, 410);
      expect(resB.pendingUploads, isEmpty);
    });

    test('tombstones suprimem sessões excluídas tanto no local quanto na nuvem', () {
      final s1 = _session(
        id: 'deleted-id',
        name: 'Peito',
        dateUtc: DateTime.utc(2026, 12, 10, 19, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 10, 20, 0),
      );
      final s2 = _session(
        id: 'keep-id',
        name: 'Costas',
        dateUtc: DateTime.utc(2026, 12, 11, 19, 0),
        updatedAtUtc: DateTime.utc(2026, 12, 11, 20, 0),
      );

      final res = WorkoutHistoryService.mergeHistories(
        localSessions: [s1, s2],
        cloudSessions: [s1, s2],
        deletedIds: const {'deleted-id'},
      );

      expect(res.mergedSessions.map((s) => s.id), ['keep-id']);
      expect(res.pendingUploads, isEmpty);
    });

    test('deduplica registro legado local contra sessão equivalente na nuvem e promove legado offline para UUID', () {
      final d1 = DateTime.utc(2026, 12, 5, 19, 0);
      final d2 = DateTime.utc(2026, 12, 6, 19, 0);

      final cloudMatch = _session(
        id: 'cloud-uuid-1',
        name: 'Peito',
        dateUtc: d1,
        updatedAtUtc: d1,
      );
      final localLegacyDup = _session(
        id: 'legacy_1',
        name: 'Peito',
        dateUtc: d1,
        updatedAtUtc: d1,
      );
      final localLegacyOnly = _session(
        id: 'legacy_2',
        name: 'Pernas',
        dateUtc: d2,
        updatedAtUtc: d2,
        isSynced: false,
      );

      final res = WorkoutHistoryService.mergeHistories(
        localSessions: [localLegacyDup, localLegacyOnly],
        cloudSessions: [cloudMatch],
        deletedIds: const {},
        idGenerator: () => 'generated-uuid-2',
      );

      expect(res.mergedSessions.length, 2);
      expect(
        res.mergedSessions.map((s) => s.id).toSet(),
        {'cloud-uuid-1', 'generated-uuid-2'},
      );
      expect(res.pendingUploads.map((s) => s.id), ['generated-uuid-2']);
    });
  });

  group('GeminiClient response extraction & 1RM calibration', () {
    test('filtra partes thought e lança erro claro em bloqueio de segurança', () {
      final text = GeminiClient.extractTextFromResponse({
        'candidates': [
          {
            'finishReason': 'STOP',
            'content': {
              'parts': [
                {'thought': true, 'text': 'raciocínio interno'},
                {'text': '```json\n{"ok": true}\n```'},
              ],
            },
          },
        ],
      }, expectJson: true);
      expect(text, '{"ok": true}');

      expect(
        () => GeminiClient.extractTextFromResponse({
          'promptFeedback': {'blockReason': 'SAFETY'},
        }),
        throwsA(isA<Exception>()),
      );

      expect(
        () => GeminiClient.extractTextFromResponse({
          'candidates': [
            {'finishReason': 'SAFETY'},
          ],
        }),
        throwsA(isA<Exception>()),
      );
    });

    test('usa Brzycki com teto em 15 reps para evitar superestimar 1RM em séries longas', () {
      final at15 = WorkoutAnalyticsService.estimateOneRepMax(50, 15);
      final at25 = WorkoutAnalyticsService.estimateOneRepMax(50, 25);
      expect(at15, closeTo(81.82, 0.05));
      expect(at25, equals(at15));
    });
  });
}
