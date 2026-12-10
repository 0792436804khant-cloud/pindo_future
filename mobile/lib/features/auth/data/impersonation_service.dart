import '../../../core/errors/exceptions.dart';
import '../../../core/errors/failures.dart';
import 'datasources/auth_local_datasource.dart';
import 'datasources/auth_remote_datasource.dart';
import 'models/user_model.dart';

/// A read-only support session opened from the control center (`/app/?impersonate=CODE`).
class ImpersonationSession {
  final UserModel user;
  final String adminName;
  final DateTime expiresAt;

  const ImpersonationSession({required this.user, required this.adminName, required this.expiresAt});
}

/// Trades the one-time code for a short-lived, read-only token kept in memory only, so the
/// session ends with the browser tab and never replaces a saved sign-in.
class ImpersonationService {
  final AuthRemoteDataSource remote;
  final AuthLocalDataSource local;
  String? _token;

  ImpersonationService({required this.remote, required this.local});

  bool get isActive => _token != null;

  Future<ImpersonationSession> start(String code) async {
    try {
      final data = await remote.exchangeImpersonation(code);
      final token = data['token'] as String;
      final info = (data['impersonation'] as Map?)?.cast<String, dynamic>() ?? const {};
      _token = token;
      local.useSessionOnlyToken(token);

      return ImpersonationSession(
        user: UserModel.fromJson((data['user'] as Map).cast<String, dynamic>(), token: token),
        adminName: (info['admin_name'] ?? '').toString(),
        expiresAt: DateTime.tryParse((info['expires_at'] ?? '').toString())?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 15)),
      );
    } on NetworkException catch (e) {
      throw NetworkFailure(e.message);
    } on ServerException catch (e) {
      throw ServerFailure(e.message);
    }
  }

  Future<void> end() async {
    final token = _token;
    _token = null;
    local.clearSessionOnlyToken();
    if (token == null) return;
    try {
      await remote.endImpersonation(token);
    } catch (_) {
      // The token expires on its own after 15 minutes.
    }
  }
}
