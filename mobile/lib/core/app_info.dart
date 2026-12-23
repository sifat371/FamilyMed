/// Keep in step with `version:` in pubspec.yaml; a test enforces this.
const String appVersionName = '1.0.0';
const int appBuildNumber = 1;

/// Owner-approved public support inbox, supplied at build time. Empty means
/// the support row is hidden rather than showing an address that is not real.
const String supportEmail = String.fromEnvironment(
  'FAMILYMED_SUPPORT_EMAIL',
  defaultValue: '',
);
