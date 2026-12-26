import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/delete_account_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/get_current_user_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/login_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/logout_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/register_usecase.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/monetization/web_handoff/join_on_web_flow.dart';
import 'package:pindo_future_mobile/features/monetization/web_handoff/web_handoff_service.dart';
import 'package:pindo_future_mobile/features/monetization/web_handoff/web_subscription_intent.dart';

class _NoSavedSession implements AuthRepository {
  @override
  Future<User?> getCurrentUser() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeHandoff implements WebHandoffService {
  final Map<String, dynamic>? answer;
  _FakeHandoff(this.answer);

  @override
  Future<Map<String, dynamic>> exchange(String code) async {
    if (answer == null) throw Exception('expired');
    return answer!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _MemoryLocal implements AuthLocalDataSource {
  String? saved;

  @override
  Future<void> saveToken(String token) async => saved = token;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

AuthController _controller() {
  final repo = _NoSavedSession();
  return AuthController(
    loginUseCase: LoginUseCase(repo),
    registerUseCase: RegisterUseCase(repo),
    getCurrentUserUseCase: GetCurrentUserUseCase(repo),
    logoutUseCase: LogoutUseCase(repo),
    deleteAccountUseCase: DeleteAccountUseCase(repo),
  );
}

void main() {
  test('review time is worded in natural Arabic', () {
    expect(reviewEtaPhrase(24), 'خلال يوم واحد');
    expect(reviewEtaPhrase(48), 'خلال يومين');
    expect(reviewEtaPhrase(72), 'خلال 3 أيام');
    expect(reviewEtaPhrase(2), 'خلال ساعتين');
    expect(reviewEtaPhrase(6), 'خلال 6 ساعات');
    expect(reviewEtaPhrase(12), 'خلال 12 ساعة');
    expect(reviewEtaPhrase(0), 'خلال يوم واحد');
  });

  test('the chosen subscription survives the trip to the website', () {
    const intent = WebSubscriptionIntent(
      cohortId: 7,
      cohortName: 'الرياضيات – 3 ثانوي',
      teacherName: 'أ. سليم',
      subject: 'الرياضيات',
      packageName: 'الباقة المتكاملة',
      packageType: 'full_bundle',
      priceDzd: 2500,
      libraryPriceDzd: 800,
    );
    final back = WebSubscriptionIntent.fromJson(intent.toJson());
    expect(back.cohortId, 7);
    expect(back.cohortName, 'الرياضيات – 3 ثانوي');
    expect(back.packageType, 'full_bundle');
    expect(back.priceDzd, 2500);
    expect(back.libraryPriceDzd, 800);
    expect(back.isQuickRenewal, isFalse);
  });

  test('an extra session or a course survives the trip too', () {
    const intent = WebSubscriptionIntent(
      cohortId: 7, sessionId: 'SES_5', courseId: 3, cohortName: 'c', teacherName: 't', subject: 's', packageName: 'p', priceDzd: 600,
    );
    final back = WebSubscriptionIntent.fromJson(intent.toJson());
    expect([back.sessionId, back.courseId], ['SES_5', 3]);
  });

  test('the one-time code is removed from the address, nothing else', () {
    expect(addressWithout(Uri.parse('https://x.app/app/?handoff=abc'), 'handoff'), '/app/');
    expect(addressWithout(Uri.parse('https://x.app/app/?handoff=abc&lang=ar#/home'), 'handoff'), '/app/?lang=ar#/home');
  });

  test('the return link carries the review time and cohort', () {
    final uri = WebHandoffService.returnToAppUri(reviewEtaHours: 24, cohortId: 7);
    expect(uri.toString(), 'pindofuture://payment-submitted?eta=24&cohort=7');
  });

  test('the website signs in with the code, keeps the session and remembers the subscription', () async {
    final controller = _controller();
    final local = _MemoryLocal();

    await controller.signInWithHandoff(
      'x' * 48,
      service: _FakeHandoff({
        'token': 'web-token',
        'user': {'id': 5, 'name': 'Amine', 'email': 'a@pindofuture.test', 'role': 'student'},
        'intent': {'cohort_id': 7, 'cohort_name': 'الرياضيات', 'teacher_name': 'T', 'subject': 'S', 'package_name': 'P', 'price_dzd': 2000},
        'review_eta_hours': 48,
      }),
      local: local,
    );

    expect(controller.isAuthenticated, isTrue);
    expect(controller.currentUser!.id, 5);
    expect(local.saved, 'web-token');
    expect(controller.pendingWebSubscription!.cohortId, 7);
    expect(controller.reviewEtaHours, 48);

    controller.clearPendingWebSubscription();
    expect(controller.pendingWebSubscription, isNull);
  });

  test('an expired code falls back to the normal sign-in', () async {
    final controller = _controller();
    await controller.signInWithHandoff('x' * 48, service: _FakeHandoff(null), local: _MemoryLocal());

    expect(controller.isAuthenticated, isFalse);
    expect(controller.status, AuthStatus.unauthenticated);
    expect(controller.pendingWebSubscription, isNull);
  });

  test('outside the Google Play build the buttons keep their payment wording', () {
    expect(WebHandoffService.joinsOnWeb, isFalse);
    expect(WebHandoffService.ctaLabel('المتابعة إلى الدفع'), 'المتابعة إلى الدفع');
  });

  testWidgets('website offers one tap back to the app after the receipt', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ReturnToAppDialog(reviewEtaHours: 24, cohortId: 7))));
    expect(find.text('العودة إلى التطبيق'), findsOneWidget);
    expect(find.textContaining('خلال يوم واحد'), findsOneWidget);
  });

  testWidgets('the app tells the student when they will join', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PaymentSubmittedDialog(reviewEtaHours: 48))));
    expect(find.textContaining('سيتم انضمامك إلى الفوج عن قريب'), findsOneWidget);
    expect(find.textContaining('خلال يومين'), findsOneWidget);
  });
}
