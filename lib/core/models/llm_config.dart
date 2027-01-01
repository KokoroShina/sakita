import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';

enum LlmProviderFormat {
  gemini('gemini'),
  openAiCompatible('openai_compatible');

  const LlmProviderFormat(this.wireValue);
  final String wireValue;

  static LlmProviderFormat fromWire(String? value) {
    if (value == 'openai_compatible') {
      return LlmProviderFormat.openAiCompatible;
    }
    return LlmProviderFormat.gemini;
  }
}

class LlmProviderPreset {
  final String id;
  final String label;
  final String subtitle;
  final LlmProviderFormat format;
  final String baseUrl;
  final String defaultModel;

  const LlmProviderPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.format,
    required this.baseUrl,
    required this.defaultModel,
  });

  static const List<LlmProviderPreset> all = [
    LlmProviderPreset(
      id: 'gemini_official',
      label: 'Google Gemini',
      subtitle: 'Langsung ke API Google (auto-fetch model gratis/ringan)',
      format: LlmProviderFormat.gemini,
      baseUrl: AppConstants.geminiBaseUrl,
      defaultModel: AppConstants.geminiDefaultModel,
    ),
    LlmProviderPreset(
      id: 'openrouter',
      label: 'OpenRouter',
      subtitle: 'Proxy OpenAI-compatible (banyak model :free)',
      format: LlmProviderFormat.openAiCompatible,
      baseUrl: 'https://openrouter.ai/api/v1',
      defaultModel: 'google/gemini-2.0-flash-exp:free',
    ),
    LlmProviderPreset(
      id: 'groq',
      label: 'Groq',
      subtitle: 'Super cepat & ada free tier (Llama / Qwen)',
      format: LlmProviderFormat.openAiCompatible,
      baseUrl: 'https://api.groq.com/openai/v1',
      defaultModel: 'llama-3.3-70b-versatile',
    ),
    LlmProviderPreset(
      id: 'custom_openai',
      label: 'Custom Proxy (OpenAI)',
      subtitle: 'Proxy sendiri / LiteLLM / CLIProxyAPI / Ollama',
      format: LlmProviderFormat.openAiCompatible,
      baseUrl: '',
      defaultModel: '',
    ),
    LlmProviderPreset(
      id: 'custom_gemini',
      label: 'Custom Proxy (Gemini)',
      subtitle: 'Reverse proxy berformat Google Gemini v1beta',
      format: LlmProviderFormat.gemini,
      baseUrl: '',
      defaultModel: AppConstants.geminiDefaultModel,
    ),
  ];
}

class LlmConfig {
  final LlmProviderFormat format;
  final String baseUrl;
  final String model;
  final List<String> cachedModels;
  final bool autoFallback;

  const LlmConfig({
    this.format = LlmProviderFormat.gemini,
    this.baseUrl = AppConstants.geminiBaseUrl,
    this.model = AppConstants.geminiDefaultModel,
    this.cachedModels = const [],
    this.autoFallback = true,
  });

  String get normalizedBaseUrl {
    var url = baseUrl.trim();
    if (url.isEmpty) {
      return format == LlmProviderFormat.gemini
          ? AppConstants.geminiBaseUrl
          : '';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (format == LlmProviderFormat.gemini && !url.endsWith('/models')) {
      if (url.endsWith('/v1beta') || url.endsWith('/v1')) {
        url = '$url/models';
      }
    }
    return url;
  }

  LlmConfig copyWith({
    LlmProviderFormat? format,
    String? baseUrl,
    String? model,
    List<String>? cachedModels,
    bool? autoFallback,
  }) {
    return LlmConfig(
      format: format ?? this.format,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      cachedModels: cachedModels ?? this.cachedModels,
      autoFallback: autoFallback ?? this.autoFallback,
    );
  }

  Map<String, dynamic> toJson() => {
    'format': format.wireValue,
    'baseUrl': baseUrl,
    'model': model,
    'cachedModels': cachedModels,
    'autoFallback': autoFallback,
  };

  factory LlmConfig.fromJson(Map<String, dynamic> json) {
    final format = LlmProviderFormat.fromWire(json['format']?.toString());
    final rawBaseUrl = json['baseUrl']?.toString().trim() ?? '';
    final rawModel = json['model']?.toString().trim() ?? '';
    final rawCached = json['cachedModels'];
    final cached = rawCached is List
        ? rawCached
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];

    return LlmConfig(
      format: format,
      baseUrl: rawBaseUrl.isNotEmpty
          ? rawBaseUrl
          : (format == LlmProviderFormat.gemini
                ? AppConstants.geminiBaseUrl
                : ''),
      model: rawModel.isNotEmpty
          ? rawModel
          : (format == LlmProviderFormat.gemini
                ? AppConstants.geminiDefaultModel
                : ''),
      cachedModels: cached,
      autoFallback: json['autoFallback'] is bool
          ? json['autoFallback'] as bool
          : true,
    );
  }

  static Future<LlmConfig> loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.llmConfigPrefKey);
      if (raw == null || raw.trim().isEmpty) {
        return const LlmConfig();
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return LlmConfig.fromJson(decoded);
      }
    } catch (_) {
      // Fallback safely to default Gemini config.
    }
    return const LlmConfig();
  }

  static Future<void> saveToPrefs(LlmConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AppConstants.llmConfigPrefKey,
      jsonEncode(config.toJson()),
    );
  }
}
