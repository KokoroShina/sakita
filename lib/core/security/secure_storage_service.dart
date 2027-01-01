import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_constants.dart';
import '../models/llm_config.dart';

class SecureStorageService {
  final FlutterSecureStorage _storage;
  final Map<String, String>? _inMemoryFallback;

  const SecureStorageService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage(),
      _inMemoryFallback = null;

  /// In-memory constructor for unit and widget tests.
  SecureStorageService.inMemory([Map<String, String>? seed])
    : _storage = const FlutterSecureStorage(),
      _inMemoryFallback = Map<String, String>.from(seed ?? const {});

  String _keyForFormat(LlmProviderFormat format) {
    return format == LlmProviderFormat.openAiCompatible
        ? AppConstants.customLlmApiKeyStorageKey
        : AppConstants.geminiApiKeyStorageKey;
  }

  Future<String?> _readKey(String storageKey) async {
    if (_inMemoryFallback != null) {
      final value = _inMemoryFallback[storageKey];
      if (value == null || value.trim().isEmpty) return null;
      return value.trim();
    }
    final value = await _storage.read(key: storageKey);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  Future<void> _writeKey(String storageKey, String apiKey) async {
    final trimmed = apiKey.trim();
    if (_inMemoryFallback != null) {
      if (trimmed.isEmpty) {
        _inMemoryFallback.remove(storageKey);
      } else {
        _inMemoryFallback[storageKey] = trimmed;
      }
      return;
    }
    if (trimmed.isEmpty) {
      await _storage.delete(key: storageKey);
    } else {
      await _storage.write(key: storageKey, value: trimmed);
    }
  }

  Future<void> _deleteKey(String storageKey) async {
    if (_inMemoryFallback != null) {
      _inMemoryFallback.remove(storageKey);
      return;
    }
    await _storage.delete(key: storageKey);
  }

  Future<String?> getApiKeyForFormat(LlmProviderFormat format) =>
      _readKey(_keyForFormat(format));

  Future<void> saveApiKeyForFormat(LlmProviderFormat format, String apiKey) =>
      _writeKey(_keyForFormat(format), apiKey);

  Future<void> clearApiKeyForFormat(LlmProviderFormat format) =>
      _deleteKey(_keyForFormat(format));

  // Backwards-compatible Gemini key accessors
  Future<String?> getGeminiApiKey() =>
      _readKey(AppConstants.geminiApiKeyStorageKey);

  Future<void> saveGeminiApiKey(String apiKey) =>
      _writeKey(AppConstants.geminiApiKeyStorageKey, apiKey);

  Future<void> clearGeminiApiKey() =>
      _deleteKey(AppConstants.geminiApiKeyStorageKey);

  Future<bool> hasGeminiApiKey() async {
    final key = await getGeminiApiKey();
    return key != null && key.isNotEmpty;
  }
}
