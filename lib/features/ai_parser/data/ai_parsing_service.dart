import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/constants/app_constants.dart';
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

/// Unified Gemini BYOK LLM parser ("Satu Otak, Tiga Pintu Masuk") enforcing
/// the local [PrivacyGate] and strict JSON schema parsing.
class AiParsingService {
  static const String systemPrompt = '''
Anda adalah sistem ekstraksi transaksi keuangan personal berbahasa Indonesia.
Tugas Anda adalah membaca teks masukan (notifikasi bank/e-wallet atau catatan santai) lalu mengekstraknya ke format JSON murni tanpa markdown, tanpa backtick, dan tanpa teks pembuka/penutup.

Instruksi Parsing:
1. Identifikasi apakah teks berkaitan dengan mutasi finansial riil. Jika bukan (misal info OTP, promo, spam), set "is_financial_transaction": false.
2. Tangani terminologi nominal gaul Indonesia: "k" = 000, "rb" = 000, "jt" = 000000, "goceng" = 5000, "ceban" = 10000, "pego" = 150000, "seceng" = 1000.
3. Tentukan "type": "expense" (pengeluaran), "income" (pemasukan), atau "transfer".
4. Ekstrak nama dompet jika disebutkan atau kenali dari teks bank/e-wallet ("GoPay", "BCA", "Dana", "ShopeePay", "Tunai").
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

  final Dio _dio;
  final SecureStorageService secureStorage;
  final String model;

  AiParsingService({
    Dio? dio,
    required this.secureStorage,
    this.model = AppConstants.geminiDefaultModel,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 25),
               sendTimeout: const Duration(seconds: 15),
             ),
           );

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
      // Handle Indonesian thousand-separated currency like "25.000" or "1.500.000,00"
      if (RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(token)) {
        final withoutCents = token.split(',').first;
        final digitsOnly = withoutCents.replaceAll('.', '');
        return int.tryParse(digitsOnly);
      }
      // Handle plain decimal like "25000.00" or "25000,00"
      final normalized = token.replaceAll(',', '.');
      final asDouble = double.tryParse(normalized);
      if (asDouble != null) return asDouble.round();
    }

    return null;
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

  /// Parses [rawText] via Gemini REST API after passing the local [PrivacyGate].
  Future<ParsedTransactionDraft> parseText(
    String rawText, {
    String? packageNameHint,
  }) async {
    final sanitized = PrivacyGate.sanitizeOrDrop(rawText);
    if (sanitized == null) {
      return const ParsedTransactionDraft.nonFinancial(
        note: 'Diblokir oleh Pre-LLM Privacy Gate',
      );
    }

    final apiKey = await secureStorage.getGeminiApiKey();
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw const AiParsingException(
        'API Key Gemini belum diatur di Pengaturan',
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

    final url =
        '${AppConstants.geminiBaseUrl}/$model:generateContent?key=${Uri.encodeQueryComponent(apiKey.trim())}';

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
                {'text': userPrompt.toString()},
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

      final contentText = _extractGeminiText(response.data);
      var draft = parseStrictJson(contentText);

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
    } on AiParsingException {
      rethrow;
    } on DioException catch (e) {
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
            ? 'Kuota API Gemini terlampaui (HTTP 429)'
            : statusCode == 503
            ? 'Layanan Gemini sedang sibuk (HTTP 503)'
            : 'Koneksi internet tidak tersedia atau timeout';
        throw AiParsingException(
          reason,
          isRetryableOffline: true,
          statusCode: statusCode,
        );
      }

      final detail = _extractErrorMessage(e.response?.data) ?? e.message ?? '';
      throw AiParsingException(
        'Gagal memanggil Gemini API (HTTP ${statusCode ?? '-'}): $detail',
        isRetryableOffline: false,
        statusCode: statusCode,
      );
    }
  }

  String _extractGeminiText(dynamic data) {
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        return _extractGeminiText(decoded);
      } on FormatException catch (e) {
        throw AiParsingException(
          'Respons mentah Gemini bukan JSON valid: ${e.message}',
          isRetryableOffline: false,
        );
      }
    }
    if (data is Map<String, dynamic>) {
      final candidates = data['candidates'];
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

  String? _extractErrorMessage(dynamic data) {
    if (data is Map<String, dynamic>) {
      final error = data['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message'] as String;
      }
    }
    return null;
  }
}
