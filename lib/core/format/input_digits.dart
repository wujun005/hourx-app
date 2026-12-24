/// Converts Arabic-Indic and Persian digits in phone numbers and verification
/// codes to ASCII. Other characters stay intact so validation can reject them.
String normalizeDigits(String value) =>
    value.replaceAllMapped(RegExp(r'[\u0660-\u0669\u06F0-\u06F9]'), (match) {
      final code = match.group(0)!.codeUnitAt(0);
      return String.fromCharCode(
        0x30 + code - (code >= 0x06F0 ? 0x06F0 : 0x0660),
      );
    });

bool isValidPhoneInput(String value) {
  final normalized = normalizeDigits(value).trim();
  if (!RegExp(r'^\+?[\d\s()-]+$').hasMatch(normalized)) return false;
  final digits = normalized.replaceAll(RegExp(r'\D'), '');
  return digits.length >= 7 && digits.length <= 15;
}
