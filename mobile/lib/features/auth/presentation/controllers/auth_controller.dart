import 'package:flutter/material.dart';
import '../../../../core/errors/failures.dart';
import '../../../monetization/web_handoff/web_handoff_service.dart';
import '../../../monetization/web_handoff/web_subscription_intent.dart';
import '../../data/datasources/auth_local_datasource.dart';
import '../../data/impersonation_service.dart';
import '../../data/models/user_model.dart';
import '../../domain/entities/user.dart';
import '../../domain/usecases/delete_account_usecase.dart';
import '../../domain/usecases/get_current_user_usecase.dart';
import '../../domain/usecases/login_usecase.dart';
import '../../domain/usecases/logout_usecase.dart';
import '../../domain/usecases/register_usecase.dart';

enum AuthStatus {
  initial,
  unauthenticated,
  authenticating,
  authenticated,
  error,
}

class AuthController extends ChangeNotifier {
  final LoginUseCase loginUseCase;
  final RegisterUseCase registerUseCase;
  final GetCurrentUserUseCase getCurrentUserUseCase;
  final LogoutUseCase logoutUseCase;
  final DeleteAccountUseCase deleteAccountUseCase;

  /// Optional: read-only support sessions opened from the control center (web).
  final ImpersonationService? impersonationService;

  AuthStatus _status = AuthStatus.initial;
  User? _currentUser;
  String? _errorMessage;
  bool _twoFactorRequired = false;
  ImpersonationSession? _impersonation;
  WebSubscriptionIntent? _pendingWebSubscription;
  int _reviewEtaHours = 24;

  AuthController({
    required this.loginUseCase,
    required this.registerUseCase,
    required this.getCurrentUserUseCase,
    required this.logoutUseCase,
    required this.deleteAccountUseCase,
    this.impersonationService,
  });

  AuthStatus get status => _status;
  User? get currentUser => _currentUser;
  String? get errorMessage => _errorMessage;

  /// True after a login attempt for an admin account that needs its two-step code.
  bool get twoFactorRequired => _twoFactorRequired;

  /// The read-only support session in progress, if any.
  ImpersonationSession? get impersonation => _impersonation;
  bool get isImpersonating => _impersonation != null;

  /// Web app opened from the Google Play app: the subscription to finish right after sign-in.
  WebSubscriptionIntent? get pendingWebSubscription => _pendingWebSubscription;

  /// Receipt review time announced with the pending subscription, in hours.
  int get reviewEtaHours => _reviewEtaHours;

  /// The pending subscription has been shown; do not show it again.
  void clearPendingWebSubscription() {
    _pendingWebSubscription = null;
  }

  bool get isAuthenticating => _status == AuthStatus.authenticating;
  bool get isAuthenticated => _status == AuthStatus.authenticated && _currentUser != null;

  /// Check whether a persistent session exists on startup
  Future<void> checkAuthSession() async {
    _status = AuthStatus.authenticating;
    notifyListeners();

    try {
      final user = await getCurrentUserUseCase();
      if (user != null) {
        _currentUser = user;
        _status = AuthStatus.authenticated;
      } else {
        _currentUser = null;
        _status = AuthStatus.unauthenticated;
      }
    } catch (_) {
      _currentUser = null;
      _status = AuthStatus.unauthenticated;
    } finally {
      notifyListeners();
    }
  }

  /// Perform user login
  Future<bool> login({
    required String email,
    required String password,
    String? twoFactorCode,
  }) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    _twoFactorRequired = false;
    notifyListeners();

    try {
      final user = await loginUseCase(email: email, password: password, twoFactorCode: twoFactorCode);
      _currentUser = user;
      _status = AuthStatus.authenticated;
      notifyListeners();
      return true;
    } on Failure catch (f) {
      _twoFactorRequired = f is TwoFactorRequiredFailure;
      _errorMessage = f.message;
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'An unexpected error occurred: $e';
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }
  }

  /// Perform user registration
  Future<bool> register({
    required String name,
    required String email,
    String? phone,
    required String password,
    required String passwordConfirmation,
    required UserRole role,
    String? teacherId,
    String? studentId,
    String? relationship,
    List<String>? teachingLevels,
    List<String>? teachingYears,
    List<String>? teachingSubjects,
    Map<String, dynamic>? institution,
  }) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final user = await registerUseCase(
        name: name,
        email: email,
        phone: phone,
        password: password,
        passwordConfirmation: passwordConfirmation,
        role: role,
        teacherId: teacherId,
        studentId: studentId,
        relationship: relationship,
        teachingLevels: teachingLevels,
        teachingYears: teachingYears,
        teachingSubjects: teachingSubjects,
        institution: institution,
      );

      _currentUser = user;
      _status = AuthStatus.authenticated;
      notifyListeners();
      return true;
    } on Failure catch (f) {
      _errorMessage = f.message;
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'An unexpected error occurred: $e';
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }
  }

  /// Runs while the session token is still valid, just before logging out
  /// (e.g. unregistering this phone from push notifications).
  Future<void> Function()? beforeLogout;

  /// Opens a read-only support session from a control-center code. Nothing is saved on
  /// the device: closing the tab or pressing "exit" ends it.
  Future<bool> startImpersonation(String code) async {
    final service = impersonationService;
    if (service == null) return false;
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();
    try {
      final session = await service.start(code);
      _impersonation = session;
      _currentUser = session.user;
      _status = AuthStatus.authenticated;
      return true;
    } on Failure catch (f) {
      _errorMessage = f.message;
      _currentUser = null;
      _status = AuthStatus.unauthenticated;
      return false;
    } finally {
      notifyListeners();
    }
  }

  /// Web app: signs in with the one-time code from the Google Play app and keeps the session,
  /// then remembers which subscription to open. Falls back to the saved session when the code
  /// is no longer valid.
  Future<void> signInWithHandoff(String code, {WebHandoffService? service, AuthLocalDataSource? local}) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();
    try {
      final data = await (service ?? WebHandoffService.instance).exchange(code);
      final token = data['token'] as String;
      await (local ?? AuthLocalDataSourceImpl()).saveToken(token);
      _currentUser = UserModel.fromJson((data['user'] as Map).cast<String, dynamic>(), token: token);
      final intent = (data['intent'] as Map?)?.cast<String, dynamic>();
      _pendingWebSubscription = intent == null || intent.isEmpty ? null : WebSubscriptionIntent.fromJson(intent);
      _reviewEtaHours = int.tryParse('${data['review_eta_hours']}') ?? 24;
      _status = AuthStatus.authenticated;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'انتهت صلاحية رابط الدخول. سجّل الدخول أو ارجع إلى التطبيق واضغط «انضم معنا» مرة أخرى.';
      await checkAuthSession();
    }
  }

  /// Ends the support session and returns to whatever session the device had before.
  Future<void> endImpersonation() async {
    await impersonationService?.end();
    _impersonation = null;
    _currentUser = null;
    _status = AuthStatus.initial;
    notifyListeners();
    await checkAuthSession();
  }

  /// The administration froze this account: drop the session and explain why on the login screen.
  Future<void> handleAccountSuspended(String message) async {
    if (_currentUser == null && _status != AuthStatus.authenticated) return;
    if (isImpersonating) {
      await endImpersonation();
      return;
    }
    try {
      await logoutUseCase();
    } catch (_) {}
    _currentUser = null;
    _status = AuthStatus.unauthenticated;
    _errorMessage = message;
    notifyListeners();
  }

  /// Log out user
  Future<void> logout() async {
    if (isImpersonating) {
      await endImpersonation();
      return;
    }
    try {
      final hook = beforeLogout;
      if (hook != null) {
        try {
          await hook().timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
      await logoutUseCase();
    } finally {
      _currentUser = null;
      _status = AuthStatus.unauthenticated;
      _errorMessage = null;
      notifyListeners();
    }
  }

  /// Permanently delete account (Apple Guideline 5.1.1(v) compliance)
  Future<bool> deleteAccount() async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      await deleteAccountUseCase();
      _currentUser = null;
      _status = AuthStatus.unauthenticated;
      _errorMessage = null;
      notifyListeners();
      return true;
    } on Failure catch (f) {
      _errorMessage = f.message;
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Account deletion failed: $e';
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }
  }
}
