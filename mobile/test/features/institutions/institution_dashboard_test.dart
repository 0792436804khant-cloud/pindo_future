import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/delete_account_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/get_current_user_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/login_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/logout_usecase.dart';
import 'package:pindo_future_mobile/features/auth/domain/usecases/register_usecase.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/domain/institution_entities.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/screens/institution_dashboard_screen.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/screens/institution_public_screen.dart';

class _NoAuthRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AuthController _auth() {
  final repo = _NoAuthRepository();
  return AuthController(
    loginUseCase: LoginUseCase(repo),
    registerUseCase: RegisterUseCase(repo),
    getCurrentUserUseCase: GetCurrentUserUseCase(repo),
    logoutUseCase: LogoutUseCase(repo),
    deleteAccountUseCase: DeleteAccountUseCase(repo),
  );
}

Map<String, dynamic> _institution({String? headline}) => {
      'id': 7,
      'slug': 'lingua',
      'type': 'language_school',
      'type_label': 'مدرسة لغات',
      'track': 'languages',
      'name': 'مدرسة لينغوا',
      'description': 'دروس الفرنسية والإنجليزية',
      'status': 'approved',
      'status_label': 'مقبولة',
      'has_id_document': true,
      'headline': headline,
      'years_of_experience': 6,
      'stats': {'teachers': 2, 'active_cohorts': 0, 'students': 14, 'available_balance': 2550},
    };

void main() {
  testWidgets('the dashboard guides the owner and «واجهتي» saves results and profile details', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final requests = <http.Request>[];
    final api = InstitutionRemoteDataSource(
      apiClient: ApiClient(
        baseUrl: 'http://api.test/api/v1',
        client: MockClient((req) async {
          requests.add(req);
          final key = '${req.method} ${req.url.path.replaceFirst('/api/v1', '')}';
          final Object body = switch (key) {
            'GET /institution' => {'data': _institution()},
            'PATCH /institution' => {'data': _institution(headline: (jsonDecode(req.body) as Map)['headline'] as String?)},
            'GET /profile/showcase' => {
                'data': {'stories': [], 'student_results': [], 'gallery': []}
              },
            'POST /profile/items' => {
                'data': {'id': 5, 'kind': 'student_result', ...(jsonDecode(req.body) as Map<String, dynamic>)}
              },
            _ => {'data': []},
          };
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      ),
      tokenProvider: () async => 'token',
    );

    await tester.pumpWidget(MaterialApp(
      home: InstitutionDashboardScreen(
        user: const User(id: 3, name: 'أمين', email: 'owner@test.dz', role: UserRole.institution),
        authController: _auth(),
        dataSource: api,
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    // Home: status, the steps guide (account, ID card, review and the first teacher are done).
    expect(find.byKey(const Key('institution_status')), findsOneWidget);
    expect(find.byKey(const Key('institution_steps')), findsOneWidget);
    expect(find.text('4 / 6'), findsOneWidget);

    // «واجهتي»
    await tester.tap(find.byKey(const Key('tab_profile')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byKey(const Key('showcase_add_story')), findsOneWidget);
    expect(requests.any((r) => r.url.path.endsWith('/profile/showcase')), isTrue);

    // The specialties editor sits open at the top while there are none. Bring the button out from
    // under the app bar.
    expect(find.byKey(const Key('profile_specialties')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('showcase_add_result')));
    await tester.dragFrom(const Offset(200, 400), const Offset(0, 250));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('showcase_add_result')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byKey(const Key('result_name')), 'ياسمين');
    await tester.enterText(find.byKey(const Key('result_exam')), 'DELF');
    await tester.enterText(find.byKey(const Key('result_grade')), 'B2');
    await tester.tap(find.byKey(const Key('result_save')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    final itemRequest = requests.lastWhere((r) => r.url.path.endsWith('/profile/items'));
    expect(jsonDecode(itemRequest.body),
        {'kind': 'student_result', 'student_name': 'ياسمين', 'exam': 'DELF', 'grade_label': 'B2'});
    expect(find.text('ياسمين'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('profile_headline')));
    await tester.enterText(find.byKey(const Key('profile_headline')), 'تعلّم الفرنسية بثقة');
    // Scroll to the end of «واجهتي», where the save button sits above the bottom bar.
    // Let the "result added" snack bar leave first.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.dragFrom(const Offset(200, 400), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('profile_save')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    final patch = requests.lastWhere((r) => r.method == 'PATCH');
    final sent = jsonDecode(patch.body) as Map<String, dynamic>;
    expect(sent['headline'], 'تعلّم الفرنسية بثقة');
    expect(sent['years_of_experience'], 6);

    // Leave no running animations behind.
    await tester.pumpWidget(const SizedBox());
  });

  test('the profile parses the showcase fields and keeps them when the logo changes', () {
    final p = InstitutionProfile.fromJson({
      ..._institution(headline: 'Bonjour'),
      'logo_url': 'https://cdn.test/logo.png',
      'cover_url': 'https://cdn.test/cover.jpg',
      'facebook_url': 'https://facebook.com/lingua',
    });
    expect(p.headline, 'Bonjour');
    expect(p.hasShowcase, isTrue);
    final updated = p.withImages(logoUrl: 'https://cdn.test/new.png');
    expect(updated.logoUrl, 'https://cdn.test/new.png');
    expect(updated.coverUrl, 'https://cdn.test/cover.jpg');
    expect(updated.facebookUrl, 'https://facebook.com/lingua');
    expect(updated.yearsOfExperience, 6);
  });

  testWidgets('students see the school page and can go to its cohorts', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final api = InstitutionRemoteDataSource(
      apiClient: ApiClient(
        baseUrl: 'http://api.test/api/v1',
        client: MockClient((req) async {
          final body = req.url.path.endsWith('/institutions/lingua')
              ? {
                  'data': {
                    ..._institution(headline: 'تعلّم الفرنسية بثقة'),
                    'teachers': [
                      {'id': 9, 'name': 'سارة'}
                    ],
                    'cohorts': [
                      {'id': 1, 'name': 'Français B1', 'subject': 'French', 'track': 'languages', 'monthly_price': 3000}
                    ],
                    'stories': [
                      {'id': 4, 'media_type': 'text', 'text': 'التسجيلات مفتوحة'}
                    ],
                    'student_results': [
                      {'id': 2, 'student_name': 'ياسمين', 'exam': 'DELF', 'grade_label': 'B2'}
                    ],
                    'gallery': [],
                  }
                }
              : {'status': 'success', 'data': {}};
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      ),
      tokenProvider: () async => 'token',
    );

    bool? popped;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                popped = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(builder: (_) => InstitutionPublicScreen(api: api, slug: 'lingua')),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    expect(find.text('تعلّم الفرنسية بثقة'), findsOneWidget);
    expect(find.text('اضغط على الشعار لمشاهدة القصص'), findsOneWidget);
    await tester.dragFrom(const Offset(200, 600), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ياسمين'), findsOneWidget);
    expect(find.text('سارة'), findsOneWidget);

    await tester.tap(find.byKey(const Key('institution_show_cohorts')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(popped, isTrue);
  });
}
