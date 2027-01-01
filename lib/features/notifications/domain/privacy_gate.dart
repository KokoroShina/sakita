import '../../../core/constants/app_constants.dart';

/// Local Pre-LLM Privacy Gate that immediately blocks and discards sensitive
/// strings (OTP, verification codes, PIN, passwords) and promotional spam
/// before any payload leaves the device.
class PrivacyGate {
  PrivacyGate._();

  static final RegExp _blockedPattern = RegExp(
    AppConstants.privacyGatePattern,
    caseSensitive: false,
  );

  static final RegExp _whitespacePattern = RegExp(r'\s+');

  /// Returns `true` if [rawText] is blank or matches any privacy/promo rule.
  static bool shouldBlock(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return true;
    return _blockedPattern.hasMatch(trimmed);
  }

  /// Returns `null` if [rawText] is blocked (immediately discarded), or a
  /// whitespace-normalized clean string safe to pass into the LLM pipeline.
  static String? sanitizeOrDrop(String rawText) {
    if (shouldBlock(rawText)) return null;
    final cleaned = rawText.replaceAll(_whitespacePattern, ' ').trim();
    if (cleaned.isEmpty || _blockedPattern.hasMatch(cleaned)) {
      return null;
    }
    return cleaned;
  }
}
