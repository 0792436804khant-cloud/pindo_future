abstract class Failure {
  final String message;
  const Failure(this.message);

  @override
  String toString() => message;
}

class ServerFailure extends Failure {
  /// HTTP status of the answer, when there was one.
  final int? statusCode;

  const ServerFailure([super.message = 'A server error occurred. Please try again later.', this.statusCode]);

  /// The server understood and said no; asking again will not change its mind.
  bool get isRefusal {
    final code = statusCode ?? 0;
    return code >= 400 && code < 500 && code != 408 && code != 429;
  }
}

class NetworkFailure extends Failure {
  const NetworkFailure([super.message = 'Cannot reach API server. Please verify Laravel is running.']);
}

/// The account is an admin account with two-step verification: the login must be repeated
/// with the 6-digit code from the authenticator app (or a recovery code).
class TwoFactorRequiredFailure extends Failure {
  const TwoFactorRequiredFailure([super.message = 'أدخل رمز التحقق بخطوتين من تطبيق المصادقة.']);
}

/// The platform administration froze this account.
class AccountSuspendedFailure extends Failure {
  const AccountSuspendedFailure([super.message = 'تم تجميد هذا الحساب من طرف إدارة المنصة. تواصل مع الدعم لمعرفة التفاصيل.']);
}

class AuthFailure extends Failure {
  const AuthFailure([super.message = 'Authentication required. Please sign in.']);
}
