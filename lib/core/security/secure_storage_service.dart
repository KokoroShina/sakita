import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_constants.dart';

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

  Future<String?> getGeminiApiKey() async {
    if (_inMemoryFallback != null) {
      return _inMemoryFallback[AppConstants.geminiApiKeyStorageKey];
    }
    final value = await _storage.read(key: AppConstants.geminiApiKeyStorageKey);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  Future<void> saveGeminiApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    if (_inMemoryFallback != null) {
      if (trimmed.isEmpty) {
        _inMemoryFallback.remove(AppConstants.geminiApiKeyStorageKey);
      } else {
        _inMemoryFallback[AppConstants.geminiApiKeyStorageKey] = trimmed;
      }
      return;
    }
    if (trimmed.isEmpty) {
      await _storage.delete(key: AppConstants.geminiApiKeyStorageKey);
    } else {
      await _storage.write(
        key: AppConstants.geminiApiKeyStorageKey,
        value: trimmed,
      );
    }
  }

  Future<void> clearGeminiApiKey() async {
    if (_inMemoryFallback != null) {
      _inMemoryFallback.remove(AppConstants.geminiApiKeyStorageKey);
      return;
    }
    await _storage.delete(key: AppConstants.geminiApiKeyStorageKey);
  }

  Future<bool> hasGeminiApiKey() async {
    final key = await getGeminiApiKey();
    return key != null && key.isNotEmpty;
  }
}
