class ApiConstants {
  static const String productionBaseUrl = 'https://pindofuture.com/api/v1';

  /// Automatic base URL resolution based on runtime environment:
  /// - Configurable via --dart-define=API_BASE_URL=...
  /// - Defaults to the official domain: https://pindofuture.com/api/v1
  ///   (the old Railway address keeps serving the API for apps installed before 1.0.25).
  static String get defaultBaseUrl {
    const fromEnv = String.fromEnvironment('API_BASE_URL');
    if (fromEnv.isNotEmpty) {
      return fromEnv;
    }
    return productionBaseUrl;
  }

  /// Public web origin of the backend (website, teacher showcase pages, PWA), e.g.
  /// https://pindofuture.com. Derived from the API base URL so
  /// shared links always point to a host that actually serves them.
  static String get webOrigin => defaultBaseUrl.replaceFirst(RegExp(r'/api/v1/?$'), '');

  /// Shareable teacher showcase deep link (served by GET /teacher/{teacherId}).
  static String teacherShowcaseUrl(String teacherId) => '$webOrigin/teacher/$teacherId';

  // Authentication endpoints
  static const String registerEndpoint = '/auth/register';
  static const String loginEndpoint = '/auth/login';
  static const String forgotPasswordEndpoint = '/auth/password/forgot';
  static const String resetPasswordEndpoint = '/auth/password/reset';
  static const String logoutEndpoint = '/auth/logout';
  static const String impersonationExchangeEndpoint = '/auth/impersonation/exchange';
  static const String impersonationEndEndpoint = '/auth/impersonation/end';
  static const String webHandoffEndpoint = '/auth/web-handoff';
  static const String webHandoffExchangeEndpoint = '/auth/web-handoff/exchange';
  static const String meEndpoint = '/auth/me';
  static const String deleteAccountEndpoint = '/auth/account';

  // Connection & cellular (3G/4G Mobilis/Djezzy/Ooredoo) resilient timeout durations
  static const Duration connectTimeout = Duration(seconds: 25);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const int maxIdempotentRetries = 2;
}
