/// Configuration template for UAT environment testing.
///
/// Never store real passwords or secrets in source code.
/// Pass test credentials via `--dart-define` at build/test time if needed.
class UatCredentials {
  UatCredentials._();

  static const String firebaseProjectId = 'myshop-8bd4d';
  static const String firebaseAuthDomain = 'myshop-8bd4d.firebaseapp.com';
  static const String firebaseRtdbUrl =
      'https://myshop-8bd4d-default-rtdb.firebaseio.com';
  static const String webAppUrl = 'https://myshop-8bd4d.web.app';

  static const String uatTestAdminEmail = String.fromEnvironment(
    'UAT_ADMIN_EMAIL',
  );
  static const String uatTestAdminPassword = String.fromEnvironment(
    'UAT_ADMIN_PASSWORD',
  );
  static const String uatTestCompanyPassword = String.fromEnvironment(
    'UAT_COMPANY_PASSWORD',
  );
}
