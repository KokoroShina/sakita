import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/models/llm_config.dart';
import '../../../core/security/secure_storage_service.dart';
import '../../notifications/domain/privacy_gate.dart';
import '../domain/parsed_transaction_draft.dart';

class AiParsingException implements Exception {
  final String message;
  final bool isRetryableOffline;
  final int? statusCode;

  const AiParsingException(
    this.message, {
    required this.isRetryableOffline,
    this.statusCode,
  });

  @override
  String toString() =>
      'AiParsingException($message, isRetryableOffline: $isRetryableOffline)';
}

class LlmConnectionTestResult {
  final bool success;
  final String activeModel;
  final String? switchedFromModel;
  final int latencyMs;
  final String message;

  const LlmConnectionTestResult({
    required this.success,
    required this.activeModel,
    this.switchedFromModel,
    required this.latencyMs,
    required this.message,
  });
}

/// Unified multi-provider BYOK LLM parser ("Satu Otak, Tiga Pintu Masuk")
/// supporting both Google Gemini (native or Gemini-compatible proxy) and
/// OpenAI-compatible custom proxies (OpenRouter, Groq, LiteLLM, Ollama, etc.),
/// with local [PrivacyGate], live model discovery, and automatic model fallback.
class AiParsingService {
  static const int maxFallbackAttempts = 3;

  static const String systemPrompt = '''
Anda adalah sistem ekstraksi transaksi keuangan personal berbahasa Indonesia.
Tugas Anda adalah membaca teks masukan (notifikasi bank/e-wallet atau catatan santai) lalu mengekstraknya ke format JSON murni tanpa markdown, tanpa backtick, dan tanpa teks pembuka/penutup.

Instruksi Parsing:
1. Identifikasi apakah teks berkaitan dengan mutasi finansial riil. Jika bukan (misal info OTP, promo, spam), set "is_financial_transaction": false.
2. Tangani terminologi nominal gaul Indonesia: "k" = 000, "rb" = 000, "jt" = 000000, "goceng" = 5000, "ceban" = 10000, "pego" = 150000, "seceng" = 1000.
3. Tentukan "type": "expense" (pengeluaran), "income" (pemasukan), atau "transfer".
4. Ekstrak nama dompet jika disebutkan atau kenali dari teks bank/e-wallet ("GoPay", "DANA", "OVO", "ShopeePay", "LinkAja", "BCA", "Mandiri", "BRI", "BNI", "BSI", "BJB", "SeaBank", "Jago", "Blu", "Jenius", "CIMB Niaga", "Permata", "OCBC", "Neobank", "Superbank", "Allo Bank", "Bank Saqu", "Krom", "Tunai").
5. Tentukan kategori relevan: "Makanan & Minuman", "Transportasi", "Belanja", "Tagihan", "Hiburan", atau "Lain-lain".
6. Tandai "needs_review": true jika nama merchant tidak spesifik, transfer masuk dari perorangan tanpa keterangan, atau kategori meragukan.

Skema JSON Output Standar:
{
  "is_financial_transaction": true,
  "type": "expense",
  "amount": 25000,
  "wallet_hint": "GoPay",
  "category_hint": "Makanan & Minuman",
  "merchant": "Warung Kopi",
  "note": "Beli kopi",
  "needs_review": false
}''';

  static final RegExp _millionPattern = RegExp(
    r'(?:rp\.?\s*|\b)(\d+(?:[.,]\d+)?)\s*(?:jt|juta)\b',
    caseSensitive: false,
  );
  static final RegExp _thousandPattern = RegExp(
    r'(?:rp\.?\s*|\b)(\d+(?:[.,]\d+)?)\s*(?:rb|ribu|k)\b',
    caseSensitive: false,
  );
  static final RegExp _pegoPattern = RegExp(
    r'\b(?:(\d+)\s*)?pego\b',
    caseSensitive: false,
  );
  static final RegExp _cebanPattern = RegExp(
    r'\b(?:(\d+)\s*)?ceban\b',
    caseSensitive: false,
  );
  static final RegExp _gocengPattern = RegExp(
    r'\b(?:(\d+)\s*)?goceng\b',
    caseSensitive: false,
  );
  static final RegExp _secengPattern = RegExp(
    r'\b(?:(\d+)\s*)?seceng\b',
    caseSensitive: false,
  );
  static final RegExp _formattedNumberPattern = RegExp(
    r'(?:rp\.?\s*)?(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)',
    caseSensitive: false,
  );

  static const Set<String> _validTypes = {'expense', 'income', 'transfer'};

  static const List<String> _excludedModelTokens = [
    'embedding',
    'embed',
    'aqa',
    'imagen',
    'veo',
    'tts',
    'whisper',
    'moderation',
    'dall-e',
    'audio',
    'image-generation',
    'robotics',
    'computer-use',
    'deep-research',
    'realtime',
    'transcribe',
  ];

  final Dio _dio;
  final SecureStorageService secureStorage;
  final String model;
  final LlmConfig Function()? configReader;
  final Future<void> Function(LlmConfig updated)? onConfigUpdated;

  AiParsingService({
    Dio? dio,
    required this.secureStorage,
    this.model = AppConstants.geminiDefaultModel,
    this.configReader,
    this.onConfigUpdated,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 25),
               sendTimeout: const Duration(seconds: 15),
             ),
           );

  LlmConfig _currentConfig() {
    final reader = configReader;
    if (reader != null) {
      return reader();
    }
    return LlmConfig(
      format: LlmProviderFormat.gemini,
      baseUrl: AppConstants.geminiBaseUrl,
      model: model,
    );
  }

  /// Deterministic helper to parse Indonesian slang and formatted Rupiah amounts:
  /// - `"k"`, `"rb"`, `"ribu"` -> x 1.000
  /// - `"jt"`, `"juta"` -> x 1.000.000
  /// - `"goceng"` -> 5.000, `"ceban"` -> 10.000, `"pego"` -> 150.000, `"seceng"` -> 1.000
  static int? parseIndonesianSlangAmount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final millionMatch = _millionPattern.firstMatch(trimmed);
    if (millionMatch != null) {
      final rawNum = millionMatch.group(1)!.replaceAll(',', '.');
      final value = double.tryParse(rawNum);
      if (value != null) return (value * 1000000).round();
    }

    final thousandMatch = _thousandPattern.firstMatch(trimmed);
    if (thousandMatch != null) {
      final rawNum = thousandMatch.group(1)!.replaceAll(',', '.');
      final value = double.tryParse(rawNum);
      if (value != null) return (value * 1000).round();
    }

    final slangRules = <(RegExp, int)>[
      (_pegoPattern, 150000),
      (_cebanPattern, 10000),
      (_gocengPattern, 5000),
      (_secengPattern, 1000),
    ];
    for (final (pattern, unit) in slangRules) {
      final match = pattern.firstMatch(trimmed);
      if (match != null) {
        final mult = int.tryParse(match.group(1) ?? '') ?? 1;
        return mult * unit;
      }
    }

    final numMatch = _formattedNumberPattern.firstMatch(trimmed);
    if (numMatch != null) {
      final token = numMatch.group(1)!;
      if (RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(token)) {
        final withoutCents = token.split(',').first;
        final digitsOnly = withoutCents.replaceAll('.', '');
        return int.tryParse(digitsOnly);
      }
      final normalized = token.replaceAll(',', '.');
      final asDouble = double.tryParse(normalized);
      if (asDouble != null) return asDouble.round();
    }

    return null;
  }

  /// Ranks models so free-tier / lightweight models appear first.
  static List<String> rankModels(
    Iterable<String> rawModels, {
    required LlmProviderFormat format,
  }) {
    final filtered = <String>{};
    for (final raw in rawModels) {
      final id = raw.trim().replaceFirst(RegExp(r'^models/'), '');
      if (id.isEmpty) continue;
      final lower = id.toLowerCase();
      if (_excludedModelTokens.any(lower.contains)) continue;
      if (format == LlmProviderFormat.gemini && !lower.contains('gemini')) {
        continue;
      }
      filtered.add(id);
    }

    int scoreOf(String id) {
      final lower = id.toLowerCase();
      var score = 100;
      if (lower.endsWith(':free') || lower.contains(':free')) score -= 60;
      if (lower.contains('flash-lite')) {
        score -= 45;
      } else if (lower.contains('flash')) {
        score -= 35;
      } else if (lower.contains('mini') || lower.contains('instant')) {
        score -= 25;
      } else if (lower.contains('llama') || lower.contains('qwen')) {
        score -= 15;
      }
      if (lower.contains('3.0') || lower.contains('gemini-3')) score -= 6;
      if (lower.contains('2.5')) score -= 5;
      if (lower.contains('2.0')) score -= 4;
      if (lower.contains('exp') || lower.contains('preview')) score += 4;
      if (lower.contains('pro')) score += 12;
      return score;
    }

    final list = filtered.toList()
      ..sort((a, b) {
        final cmp = scoreOf(a).compareTo(scoreOf(b));
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    return list;
  }

  /// Fetches available models from Gemini (`GET /models`) or OpenAI-compatible
  /// (`GET /models`) endpoint, ranked with free/lightweight models first.
  Future<List<String>> fetchAvailableModels({
    LlmConfig? overrideConfig,
    String? apiKeyOverride,
  }) async {
    final config = overrideConfig ?? _currentConfig();
    final baseUrl = config.normalizedBaseUrl;
    if (baseUrl.isEmpty) {
      throw const AiParsingException(
        'Base URL proxy belum diisi',
        isRetryableOffline: false,
      );
    }

    final apiKey =
        (apiKeyOverride ?? await secureStorage.getApiKeyForFormat(config.format))
            ?.trim() ??
        '';

    if (config.format == LlmProviderFormat.gemini && apiKey.isEmpty) {
      throw const AiParsingException(
        'API Key Gemini belum diatur di Pengaturan',
        isRetryableOffline: false,
      );
    }

    try {
      if (config.format == LlmProviderFormat.gemini) {
        final url = '$baseUrl?key=${Uri.encodeQueryComponent(apiKey)}';
        final response = await _dio.get<dynamic>(
          url,
          options: Options(responseType: ResponseType.json),
        );
        final data = _decodeJsonIfNeeded(response.data);
        final rawList = data is Map<String, dynamic> ? data['models'] : null;
        if (rawList is! List) {
          throw const AiParsingException(
            'Respons daftar model Gemini tidak valid',
            isRetryableOffline: false,
          );
        }
        final names = <String>[];
        for (final item in rawList) {
          if (item is! Map) continue;
          final methods = item['supportedGenerationMethods'];
          final supportsGenerate = methods is List
              ? methods.any((m) => m.toString() == 'generateContent')
              : true;
          if (!supportsGenerate) continue;
          final name = item['name']?.toString() ?? '';
          if (name.isNotEmpty) names.add(name);
        }
        return rankModels(names, format: LlmProviderFormat.gemini);
      } else {
        final url = '$baseUrl/models';
        final headers = <String, String>{
          if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
        };
        final response = await _dio.get<dynamic>(
          url,
          options: Options(headers: headers, responseType: ResponseType.json),
        );
        final data = _decodeJsonIfNeeded(response.data);
        final rawList = data is Map<String, dynamic>
            ? (data['data'] ?? data['models'])
            : (data is List ? data : null);
        if (rawList is! List) {
          throw const AiParsingException(
            'Endpoint /models tidak mengembalikan daftar model standar',
            isRetryableOffline: false,
          );
        }
        final names = <String>[];
        for (final item in rawList) {
          if (item is String && item.trim().isNotEmpty) {
            names.add(item.trim());
          } else if (item is Map) {
            final id = (item['id'] ?? item['name'])?.toString().trim() ?? '';
            if (id.isNotEmpty) names.add(id);
          }
        }
        return rankModels(names, format: LlmProviderFormat.openAiCompatible);
      }
    } on AiParsingException {
      rethrow;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Strips accidental markdown fences, decodes JSON strictly, and validates
  /// the expected output schema.
  ParsedTransactionDraft parseStrictJson(String rawResponse) {
    var cleaned = rawResponse.trim();
    if (cleaned.isEmpty) {
      throw const AiParsingException(
        'Respons AI kosong',
        isRetryableOffline: false,
      );
    }

    if (cleaned.startsWith('```')) {
      final lines = cleaned.split('\n');
      if (lines.length >= 2) {
        lines.removeAt(0);
        if (lines.isNotEmpty && lines.last.trim() == '```') {
          lines.removeLast();
        }
        cleaned = lines.join('\n').trim();
      } else {
        cleaned = cleaned
            .replaceFirst(RegExp(r'^```(?:json)?', caseSensitive: false), '')
            .replaceFirst(RegExp(r'```$'), '')
            .trim();
      }
    }

    // Extract outermost JSON object if model prepended/appended stray prose
    if (!cleaned.startsWith('{')) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start >= 0 && end > start) {
        cleaned = cleaned.substring(start, end + 1);
      }
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(cleaned);
    } on FormatException catch (e) {
      throw AiParsingException(
        'Respons AI bukan JSON valid: ${e.message}',
        isRetryableOffline: false,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const AiParsingException(
        'Skema JSON AI harus berupa object',
        isRetryableOffline: false,
      );
    }

    if (!decoded.containsKey('is_financial_transaction')) {
      throw const AiParsingException(
        'Skema JSON AI tidak memiliki field is_financial_transaction',
        isRetryableOffline: false,
      );
    }

    final draft = ParsedTransactionDraft.fromJson(decoded);
    if (draft.isFinancialTransaction) {
      final rawType = decoded['type']?.toString().trim().toLowerCase();
      if (rawType == null || !_validTypes.contains(rawType)) {
        throw AiParsingException(
          'Tipe transaksi AI tidak valid: $rawType',
          isRetryableOffline: false,
        );
      }
    }

    return draft;
  }

  /// Parses [rawText] via active LLM provider (Gemini or OpenAI-compatible proxy)
  /// after passing the local [PrivacyGate], with automatic model fallback on
  /// HTTP 429 / 404 / 503 when enabled.
  Future<ParsedTransactionDraft> parseText(
    String rawText, {
    String? packageNameHint,
    LlmConfig? overrideConfig,
    String? apiKeyOverride,
  }) async {
    final sanitized = PrivacyGate.sanitizeOrDrop(rawText);
    if (sanitized == null) {
      return const ParsedTransactionDraft.nonFinancial(
        note: 'Diblokir oleh Pre-LLM Privacy Gate',
      );
    }

    final config = overrideConfig ?? _currentConfig();
    final baseUrl = config.normalizedBaseUrl;
    if (baseUrl.isEmpty) {
      throw const AiParsingException(
        'Base URL proxy LLM belum diatur di Pengaturan',
        isRetryableOffline: false,
      );
    }

    final apiKey =
        (apiKeyOverride ?? await secureStorage.getApiKeyForFormat(config.format))
            ?.trim() ??
        '';
    if (config.format == LlmProviderFormat.gemini && apiKey.isEmpty) {
      throw const AiParsingException(
        'API Key Gemini belum diatur di Pengaturan',
        isRetryableOffline: false,
      );
    }

    final primaryModel = config.model.trim();
    if (primaryModel.isEmpty) {
      throw const AiParsingException(
        'Model LLM belum dipilih di Pengaturan',
        isRetryableOffline: false,
      );
    }

    final appInfo = AppConstants.findAppByPackage(packageNameHint);
    final userPrompt = StringBuffer();
    if (appInfo != null) {
      userPrompt.writeln(
        'Sumber aplikasi: ${appInfo.displayName} (package: ${appInfo.packageName}, dompet: ${appInfo.walletHint})',
      );
    } else if (packageNameHint != null && packageNameHint.trim().isNotEmpty) {
      userPrompt.writeln('Sumber aplikasi: $packageNameHint');
    }
    userPrompt.write('Teks transaksi: $sanitized');

    final outcome = await _invokeWithAutoFallback(
      config: config,
      apiKey: apiKey,
      primaryModel: primaryModel,
      userPrompt: userPrompt.toString(),
    );

    var draft = parseStrictJson(outcome.contentText);

    // Deterministic enrichment fallback if LLM returned 0 amount or omitted wallet hint
    if (draft.isFinancialTransaction && draft.amount <= 0) {
      final fallbackAmount = parseIndonesianSlangAmount(sanitized);
      if (fallbackAmount != null && fallbackAmount > 0) {
        draft = draft.copyWith(amount: fallbackAmount);
      }
    }
    if (draft.isFinancialTransaction &&
        draft.walletHint == null &&
        appInfo != null) {
      draft = draft.copyWith(walletHint: appInfo.walletHint);
    }

    return draft;
  }

  /// Sends a lightweight sample transaction to verify provider, URL, API key,
  /// active model, and auto-fallback behavior.
  Future<LlmConnectionTestResult> testConnection({
    LlmConfig? overrideConfig,
    String? apiKeyOverride,
  }) async {
    final config = overrideConfig ?? _currentConfig();
    final initialModel = config.model.trim();
    final sw = Stopwatch()..start();
    try {
      final baseUrl = config.normalizedBaseUrl;
      if (baseUrl.isEmpty) {
        throw const AiParsingException(
          'Base URL proxy belum diisi',
          isRetryableOffline: false,
        );
      }
      final apiKey =
          (apiKeyOverride ??
                  await secureStorage.getApiKeyForFormat(config.format))
              ?.trim() ??
          '';
      if (config.format == LlmProviderFormat.gemini && apiKey.isEmpty) {
        throw const AiParsingException(
          'API Key Gemini belum diisi',
          isRetryableOffline: false,
        );
      }
      if (initialModel.isEmpty) {
        throw const AiParsingException(
          'Pilih atau ketik nama model terlebih dahulu',
          isRetryableOffline: false,
        );
      }

      final outcome = await _invokeWithAutoFallback(
        config: config,
        apiKey: apiKey,
        primaryModel: initialModel,
        userPrompt: 'Teks transaksi: kopi susu 18rb tunai',
      );
      final draft = parseStrictJson(outcome.contentText);
      sw.stop();

      final switched = outcome.usedModel != initialModel;
      return LlmConnectionTestResult(
        success: draft.isFinancialTransaction,
        activeModel: outcome.usedModel,
        switchedFromModel: switched ? initialModel : null,
        latencyMs: sw.elapsedMilliseconds,
        message: switched
            ? 'Auto-fallback sukses ke ${outcome.usedModel} (${sw.elapsedMilliseconds}ms)'
            : 'Terhubung ke ${outcome.usedModel} (${sw.elapsedMilliseconds}ms)',
      );
    } on AiParsingException catch (e) {
      sw.stop();
      return LlmConnectionTestResult(
        success: false,
        activeModel: initialModel,
        latencyMs: sw.elapsedMilliseconds,
        message: e.message,
      );
    } catch (e) {
      sw.stop();
      return LlmConnectionTestResult(
        success: false,
        activeModel: initialModel,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Error: $e',
      );
    }
  }

  Future<({String contentText, String usedModel})> _invokeWithAutoFallback({
    required LlmConfig config,
    required String apiKey,
    required String primaryModel,
    required String userPrompt,
  }) async {
    try {
      final text = await _callSingleModel(
        config: config,
        apiKey: apiKey,
        targetModel: primaryModel,
        userPrompt: userPrompt,
      );
      return (contentText: text, usedModel: primaryModel);
    } on AiParsingException catch (primaryError) {
      final shouldFallback =
          config.autoFallback &&
          (primaryError.statusCode == 429 ||
              primaryError.statusCode == 404 ||
              primaryError.statusCode == 503);

      if (!shouldFallback) rethrow;

      var availableModels = List<String>.from(config.cachedModels);
      if (availableModels.isEmpty) {
        try {
          availableModels = await fetchAvailableModels(
            overrideConfig: config,
            apiKeyOverride: apiKey,
          );
        } catch (_) {
          // Ignore discovery error and propagate original exception below.
        }
      }

      final candidates = availableModels
          .where((m) => m.trim().isNotEmpty && m.trim() != primaryModel)
          .take(maxFallbackAttempts)
          .toList();

      if (candidates.isEmpty) rethrow;

      AiParsingException lastError = primaryError;
      for (final candidate in candidates) {
        try {
          final text = await _callSingleModel(
            config: config,
            apiKey: apiKey,
            targetModel: candidate,
            userPrompt: userPrompt,
          );
          // Persist the working fallback model automatically
          if (onConfigUpdated != null) {
            await onConfigUpdated!(
              config.copyWith(model: candidate, cachedModels: availableModels),
            );
          }
          return (contentText: text, usedModel: candidate);
        } on AiParsingException catch (e) {
          lastError = e;
          final keepTrying =
              e.statusCode == 429 || e.statusCode == 404 || e.statusCode == 503;
          if (!keepTrying) rethrow;
        }
      }

      throw lastError;
    }
  }

  Future<String> _callSingleModel({
    required LlmConfig config,
    required String apiKey,
    required String targetModel,
    required String userPrompt,
  }) async {
    if (config.format == LlmProviderFormat.openAiCompatible) {
      return _callOpenAiCompatibleModel(
        baseUrl: config.normalizedBaseUrl,
        apiKey: apiKey,
        targetModel: targetModel,
        userPrompt: userPrompt,
      );
    }
    return _callGeminiModel(
      baseUrl: config.normalizedBaseUrl,
      apiKey: apiKey,
      targetModel: targetModel,
      userPrompt: userPrompt,
    );
  }

  Future<String> _callGeminiModel({
    required String baseUrl,
    required String apiKey,
    required String targetModel,
    required String userPrompt,
  }) async {
    final url =
        '$baseUrl/$targetModel:generateContent?key=${Uri.encodeQueryComponent(apiKey)}';
    try {
      final response = await _dio.post<dynamic>(
        url,
        data: {
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt},
              ],
            },
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'temperature': 0.1,
          },
        },
        options: Options(
          headers: const {'Content-Type': 'application/json'},
          responseType: ResponseType.json,
        ),
      );
      return _extractGeminiText(response.data);
    } on AiParsingException {
      rethrow;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<String> _callOpenAiCompatibleModel({
    required String baseUrl,
    required String apiKey,
    required String targetModel,
    required String userPrompt,
    bool includeResponseFormat = true,
  }) async {
    final url = '$baseUrl/chat/completions';
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final body = <String, dynamic>{
      'model': targetModel,
      'temperature': 0.1,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userPrompt},
      ],
      if (includeResponseFormat) 'response_format': {'type': 'json_object'},
    };

    try {
      final response = await _dio.post<dynamic>(
        url,
        data: body,
        options: Options(headers: headers, responseType: ResponseType.json),
      );
      return _extractOpenAiText(response.data);
    } on AiParsingException {
      rethrow;
    } on DioException catch (e) {
      // Some proxies/models reject response_format=json_object with HTTP 400;
      // retry once cleanly without response_format.
      if (includeResponseFormat && e.response?.statusCode == 400) {
        return _callOpenAiCompatibleModel(
          baseUrl: baseUrl,
          apiKey: apiKey,
          targetModel: targetModel,
          userPrompt: userPrompt,
          includeResponseFormat: false,
        );
      }
      throw _mapDioError(e);
    }
  }

  AiParsingException _mapDioError(DioException e) {
    final statusCode = e.response?.statusCode;
    final isNetworkError =
        e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.unknown;
    final isRetryableStatus =
        statusCode == 429 ||
        statusCode == 503 ||
        (statusCode != null && statusCode >= 500);

    if (isNetworkError || isRetryableStatus) {
      final reason = statusCode == 429
          ? 'Kuota / rate limit LLM terlampaui (HTTP 429)'
          : statusCode == 503
          ? 'Layanan LLM sedang sibuk (HTTP 503)'
          : 'Koneksi internet tidak tersedia atau timeout';
      return AiParsingException(
        reason,
        isRetryableOffline: true,
        statusCode: statusCode,
      );
    }

    final detail = _extractErrorMessage(e.response?.data) ?? e.message ?? '';
    return AiParsingException(
      'Gagal memanggil LLM API (HTTP ${statusCode ?? '-'}): $detail',
      isRetryableOffline: false,
      statusCode: statusCode,
    );
  }

  dynamic _decodeJsonIfNeeded(dynamic data) {
    if (data is String) {
      try {
        return jsonDecode(data);
      } on FormatException catch (e) {
        throw AiParsingException(
          'Respons mentah LLM bukan JSON valid: ${e.message}',
          isRetryableOffline: false,
        );
      }
    }
    return data;
  }

  String _extractGeminiText(dynamic data) {
    final decoded = _decodeJsonIfNeeded(data);
    if (decoded is Map<String, dynamic>) {
      final candidates = decoded['candidates'];
      if (candidates is List && candidates.isNotEmpty) {
        final first = candidates.first;
        if (first is Map<String, dynamic>) {
          final content = first['content'];
          if (content is Map<String, dynamic>) {
            final parts = content['parts'];
            if (parts is List && parts.isNotEmpty) {
              final textParts = parts
                  .whereType<Map<String, dynamic>>()
                  .map((p) => p['text'])
                  .whereType<String>()
                  .join('\n')
                  .trim();
              if (textParts.isNotEmpty) return textParts;
            }
          }
        }
      }
    }
    throw const AiParsingException(
      'Struktur respons Gemini tidak berisi teks kandidat',
      isRetryableOffline: false,
    );
  }

  String _extractOpenAiText(dynamic data) {
    final decoded = _decodeJsonIfNeeded(data);
    if (decoded is Map<String, dynamic>) {
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map<String, dynamic>) {
          final message = first['message'];
          if (message is Map<String, dynamic>) {
            final content = message['content'];
            if (content is String && content.trim().isNotEmpty) {
              return content.trim();
            }
            if (content is List) {
              final joined = content
                  .whereType<Map<String, dynamic>>()
                  .map((p) => p['text'])
                  .whereType<String>()
                  .join('\n')
                  .trim();
              if (joined.isNotEmpty) return joined;
            }
          }
        }
      }
    }
    throw const AiParsingException(
      'Struktur respons OpenAI-compatible tidak berisi choices[0].message.content',
      isRetryableOffline: false,
    );
  }

  String? _extractErrorMessage(dynamic data) {
    final decoded = data is String ? _tryDecode(data) : data;
    if (decoded is Map<String, dynamic>) {
      final error = decoded['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message'] as String;
      }
      if (error is String && error.isNotEmpty) {
        return error;
      }
      if (decoded['message'] is String) {
        return decoded['message'] as String;
      }
    }
    return null;
  }

  dynamic _tryDecode(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
}
