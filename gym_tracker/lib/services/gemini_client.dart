import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef GeminiJson = Map<String, dynamic>;

enum GeminiThinkingLevel {
  minimal('MINIMAL'),
  low('LOW'),
  medium('MEDIUM'),
  high('HIGH');

  final String apiValue;
  const GeminiThinkingLevel(this.apiValue);
}

class GeminiConfig {
  /// Tarefas rápidas: estimativa de calorias, explicar exercício, alternativas
  static const String fastModel = 'gemini-3.5-flash-lite';

  /// Tarefas complexas e visão: plano semanal, leitura de ficha e foto de máquina
  static const String smartModel = 'gemini-3.8-flash';

  static const String _secureKeyName = 'gemini_api_key_secure';
  static const String _legacyPrefsKey = 'apiKey';
}

class GeminiClient {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Lê a chave do armazenamento seguro e migra automaticamente a antiga do SharedPreferences
  static Future<String> getApiKey() async {
    try {
      final secureValue =
          (await _secureStorage.read(key: GeminiConfig._secureKeyName) ?? '')
              .trim();
      if (secureValue.isNotEmpty) return secureValue;
    } catch (e) {
      debugPrint('Aviso ao ler chave Gemini do secure storage: $e');
    }

    // Migração única da chave antiga em SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    final legacyKey = (prefs.getString(GeminiConfig._legacyPrefsKey) ?? '').trim();
    if (legacyKey.isNotEmpty) {
      try {
        await _secureStorage.write(
          key: GeminiConfig._secureKeyName,
          value: legacyKey,
        );
        await prefs.remove(GeminiConfig._legacyPrefsKey);
      } catch (e) {
        debugPrint('Aviso ao migrar chave Gemini para secure storage: $e');
      }
      return legacyKey;
    }

    return '';
  }

  static Future<bool> hasApiKey() async => (await getApiKey()).isNotEmpty;

  /// Salva a chave no armazenamento seguro e remove qualquer resíduo em texto claro
  static Future<void> saveApiKey(String rawKey) async {
    final cleaned = rawKey.trim();
    final prefs = await SharedPreferences.getInstance();

    if (cleaned.isEmpty) {
      await _secureStorage.delete(key: GeminiConfig._secureKeyName);
      await prefs.remove(GeminiConfig._legacyPrefsKey);
      return;
    }

    await _secureStorage.write(
      key: GeminiConfig._secureKeyName,
      value: cleaned,
    );
    await prefs.remove(GeminiConfig._legacyPrefsKey);
  }

  /// Executa chamada generateContent via header x-goog-api-key (nunca na URL)
  static Future<String> generateContent({
    required String model,
    required List<GeminiJson> parts,
    String? systemInstruction,
    bool expectJson = false,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final apiKey = await getApiKey();
    if (apiKey.isEmpty) {
      throw Exception(
        'Chave da API Gemini não configurada. Adicione sua chave na aba Perfil.',
      );
    }

    // Protege contra HTTP 400: gemini-3.8-flash não aceita MINIMAL
    GeminiThinkingLevel resolvedThinking = thinkingLevel ??
        (model == GeminiConfig.fastModel
            ? GeminiThinkingLevel.minimal
            : GeminiThinkingLevel.low);
    if (model == GeminiConfig.smartModel &&
        resolvedThinking == GeminiThinkingLevel.minimal) {
      resolvedThinking = GeminiThinkingLevel.low;
    }

    final GeminiJson generationConfig = {
      if (expectJson) 'responseMimeType': 'application/json',
      'thinkingConfig': {
        'thinkingLevel': resolvedThinking.apiValue,
      },
    };

    final GeminiJson body = {
      if (systemInstruction != null && systemInstruction.trim().isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': systemInstruction.trim()},
          ],
        },
      'contents': [
        {
          'role': 'user',
          'parts': parts,
        },
      ],
      'generationConfig': generationConfig,
    };

    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$model:generateContent',
    );

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw Exception(_parseApiError(response.statusCode, response.body));
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw Exception('Resposta inválida da API Gemini.');
    }

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw Exception('A IA não retornou resposta para este pedido.');
    }

    final firstCandidate = candidates.first;
    final content = firstCandidate is Map ? firstCandidate['content'] : null;
    final responseParts = content is Map ? content['parts'] : null;

    if (responseParts is! List || responseParts.isEmpty) {
      throw Exception('A IA retornou uma resposta vazia.');
    }

    final buffer = StringBuffer();
    for (final part in responseParts) {
      if (part is Map && part['thought'] != true && part['text'] is String) {
        buffer.write(part['text'] as String);
      }
    }

    final text = buffer.toString().trim();
    if (text.isEmpty) {
      throw Exception('Não foi possível ler o texto gerado pela IA.');
    }

    return expectJson ? stripCodeFences(text) : text;
  }

  /// Atalho para texto puro
  static Future<String> generateText({
    required String prompt,
    String model = GeminiConfig.fastModel,
    String? systemInstruction,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return generateContent(
      model: model,
      parts: [
        {'text': prompt},
      ],
      systemInstruction: systemInstruction,
      expectJson: false,
      thinkingLevel: thinkingLevel,
      timeout: timeout,
    );
  }

  /// Atalho para JSON estruturado (texto e/ou imagens em base64)
  static Future<String> generateJson({
    required List<GeminiJson> parts,
    String model = GeminiConfig.smartModel,
    String? systemInstruction,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 30),
  }) {
    return generateContent(
      model: model,
      parts: parts,
      systemInstruction: systemInstruction,
      expectJson: true,
      thinkingLevel: thinkingLevel,
      timeout: timeout,
    );
  }


  /// Gera JSON e valida o schema com retry automático em caso de resposta malformada
  static Future<GeminiJson> generateValidatedJson({
    required List<GeminiJson> parts,
    required bool Function(GeminiJson data) validator,
    String schemaHint =
        'Retorne um objeto JSON válido seguindo exatamente o formato solicitado.',
    String model = GeminiConfig.smartModel,
    String? systemInstruction,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 30),
    int maxRetries = 1,
  }) async {
    Object? lastError;

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      final List<GeminiJson> attemptParts = attempt == 0
          ? parts
          : [
              ...parts,
              {
                'text':
                    'ATENÇÃO: A resposta anterior não obedeceu ao JSON esperado. $schemaHint Responda SOMENTE com JSON válido.',
              },
            ];

      try {
        final raw = await generateJson(
          parts: attemptParts,
          model: model,
          systemInstruction: systemInstruction,
          thinkingLevel: thinkingLevel,
          timeout: timeout,
        );

        final cleaned = stripCodeFences(raw);
        final int start = cleaned.indexOf('{');
        final int end = cleaned.lastIndexOf('}');
        final String candidate = (start != -1 && end != -1 && end > start)
            ? cleaned.substring(start, end + 1)
            : cleaned;

        final decoded = jsonDecode(candidate);
        if (decoded is Map) {
          final map = GeminiJson.from(decoded);
          if (validator(map)) {
            return map;
          }
          lastError = Exception('JSON fora do esquema esperado pela aplicação.');
        } else {
          lastError = Exception('A IA não retornou um objeto JSON.');
        }
      } catch (e) {
        lastError = e;
        debugPrint('Tentativa ${attempt + 1} de JSON estruturado falhou: $e');
      }
    }

    throw Exception(
      lastError?.toString().replaceAll('Exception: ', '') ??
          'Não foi possível obter uma resposta válida da IA.',
    );
  }

  static String stripCodeFences(String raw) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^```(?:json)?\s*', multiLine: false), '');
    cleaned = cleaned.replaceFirst(RegExp(r'\s*```$', multiLine: false), '');
    return cleaned.trim();
  }

  static String _parseApiError(int statusCode, String rawBody) {
    String detail = '';
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error']['message'] ?? '').toString().trim();
      }
    } catch (_) {}

    if (statusCode == 400 && detail.toLowerCase().contains('api key')) {
      return 'Chave da API Gemini inválida. Confira sua chave na aba Perfil.';
    }
    if (statusCode == 401 || statusCode == 403) {
      return 'Chave da API Gemini sem permissão ou inválida (HTTP $statusCode).';
    }
    if (statusCode == 429) {
      return 'Limite de requisições da API Gemini atingido. Aguarde alguns instantes.';
    }
    if (detail.isNotEmpty) {
      return 'Erro da IA (HTTP $statusCode): $detail';
    }
    return 'A API Gemini retornou erro HTTP $statusCode.';
  }
}
