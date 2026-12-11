import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/models/workout.dart';
import 'package:gym_tracker/services/rest_notification_service.dart';
import 'package:gym_tracker/theme/gym_theme.dart';
import 'package:gym_tracker/widgets/exercise_quick_history_sheet.dart';
import 'package:gym_tracker/widgets/health_connect_settings_card.dart';
import 'package:gym_tracker/widgets/training_tools_sheet.dart';

Widget _wrapWithTheme(Widget child, {bool dark = true}) {
  return MaterialApp(
    theme: dark ? GymTheme.dark() : GymTheme.light(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('RestNotificationService timestamp math', () {
    test('calcula segundos restantes corretamente a partir do endTimeUtc', () {
      final now = DateTime.utc(2026, 12, 11, 20, 0, 0);
      final target = now.add(const Duration(seconds: 45));
      expect(
        RestNotificationService.remainingSecondsFrom(target, nowUtc: now),
        45,
      );
      expect(
        RestNotificationService.remainingSecondsFrom(
          now.subtract(const Duration(seconds: 3)),
          nowUtc: now,
        ),
        0,
      );
      expect(RestNotificationService.remainingSecondsFrom(null), 0);
    });
  });

  group('Widget Smoke Tests', () {
    testWidgets('TrainingToolsSheet calcula anilhas e alterna para aba RPE/RIR',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(const TrainingToolsSheet(initialWeight: 80)),
      );

      expect(find.text('Ferramentas de treino'), findsOneWidget);
      expect(find.text('Total montado: 80 kg'), findsOneWidget);
      expect(find.text('20 kg'), findsOneWidget);
      expect(find.text('10 kg'), findsOneWidget);

      await tester.tap(find.text('RPE / RIR & 1RM'));
      await tester.pumpAndSettle();

      expect(find.text('1RM estimado (ajustado por RIR)'), findsOneWidget);
      expect(find.textContaining('RPE'), findsWidgets);
    });

    testWidgets('ExerciseQuickHistorySheet exibe PR, histórico e salva nota',
        (tester) async {
      String? savedNote;
      final history = [
        WorkoutSession(
          id: 's1',
          name: 'Treino de Peito',
          dateUtc: DateTime.utc(2026, 12, 10, 20, 0),
          updatedAtUtc: DateTime.utc(2026, 12, 10, 20, 0),
          userUid: 'u1',
          calories: 300,
          durationMinutes: 50,
          exercises: [
            ExerciseLog(
              name: 'Supino Inclinado',
              sets: [SetLog(isCompleted: true, weight: 50, reps: 10)],
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        _wrapWithTheme(
          ExerciseQuickHistorySheet(
            exerciseName: 'Supino Inclinado',
            history: history,
            initialNote: 'Banco no furo 4',
            onSaveNote: (n) async => savedNote = n,
          ),
          dark: false,
        ),
      );

      expect(find.text('Supino Inclinado'), findsOneWidget);
      expect(find.text('50 kg × 10'), findsWidgets);
      expect(find.text('Banco no furo 4'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        'Banco no furo 3, pegada firme',
      );
      await tester.tap(find.text('Salvar nota'));
      await tester.pumpAndSettle();

      expect(savedNote, 'Banco no furo 3, pegada firme');
      expect(find.text('Nota salva para os próximos treinos.'), findsOneWidget);
    });

    testWidgets('HealthConnectSettingsCard dispara callbacks de preferência',
        (tester) async {
      bool syncVal = true;
      bool verifyCalled = false;

      await tester.pumpWidget(
        _wrapWithTheme(
          HealthConnectSettingsCard(
            syncWorkouts: syncVal,
            writeEstimatedCalories: false,
            stepsSource: 'auto',
            onSyncWorkoutsChanged: (v) => syncVal = v,
            onWriteCaloriesChanged: (_) {},
            onStepsSourceChanged: (_) {},
            onVerifyPermissions: () => verifyCalled = true,
          ),
        ),
      );

      expect(find.text('Enviar treinos ao Health Connect'), findsOneWidget);
      await tester.tap(find.text('Verificar permissões do Health Connect'));
      await tester.pump();
      expect(verifyCalled, isTrue);
    });
  });
}
