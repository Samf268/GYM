import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'encrypted_photo_service.dart';
import 'gemini_client.dart';
import 'workout_analytics_service.dart';
import 'workout_history_service.dart';

typedef CoachMap = Map<String, dynamic>;

class BmiResult {
  final double value;
  final String category;

  const BmiResult({required this.value, required this.category});
}

class MachineIdentificationResult {
  final String machineName;
  final String exerciseName;
  final String muscleGroup;
  final int sets;
  final int reps;
  final int restSeconds;
  final String tip;

  const MachineIdentificationResult({
    required this.machineName,
    required this.exerciseName,
    required this.muscleGroup,
    required this.sets,
    required this.reps,
    required this.restSeconds,
    required this.tip,
  });
}

class WeeklyPlanResult {
  final Map<String, List<CoachMap>> workoutsByDay;
  final Map<String, String> dayTitles;
  final String coachSummary;
  final bool hadPreviousBackup;

  const WeeklyPlanResult({
    required this.workoutsByDay,
    required this.dayTitles,
    required this.coachSummary,
    this.hadPreviousBackup = false,
  });
}

class AiCoachService {
  static const List<String> weekDays = [
    'Seg',
    'Ter',
    'Qua',
    'Qui',
    'Sex',
    'Sáb',
    'Dom',
  ];

  static const List<String> activityLevels = [
    'Sedentário',
    'Levemente ativo',
    'Moderadamente ativo',
    'Muito ativo',
  ];

  static BmiResult? calculateBmi({
    required double? weightKg,
    required double? heightCm,
  }) {
    if (weightKg == null ||
        heightCm == null ||
        weightKg <= 0 ||
        heightCm <= 50) {
      return null;
    }
    final double heightM = heightCm / 100.0;
    final double bmi = weightKg / (heightM * heightM);

    String category;
    if (bmi < 18.5) {
      category = 'Abaixo do peso';
    } else if (bmi < 25.0) {
      category = 'Peso adequado';
    } else if (bmi < 30.0) {
      category = 'Sobrepeso';
    } else if (bmi < 35.0) {
      category = 'Obesidade grau I';
    } else if (bmi < 40.0) {
      category = 'Obesidade grau II';
    } else {
      category = 'Obesidade grau III';
    }

    return BmiResult(value: bmi, category: category);
  }

  /// Verifica se o usuário já possui exercícios cadastrados antes de sobrescrever a semana
  static Future<bool> hasExistingWorkoutPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'default';
    final raw = prefs.getString('gym_workouts_$uid');
    if (raw == null || raw.isEmpty) return false;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final value in decoded.values) {
          if (value is List && value.isNotEmpty) return true;
        }
      }
    } catch (_) {}
    return false;
  }

  static Future<bool> hasBackupPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'default';
    final raw = prefs.getString('gym_workouts_backup_$uid');
    return raw != null && raw.isNotEmpty;
  }

  /// Restaura o plano semanal salvo automaticamente antes da última geração por IA
  static Future<bool> restorePreviousWeeklyPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';

    final backupWorkouts = prefs.getString('gym_workouts_backup_$uid');
    if (backupWorkouts == null || backupWorkouts.isEmpty) return false;

    await prefs.setString('gym_workouts_$uid', backupWorkouts);

    final backupTitlesRaw = prefs.getString('workout_titles_backup_$uid');
    Map<String, String> restoredTitles = {};
    if (backupTitlesRaw != null && backupTitlesRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(backupTitlesRaw);
        if (decoded is Map) {
          for (final day in weekDays) {
            final t = decoded[day]?.toString() ?? '';
            if (t.isNotEmpty) {
              await prefs.setString('workout_title_${uid}_$day', t);
              restoredTitles[day] = t;
            } else {
              await prefs.remove('workout_title_${uid}_$day');
            }
          }
        }
      } catch (_) {}
    }

    if (user != null) {
      try {
        final decodedWorkouts = jsonDecode(backupWorkouts);
        unawaited(
          FirebaseFirestore.instance.collection('users').doc(uid).set({
            'workouts': decodedWorkouts,
            if (restoredTitles.isNotEmpty) 'workoutTitles': restoredTitles,
            'updatedAt': DateTime.now().toUtc().toIso8601String(),
          }, SetOptions(merge: true)).catchError((_) {}),
        );
      } catch (_) {}
    }

    return true;
  }

  /// Gera o plano semanal considerando IMC, nível de atividade, dias, histórico/PRs e fotos opcionais
  static Future<WeeklyPlanResult> generateWeeklyWorkoutPlan({
    required String age,
    required String weightKg,
    required String heightCm,
    required String activityLevel,
    required String goal,
    required List<String> trainingDays,
    bool includeEncryptedPhotos = false,
  }) async {
    if (trainingDays.isEmpty) {
      throw Exception('Selecione pelo menos 1 dia de treino na semana.');
    }

    final w = double.tryParse(weightKg.replaceAll(',', '.'));
    final h = double.tryParse(heightCm.replaceAll(',', '.'));
    final bmi = calculateBmi(weightKg: w, heightCm: h);

    List<DecryptedBodyPhoto> photos = [];
    if (includeEncryptedPhotos) {
      photos = await EncryptedPhotoService.loadDecryptedPhotos();
    }

    final history = await WorkoutHistoryService.loadLocalHistory();
    final historyContext = WorkoutAnalyticsService.buildAiContextSummary(
      history,
      maxRecentSessions: 5,
      maxPrs: 8,
    );

    final String bmiText = bmi != null
        ? '${bmi.value.toStringAsFixed(1)} (${bmi.category})'
        : 'Não informado';

    final String photoNote = photos.isNotEmpty
        ? 'O usuário anexou ${photos.length} foto(s) física(s) opcional(is). Analise postura geral, composição corporal aparente e grupos musculares que merecem maior equilíbrio, mantendo linguagem respeitosa, técnica e motivadora.'
        : 'Nenhuma foto física foi anexada; baseie-se nas métricas e no histórico informados.';

    final String prompt = '''
Você é um treinador de musculação especialista em periodização e hipertrofia.
Crie um plano de treino semanal completo e personalizado em Português do Brasil para este perfil:
- Idade: ${age.isEmpty ? "Não informada" : "$age anos"}
- Peso: ${weightKg.isEmpty ? "Não informado" : "$weightKg kg"}
- Altura: ${heightCm.isEmpty ? "Não informada" : "$heightCm cm"}
- IMC: $bmiText
- Nível de atividade física: $activityLevel
- Objetivo principal: $goal
- Dias em que vai à academia (${trainingDays.length} dias/semana): ${trainingDays.join(', ')}
- $photoNote

Contexto real do histórico e PRs do usuário:
$historyContext

Regras obrigatórias:
1. Gere exercícios SOMENTE para os dias selecionados (${trainingDays.join(', ')}). Para todos os outros dias da semana, retorne lista vazia [].
2. Escolha a divisão de treino ideal para ${trainingDays.length} dias (ex: 1-2 dias Full Body; 3 dias Full Body ou ABC; 4 dias Superior/Inferior ou ABCD; 5 dias ABCDE com 1 grupo principal por dia; 6 dias PPL 2x).
3. Se houver PRs no histórico para algum exercício escolhido, sugira em "load" uma carga inicial coerente com a força atual do usuário; caso contrário, use "0".
4. Se o nível for "Sedentário", reduza o volume inicial (4 a 5 exercícios por dia, 3 séries, descanso 60-90s, foco em máquinas guiadas seguras).
5. Responda EXCLUSIVAMENTE com um JSON válido no formato exato abaixo, sem texto fora do JSON:
{
  "coachSummary": "Resumo curto (2-3 frases) explicando a divisão escolhida e o foco para o perfil.",
  "days": {
    "Seg": {
      "title": "Peito e Tríceps",
      "exercises": [
        {"name": "Supino Reto na Máquina", "sets": "4", "reps": "10-12", "rest": "60", "load": "0"}
      ]
    },
    "Ter": {"title": "Descanso", "exercises": []},
    "Qua": {"title": "...", "exercises": []},
    "Qui": {"title": "...", "exercises": []},
    "Sex": {"title": "...", "exercises": []},
    "Sáb": {"title": "...", "exercises": []},
    "Dom": {"title": "...", "exercises": []}
  }
}
''';

    final List<CoachMap> parts = [
      {'text': prompt},
    ];

    for (final p in photos) {
      parts.add({
        'inlineData': {
          'mimeType': 'image/jpeg',
          'data': base64Encode(p.bytes),
        },
      });
    }

    final parsed = await GeminiClient.generateValidatedJson(
      model: GeminiConfig.smartModel,
      thinkingLevel: GeminiThinkingLevel.low,
      parts: parts,
      validator: (data) => data['days'] is Map,
      schemaHint: 'O JSON deve conter "coachSummary" e o objeto "days" com os dias da semana.',
      timeout: const Duration(seconds: 45),
    );

    final daysNode = parsed['days'] is Map
        ? CoachMap.from(parsed['days'] as Map)
        : <String, dynamic>{};

    final Map<String, List<CoachMap>> workoutsByDay = {};
    final Map<String, String> dayTitles = {};

    for (final day in weekDays) {
      final bool isTrainingDay = trainingDays.contains(day);
      final dayObj = daysNode[day];

      if (!isTrainingDay || dayObj is! Map) {
        workoutsByDay[day] = [];
        dayTitles[day] = 'Descanso';
        continue;
      }

      dayTitles[day] = dayObj['title']?.toString().trim().isNotEmpty == true
          ? dayObj['title'].toString().trim()
          : 'Treino de $day';

      final List<CoachMap> exList = [];
      if (dayObj['exercises'] is List) {
        int idx = 0;
        for (final item in (dayObj['exercises'] as List)) {
          if (item is Map) {
            exList.add({
              'id': '${DateTime.now().microsecondsSinceEpoch}_${day}_$idx',
              'name': item['name']?.toString() ?? 'Exercício',
              'sets': item['sets']?.toString() ?? '4',
              'reps': item['reps']?.toString() ?? '10-12',
              'rest': item['rest']?.toString() ?? '60',
              'load': item['load']?.toString() ?? '0',
            });
            idx++;
          }
        }
      }
      workoutsByDay[day] = exList;
    }

    final prefs = await SharedPreferences.getInstance();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';

    // Salva backup automático do plano anterior antes de sobrescrever
    bool savedBackup = false;
    final previousRaw = prefs.getString('gym_workouts_$uid');
    if (previousRaw != null && previousRaw.isNotEmpty) {
      final hadExercises = await hasExistingWorkoutPlan();
      if (hadExercises) {
        await prefs.setString('gym_workouts_backup_$uid', previousRaw);
        final Map<String, String> prevTitles = {};
        for (final day in weekDays) {
          final t = prefs.getString('workout_title_${uid}_$day');
          if (t != null && t.isNotEmpty) prevTitles[day] = t;
        }
        await prefs.setString(
          'workout_titles_backup_$uid',
          jsonEncode(prevTitles),
        );
        savedBackup = true;
      }
    }

    await prefs.setString('gym_workouts_$uid', jsonEncode(workoutsByDay));
    for (final entry in dayTitles.entries) {
      if (workoutsByDay[entry.key]?.isNotEmpty ?? false) {
        await prefs.setString('workout_title_${uid}_${entry.key}', entry.value);
      } else {
        await prefs.remove('workout_title_${uid}_${entry.key}');
      }
    }

    if (user != null) {
      unawaited(
        FirebaseFirestore.instance.collection('users').doc(uid).set({
          'workouts': workoutsByDay,
          'workoutTitles': dayTitles,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        }, SetOptions(merge: true)).catchError((e) {
          debugPrint('Sync do plano semanal adiado (offline): $e');
        }),
      );
    }

    return WeeklyPlanResult(
      workoutsByDay: workoutsByDay,
      dayTitles: dayTitles,
      coachSummary: parsed['coachSummary']?.toString() ??
          'Plano semanal criado com sucesso para os seus dias de treino.',
      hadPreviousBackup: savedBackup,
    );
  }

  /// Identifica equipamento/máquina de academia a partir de uma foto tirada no meio do treino
  static Future<MachineIdentificationResult> identifyMachineExercise(
    Uint8List imageBytes,
  ) async {
    const prompt = '''
Analise a foto deste equipamento ou aparelho de academia.
Identifique qual é a máquina/equipamento e qual o principal exercício executado nela (em Português do Brasil, nome comum usado em academias brasileiras, ex: "Puxada Frontal na Polia", "Cadeira Extensora", "Leg Press 45", "Voador (Peck Deck)").

Responda EXCLUSIVAMENTE com um JSON válido neste formato:
{
  "machineName": "Nome da máquina",
  "exerciseName": "Nome do exercício principal",
  "muscleGroup": "Grupo muscular principal (ex: Peito, Costas, Pernas, Ombros, Bíceps, Tríceps, Abdômen)",
  "sets": 4,
  "reps": 12,
  "restSeconds": 60,
  "tip": "Dica curta de 1 frase sobre ajuste do banco ou execução segura."
}
''';

    final data = await GeminiClient.generateValidatedJson(
      model: GeminiConfig.smartModel,
      thinkingLevel: GeminiThinkingLevel.low,
      parts: [
        {'text': prompt},
        {
          'inlineData': {
            'mimeType': 'image/jpeg',
            'data': base64Encode(imageBytes),
          },
        },
      ],
      validator: (d) =>
          (d['exerciseName']?.toString().trim().isNotEmpty ?? false) ||
          (d['machineName']?.toString().trim().isNotEmpty ?? false),
      schemaHint: 'O JSON deve conter "machineName" e "exerciseName".',
      timeout: const Duration(seconds: 25),
    );

    return MachineIdentificationResult(
      machineName: data['machineName']?.toString() ?? 'Equipamento de Academia',
      exerciseName: data['exerciseName']?.toString() ?? 'Exercício Identificado',
      muscleGroup: data['muscleGroup']?.toString() ?? 'Geral',
      sets: int.tryParse(data['sets']?.toString() ?? '4') ?? 4,
      reps: int.tryParse(data['reps']?.toString() ?? '12') ?? 12,
      restSeconds: int.tryParse(data['restSeconds']?.toString() ?? '60') ?? 60,
      tip: data['tip']?.toString() ??
          'Ajuste o banco à sua altura e execute o movimento de forma controlada.',
    );
  }
}
