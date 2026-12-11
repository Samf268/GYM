import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'gemini_client.dart';
import 'workout_analytics_service.dart';
import 'workout_history_service.dart';

class AiWorkoutService {
  static final Map<String, List<String>> _alternativesCache = {};

  static Future<String> generateWorkout(String prompt) async {
    final prefs = await SharedPreferences.getInstance();
    final age = prefs.getString('userAge') ?? 'Não informada';
    final weight = prefs.getString('userWeight') ?? 'Não informado';
    final goal = prefs.getString('userGoal') ?? 'Hipertrofia';

    final history = await WorkoutHistoryService.loadLocalHistory();
    final historyContext = WorkoutAnalyticsService.buildAiContextSummary(
      history,
      maxRecentSessions: 4,
      maxPrs: 6,
    );

    final enrichedPrompt = '''
Atue como um personal trainer especialista em musculação.
Perfil do usuário:
- Idade: $age anos
- Peso: $weight kg
- Objetivo: $goal

Contexto real do histórico e cargas do usuário:
$historyContext

Pedido do usuário: $prompt

Use as cargas de referência (PRs) quando sugerir exercícios já praticados e evite sobrecarregar grupos musculares treinados recentemente se não for pedido explicitamente.
Retorne o treino ESTRITAMENTE em formato JSON válido, em Português do Brasil, com a estrutura abaixo e mais nada:
{
  "name": "Nome do Treino (ex: Treino A - Peito)",
  "exercises": [
    {
      "name": "Nome do Exercício",
      "sets": 4,
      "reps": "10-12",
      "load": 20
    }
  ]
}
''';

    final validated = await GeminiClient.generateValidatedJson(
      model: GeminiConfig.smartModel,
      thinkingLevel: GeminiThinkingLevel.low,
      parts: [
        {'text': enrichedPrompt},
      ],
      validator: (data) =>
          data['exercises'] is List && (data['exercises'] as List).isNotEmpty,
      schemaHint: 'O JSON deve conter "name" (string) e "exercises" (lista não vazia).',
      timeout: const Duration(seconds: 30),
    );

    return jsonEncode(validated);
  }

  static Future<String> analyzeWorkoutImage(String base64Image) async {
    final prefs = await SharedPreferences.getInstance();
    final experience = prefs.getString('userExperience') ?? 'Intermediário';
    final goal = prefs.getString('userGoal') ?? 'Hipertrofia';

    final prompt = '''
Analise esta imagem que contém uma ficha de treinos (pode ser foto de papel ou print de PDF).
Extraia todos os exercícios listados em Português do Brasil.

REGRAS DE INFERÊNCIA:
- Se a imagem indicar séries e repetições (ex: 3x12), use esses valores.
- Se a imagem NÃO indicar séries/repetições, infira valores adequados para um usuário de nível $experience com foco em $goal.
- Se não houver carga (kg) indicada, defina "load": 0.

Retorne ESTRITAMENTE em formato JSON válido:
{
  "name": "Nome do Treino Identificado (ex: Treino A, Costas, etc.)",
  "exercises": [
    {
      "name": "Nome do Exercício",
      "sets": 4,
      "reps": "10-12",
      "load": 0
    }
  ]
}
''';

    final validated = await GeminiClient.generateValidatedJson(
      model: GeminiConfig.smartModel,
      thinkingLevel: GeminiThinkingLevel.low,
      parts: [
        {'text': prompt},
        {
          'inlineData': {
            'mimeType': 'image/jpeg',
            'data': base64Image,
          },
        },
      ],
      validator: (data) =>
          data['exercises'] is List && (data['exercises'] as List).isNotEmpty,
      schemaHint: 'O JSON deve conter "name" e "exercises" com os exercícios lidos.',
      timeout: const Duration(seconds: 35),
    );

    return jsonEncode(validated);
  }

  static Future<String> explainExercise(String exerciseName) async {
    final prompt = '''
Atue como um personal trainer especialista em biomecânica.
Explique em Português do Brasil, de forma breve, direta e segura, como executar o exercício "$exerciseName".
Divida a resposta em 2 pontos curtos:
1. Postura inicial.
2. Movimento e respiração.
Não use formatações complexas, apenas texto limpo.
''';

    return GeminiClient.generateText(
      model: GeminiConfig.fastModel,
      thinkingLevel: GeminiThinkingLevel.minimal,
      prompt: prompt,
      timeout: const Duration(seconds: 15),
    );
  }

  /// Sugere 4 exercícios substitutos equivalentes (com cache em memória)
  static Future<List<String>> suggestExerciseAlternatives(
    String exerciseName,
  ) async {
    final cacheKey = exerciseName.trim().toLowerCase();
    if (cacheKey.isEmpty) return const [];

    final cached = _alternativesCache[cacheKey];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    if (!await GeminiClient.hasApiKey()) {
      return const [];
    }

    final prompt = '''
O usuário está na academia e o aparelho do exercício "$exerciseName" está ocupado.
Sugira exatamente 4 exercícios substitutos equivalentes que trabalhem o mesmo músculo principal usando outros equipamentos.
Responda APENAS com os 4 nomes em Português do Brasil separados por ponto e vírgula (;), sem numeração e sem explicações.
''';

    final text = await GeminiClient.generateText(
      model: GeminiConfig.fastModel,
      thinkingLevel: GeminiThinkingLevel.minimal,
      prompt: prompt,
      timeout: const Duration(seconds: 6),
    );

    final parsed = text
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s.toLowerCase() != cacheKey)
        .take(4)
        .toList();

    if (parsed.isNotEmpty) {
      _alternativesCache[cacheKey] = parsed;
    }
    return parsed;
  }

  /// Calcula as calorias gastas no treino usando o modelo rápido (Flash-Lite) com fallback offline
  static Future<int> estimateWorkoutCalories({
    required List<GeminiJson> completedExercises,
    required int durationMinutes,
  }) async {
    int totalSets = 0;
    for (final ex in completedExercises) {
      if (ex['sets'] is List) {
        totalSets += (ex['sets'] as List)
            .where((s) =>
                s is Map &&
                (s['isCompleted'] == true || s['isCompleted'] == 'true'))
            .length;
      }
    }
    final int fallbackCalories = (totalSets * 6) + (durationMinutes * 3);

    try {
      if (!await GeminiClient.hasApiKey()) {
        return fallbackCalories;
      }

      final summary = StringBuffer();
      for (final ex in completedExercises) {
        summary.writeln('- Exercício: ${ex['name']}');
        if (ex['sets'] is List) {
          for (final s in (ex['sets'] as List)) {
            if (s is Map &&
                (s['isCompleted'] == true || s['isCompleted'] == 'true')) {
              summary.writeln(
                '  • Série concluída: ${s['weight']} kg x ${s['reps']} reps',
              );
            }
          }
        }
      }

      final prompt = '''
Atue como um fisiologista do exercício especialista em musculação e hipertrofia.
Calcule uma estimativa realista de calorias gastas (em kcal) para esta sessão de treino:
Duração total da sessão: $durationMinutes minutos.
Exercícios, cargas e repetições executadas:
$summary

Avalie se os exercícios são compostos/multiarticulares ou isolados, a tonelagem levantada (carga x repetições) e a duração.
Responda APENAS com um número inteiro representando o total estimado de kcal (exemplo: 310). Não escreva mais nenhuma palavra, explicação ou unidade.
''';

      final text = await GeminiClient.generateText(
        model: GeminiConfig.fastModel,
        thinkingLevel: GeminiThinkingLevel.minimal,
        prompt: prompt,
        timeout: const Duration(seconds: 8),
      );

      final match = RegExp(r'\d+').firstMatch(text);
      if (match != null) {
        final aiCalories = int.tryParse(match.group(0)!);
        if (aiCalories != null && aiCalories > 0) {
          return aiCalories;
        }
      }
      return fallbackCalories;
    } catch (e) {
      debugPrint('Aviso: usando cálculo de calorias offline ($e)');
      return fallbackCalories;
    }
  }
}
