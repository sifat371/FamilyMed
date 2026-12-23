const apiBaseUrl = String.fromEnvironment(
  'FAMILYMED_API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);

/// True only when FAMILYMED_API_BASE_URL was supplied at build time.
const bool apiBaseUrlDefined = bool.hasEnvironment('FAMILYMED_API_BASE_URL');

/// Release builds must talk to a real https server. Returns a message to show
/// instead of starting the app, or null when the configuration is acceptable.
/// Debug and profile builds may use the local development default.
String? releaseApiBaseUrlProblem({
  required bool releaseMode,
  required bool defined,
  required String url,
}) {
  if (!releaseMode) return null;
  if (!defined || url.trim().isEmpty) {
    return 'Build configuration error: this release has no server address.\n'
        'বিল্ড কনফিগারেশনে ত্রুটি: এই রিলিজে সার্ভারের ঠিকানা নেই।';
  }
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return 'Build configuration error: the server address must start with https://.\n'
        'বিল্ড কনফিগারেশনে ত্রুটি: সার্ভারের ঠিকানা https:// দিয়ে শুরু হতে হবে।';
  }
  return null;
}
