import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

  /// Fallback automático caso um modelo seja aposentado (HTTP 404)
  static const Map<String, String> modelFallbacks = {
    smartModel: fastModel,
    fastModel: smartModel,
  };

  static const String _secureKeyName = 'gemini_api_key_secure';
  static const String _legacyPrefsKey = 'apiKey';
}

class GeminiClient {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const Set<int> _retryableStatusCodes = {429, 500, 502, 503, 504};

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

  static GeminiThinkingLevel _resolveThinking(
    String model,
    GeminiThinkingLevel? requested,
  ) {
    GeminiThinkingLevel resolved = requested ??
        (model == GeminiConfig.fastModel
            ? GeminiThinkingLevel.minimal
            : GeminiThinkingLevel.low);
    // Protege contra HTTP 400: gemini-3.8-flash não aceita MINIMAL
    if (model == GeminiConfig.smartModel &&
        resolved == GeminiThinkingLevel.minimal) {
      resolved = GeminiThinkingLevel.low;
    }
    return resolved;
  }

  static GeminiJson _buildRequestBody({
    required String model,
    required List<GeminiJson> parts,
    String? systemInstruction,
    required bool expectJson,
    GeminiJson? responseSchema,
    GeminiThinkingLevel? thinkingLevel,
  }) {
    final resolvedThinking = _resolveThinking(model, thinkingLevel);
    final GeminiJson generationConfig = {
      if (expectJson || responseSchema != null)
        'responseMimeType': 'application/json',
      if (responseSchema != null) 'responseSchema': responseSchema,
      'thinkingConfig': {
        'thinkingLevel': resolvedThinking.apiValue,
      },
    };

    return {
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
  }

  /// Executa chamada generateContent via header x-goog-api-key com retry de rede (429/5xx) e fallback 404
  static Future<String> generateContent({
    required String model,
    required List<GeminiJson> parts,
    String? systemInstruction,
    bool expectJson = false,
    GeminiJson? responseSchema,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 25),
    int maxNetworkRetries = 2,
  }) async {
    final apiKey = await getApiKey();
    if (apiKey.isEmpty) {
      throw Exception(
        'Chave da API Gemini não configurada. Adicione sua chave na aba Perfil.',
      );
    }

    String activeModel = model;
    bool usedFallbackModel = false;

    for (int attempt = 0; attempt <= maxNetworkRetries; attempt++) {
      final body = _buildRequestBody(
        model: activeModel,
        parts: parts,
        systemInstruction: systemInstruction,
        expectJson: expectJson,
        responseSchema: responseSchema,
        thinkingLevel: thinkingLevel,
      );

      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$activeModel:generateContent',
      );

      try {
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

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is! Map) {
            throw Exception('Resposta inválida da API Gemini.');
          }
          return extractTextFromResponse(
            GeminiJson.from(decoded),
            expectJson: expectJson || responseSchema != null,
          );
        }

        // Se o modelo configurado foi aposentado (404), tenta fallback uma vez
        if (response.statusCode == 404 && !usedFallbackModel) {
          final fallback = GeminiConfig.modelFallbacks[activeModel];
          if (fallback != null && fallback != activeModel) {
            debugPrint(
              'Modelo $activeModel indisponível (404); alternando para $fallback.',
            );
            activeModel = fallback;
            usedFallbackModel = true;
            continue;
          }
        }

        if (_retryableStatusCodes.contains(response.statusCode) &&
            attempt < maxNetworkRetries) {
          final retryAfterSec =
              int.tryParse(response.headers['retry-after'] ?? '');
          final delayMs = retryAfterSec != null && retryAfterSec > 0
              ? (retryAfterSec.clamp(1, 5) * 1000)
              : (1000 * (attempt + 1));
          await Future.delayed(Duration(milliseconds: delayMs));
          continue;
        }

        throw Exception(_parseApiError(response.statusCode, response.body));
      } on TimeoutException {
        if (attempt < maxNetworkRetries) {
          await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
          continue;
        }
        throw Exception(
          'A API Gemini demorou para responder. Verifique sua conexão e tente novamente.',
        );
      } on SocketException {
        if (attempt < maxNetworkRetries) {
          await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
          continue;
        }
        throw Exception(
          'Sem conexão com a internet para consultar a API Gemini.',
        );
      } on http.ClientException {
        if (attempt < maxNetworkRetries) {
          await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
          continue;
        }
        throw Exception(
          'Falha temporária de rede ao conectar à API Gemini.',
        );
      }
    }

    throw Exception('Não foi possível obter resposta da API Gemini.');
  }

  /// Extrai texto da resposta tratando promptFeedback, bloqueios de segurança e partes de thought
  static String extractTextFromResponse(
    GeminiJson decoded, {
    bool expectJson = false,
  }) {
    final promptFeedback = decoded['promptFeedback'];
    if (promptFeedback is Map) {
      final blockReason = (promptFeedback['blockReason'] ?? '').toString().trim();
      if (blockReason.isNotEmpty) {
        throw Exception(
          'O pedido foi bloqueado pelos filtros de segurança da IA ($blockReason). '
          'Tente ajustar o texto ou a foto enviada.',
        );
      }
    }

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw Exception('A IA não retornou resposta para este pedido.');
    }

    final firstCandidate = candidates.first;
    if (firstCandidate is Map) {
      final finishReason =
          (firstCandidate['finishReason'] ?? '').toString().trim().toUpperCase();
      if (finishReason == 'SAFETY' ||
          finishReason == 'PROHIBITED_CONTENT' ||
          finishReason == 'BLOCKLIST' ||
          finishReason == 'RECITATION') {
        throw Exception(
          'A resposta foi interrompida pela política de segurança da IA ($finishReason). '
          'Tente reformular o pedido.',
        );
      }
    }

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
    GeminiJson? responseSchema,
    GeminiThinkingLevel? thinkingLevel,
    Duration timeout = const Duration(seconds: 30),
  }) {
    return generateContent(
      model: model,
      parts: parts,
      systemInstruction: systemInstruction,
      expectJson: true,
      responseSchema: responseSchema,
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
    GeminiJson? responseSchema,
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
          responseSchema: responseSchema,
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
