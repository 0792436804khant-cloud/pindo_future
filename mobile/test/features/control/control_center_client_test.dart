import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/constants/algerian_education_constants.dart';
import 'package:pindo_future_mobile/core/errors/failures.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:pindo_future_mobile/features/auth/data/impersonation_service.dart';
import 'package:pindo_future_mobile/features/auth/data/models/user_model.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/delete_account_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/get_current_user_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/login_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/logout_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/register_usecase.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/auth/presentation/widgets/impersonation_banner.dart';
import 'package:pindo_future_mobile/features/classroom/services/livekit_room_service.dart';

/// Admin account protected by two-step verification; any code but 123456 is refused.
class _TwoFactorRepo implements AuthRepository {
  User? saved;

  @override
  Future<User> login({required String email, required String password, String? twoFactorCode}) async {
    if (twoFactorCode == null) throw const TwoFactorRequiredFailure();
    if (twoFactorCode != '123456') throw const TwoFactorRequiredFailure('رمز التحقق غير صحيح.');
    return saved = const User(id: 1, name: 'Root', email: 'root@pindo.test', role: UserRole.admin, token: 't');
  }

  @override
  Future<User?> getCurrentUser() async => saved;
  @override
  Future<void> logout() async => saved = null;
  @override
  Future<void> deleteAccount() async {}
  @override
  Future<String?> getSavedToken() async => saved?.token;
  @override
  Future<User> register({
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
  }) async =>
      throw UnimplementedError();
}

class _FakeRemote implements AuthRemoteDataSource {
  bool ended = false;

  @override
  Future<Map<String, dynamic>> exchangeImpersonation(String code) async {
    if (code != 'C' * 48) throw const ServerFailure('رمز الدخول غير صالح أو منتهي.');
    return {
      'token': 'imp-token',
      'user': {'id': 7, 'name': 'Student Seven', 'email': 's7@pindo.test', 'role': 'student'},
      'impersonation': {'expires_at': DateTime.now().add(const Duration(minutes: 15)).toIso8601String(), 'admin_name': 'Support', 'read_only': true},
    };
  }

  @override
  Future<void> endImpersonation(String token) async => ended = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryLocal implements AuthLocalDataSource {
  String? saved = 'own-token';
  String? sessionOnly;

  @override
  Future<String?> getToken() async => sessionOnly ?? saved;
  @override
  Future<void> saveToken(String token) async => saved = token;
  @override
  Future<void> deleteToken() async => saved = null;
  @override
  void useSessionOnlyToken(String token) => sessionOnly = token;
  @override
  void clearSessionOnlyToken() => sessionOnly = null;
}

AuthController _controller(AuthRepository repo, {ImpersonationService? impersonation}) => AuthController(
      loginUseCase: LoginUseCase(repo),
      registerUseCase: RegisterUseCase(repo),
      getCurrentUserUseCase: GetCurrentUserUseCase(repo),
      logoutUseCase: LogoutUseCase(repo),
      deleteAccountUseCase: DeleteAccountUseCase(repo),
      impersonationService: impersonation,
    );

void main() {
  group('Two-step verification at login', () {
    test('asks for the code, refuses a wrong one, accepts the right one', () async {
      final auth = _controller(_TwoFactorRepo());

      expect(await auth.login(email: 'root@pindo.test', password: 'x'), isFalse);
      expect(auth.twoFactorRequired, isTrue);

      expect(await auth.login(email: 'root@pindo.test', password: 'x', twoFactorCode: '000000'), isFalse);
      expect(auth.errorMessage, 'رمز التحقق غير صحيح.');

      expect(await auth.login(email: 'root@pindo.test', password: 'x', twoFactorCode: '123456'), isTrue);
      expect(auth.twoFactorRequired, isFalse);
      expect(auth.isAuthenticated, isTrue);
    });
  });

  group('Read-only support session', () {
    test('uses an in-memory token and gives the saved session back on exit', () async {
      final remote = _FakeRemote();
      final local = _MemoryLocal();
      final repo = _TwoFactorRepo();
      final auth = _controller(repo, impersonation: ImpersonationService(remote: remote, local: local));

      expect(await auth.startImpersonation('C' * 48), isTrue);
      expect(auth.isImpersonating, isTrue);
      expect(auth.currentUser?.name, 'Student Seven');
      expect(local.saved, 'own-token', reason: 'the device session is never overwritten');
      expect(await local.getToken(), 'imp-token');

      await auth.endImpersonation();
      expect(remote.ended, isTrue);
      expect(auth.isImpersonating, isFalse);
      expect(await local.getToken(), 'own-token');
    });

    test('a bad code leaves the app signed out with the reason', () async {
      final auth = _controller(_TwoFactorRepo(),
          impersonation: ImpersonationService(remote: _FakeRemote(), local: _MemoryLocal()));

      expect(await auth.startImpersonation('X' * 48), isFalse);
      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, contains('غير صالح'));
    });

    testWidgets('banner shows who is looking and exits', (tester) async {
      var exited = false;
      final session = ImpersonationSession(
        user: UserModel.fromJson(const {'id': 7, 'name': 'Student Seven', 'email': 's@p.t', 'role': 'student'}, token: 't'),
        adminName: 'Support',
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );

      await tester.pumpWidget(MaterialApp(
        home: ImpersonationBanner(
          session: session,
          onExit: () async => exited = true,
          child: const Scaffold(body: Text('dashboard')),
        ),
      ));

      expect(find.textContaining('وضع الدعم (قراءة فقط)'), findsOneWidget);
      expect(find.textContaining('Student Seven'), findsOneWidget);
      expect(find.text('dashboard'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('impersonation_exit')));
      expect(exited, isTrue);
    });
  });

  group('Frozen account', () {
    test('drops the session and explains why', () async {
      final repo = _TwoFactorRepo();
      final auth = _controller(repo);
      await auth.login(email: 'root@pindo.test', password: 'x', twoFactorCode: '123456');

      await auth.handleAccountSuspended('تم تجميد هذا الحساب.');

      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, 'تم تجميد هذا الحساب.');
      expect(repo.saved, isNull);
    });
  });

  group('Administration notices in class', () {
    test('only the server may send them', () {
      final room = LiveKitRoomService();
      final bytes = utf8.encode(jsonEncode({'text': 'سيتم إنهاء الحصة بعد 5 دقائق', 'severity': 'critical'}));

      expect(room.handleAdminData(bytes, fromServer: false), isFalse);
      expect(room.adminMessage, isNull);

      expect(room.handleAdminData(bytes, fromServer: true), isTrue);
      expect(room.adminMessage?.text, 'سيتم إنهاء الحصة بعد 5 دقائق');
      expect(room.adminMessage?.critical, isTrue);

      room.dismissAdminMessage();
      expect(room.adminMessage, isNull);
      room.dispose();
    });
  });

  test('all 69 wilayas are listed', () {
    expect(AlgerianEducationConstants.wilayas.length, 69);
    expect(AlgerianEducationConstants.getWilayaName(68), contains('بوسعادة'));
  });
}
