import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/cohorts/data/free_cohort_api.dart';
import 'package:pindo_future_mobile/features/cohorts/presentation/widgets/free/free_join_sheet.dart';
import 'package:pindo_future_mobile/features/courses/data/datasources/course_remote_datasource.dart';
import 'package:pindo_future_mobile/features/courses/data/repositories/course_repository_impl.dart';
import 'package:pindo_future_mobile/features/courses/presentation/controllers/course_controller.dart';
import 'package:pindo_future_mobile/features/courses/presentation/screens/teacher_showcase_screen.dart';
import 'package:pindo_future_mobile/features/search/data/search_api.dart';
import 'package:pindo_future_mobile/features/search/presentation/search_screen.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/subscription_package_modal.dart';
import 'package:pindo_future_mobile/features/teachers/data/teacher_page_api.dart';
import 'package:pindo_future_mobile/features/teachers/presentation/open_teacher_page.dart';

User _user(UserRole role, {String? teacherId}) =>
    User(id: 5, name: 'تلميذ', email: 's@example.test', role: role, teacherId: teacherId, token: 'token');

Map<String, dynamic> _cohort(int id, String name, {int price = 2500, int enrolled = 4, Map<String, dynamic>? institution}) => {
      'id': id, 'cohort_code': 'C$id', 'teacher_id': 9, 'name': name, 'subject': 'الرياضيات', 'academic_level': 'ثالثة ثانوي (BAC)',
      'stream': 'علوم تجريبية', 'max_students': 30, 'enrolled_count': enrolled, 'monthly_price': price,
      'sells_live': true, 'live_sessions_price': price, 'sells_library': false, 'library_price': 0,
      'sells_bundle': false, 'bundle_price': 0, 'included_sessions_count': 8, 'institution': institution,
      'teacher': {'id': 9, 'name': 'prof de math', 'is_verified': true},
    };

class _SignedIn extends AuthLocalDataSourceImpl {
  @override
  Future<String?> getToken() async => 'token';
}

/// The server behind the page: one teacher, its cohorts, and who follows.
class _Server {
  List<Map<String, dynamic>> cohorts = [_cohort(1, 'فوج البكالوريا'), _cohort(2, 'فوج مجاني', price: 0), _cohort(3, 'فوج ممتلئ', enrolled: 30)];
  List<Map<String, dynamic>> mine = [];
  List<Map<String, dynamic>> courses = [];
  List<Map<String, dynamic>> enrolled = [];
  bool dashboardFails = false;
  bool following = false;
  bool cohortsFail = false;
  bool followFails = false;
  final List<String> calls = [];

  late final ApiClient api = ApiClient(client: MockClient((r) async {
    final path = r.url.path.replaceFirst(RegExp('^.*/api/v1'), '');
    calls.add('${r.method} $path${r.url.hasQuery ? '?${r.url.query}' : ''}');
    if (path == '/cohorts') return cohortsFail ? _json({'message': 'x'}, 422) : _json({'data': cohorts});
    if (path == '/student/cohorts') return _json({'data': mine});
    if (path == '/student/dashboard') return dashboardFails ? _json({'message': 'x'}, 422) : _json({'data': {'student': {'id': 5, 'name': 'تلميذ'}, 'enrolled_cohorts': enrolled}});
    if (path.startsWith('/cohorts/') && path.endsWith('/preview')) return _json({'message': 'x'}, 404);
    if (path.endsWith('/library')) return _json({'is_subscribed': true, 'recordings': [], 'materials': []});
    if (path == '/student/join-requests') return _json({'data': []});
    if (path == '/student/followed-teachers') {
      return _json({
        'data': [if (following) {'id': 9, 'teacher_id': 'TCH_9', 'name': 'prof de math', 'open_cohorts': 3}],
      });
    }
    if (path == '/student/followed-teachers/TCH_9') {
      if (followFails) return _json({'message': 'تعذرت المتابعة الآن'}, 422);
      following = r.method == 'POST';
      return _json({'data': {'is_following': following, 'followers': following ? 13 : 12}});
    }
    return _json({
      'data': {
        'teacher': {'id': 9, 'name': 'prof de math', 'teacher_id': 'TCH_9', 'deep_link_url': 'https://pindofuture.com/teacher/TCH_9', 'is_verified': true,
          'teaching_subjects': ['الرياضيات'], 'teaching_years': ['3AS']},
        'is_following': following,
        'platform': {'headline': 'أستاذ رياضيات', 'bio': ''},
        'metrics': {'total_courses': 0, 'total_sessions_hosted': 6, 'total_enrolled_students': 34, 'followers': 12, 'open_cohorts': cohorts.length},
        'active_session': null,
        'courses': courses,
      },
    });
  }));

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});
}

void main() {
  late _Server server;

  setUp(() {
    server = _Server();
  });

  Future<void> pump(WidgetTester tester, {UserRole role = UserRole.student, bool isOwner = false, int? first, double width = 360}) async {
    tester.view.physicalSize = Size(width, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<String?> token() async => 'token';
    await tester.pumpWidget(MaterialApp(
      home: TeacherShowcaseScreen(
        teacherId: 'TCH_9',
        viewer: _user(role),
        isOwner: isOwner,
        firstCohortId: first,
        pageApi: TeacherPageApi(apiClient: server.api, tokenProvider: token),
        freeApi: FreeCohortApi(apiClient: server.api, tokenProvider: token),
        controller: CourseController(
          courseRepository: CourseRepositoryImpl(
            remoteDataSource: CourseRemoteDataSourceImpl(apiClient: server.api),
            authLocalDataSource: _SignedIn(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder join(int id) => find.byKey(Key('teacher_cohort_join_$id'));
  bool enabled(WidgetTester tester, Finder f) => tester.widget<ButtonStyleButton>(f).onPressed != null;
  Finder inside(Finder f, String text) => find.descendant(of: f, matching: find.text(text));

  testWidgets('a student finds every cohort of the teacher with the way into each', (tester) async {
    server.mine = [{'id': 1, 'pivot': {'status': 'expired'}}];
    await pump(tester);

    expect(server.calls, contains('GET /cohorts?teacher_id=9&per_page=100'));
    expect(find.text('أفواج الأستاذ (3)'), findsOneWidget);
    expect(inside(join(1), 'انضم إلى الفوج'), findsOneWidget);
    expect(inside(join(2), 'طلب الدخول'), findsOneWidget);
    expect(inside(join(3), 'الفوج ممتلئ'), findsOneWidget);
    expect(enabled(tester, join(3)), isFalse);
    // No empty list of courses, and nothing left in English.
    expect(find.text('دورات الأستاذ'), findsNothing);
    final english = RegExp(r'\b(Courses|Enrolled|Showing|Live|Verified|Instructor|Syllabus|Found)\b');
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      expect(t.data ?? '', isNot(matches(english)));
    }
  });

  testWidgets('joining opens the payment of a paid cohort and the request of a free one', (tester) async {
    await pump(tester);
    await tester.tap(join(1));
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionPackageModal), findsOneWidget);
    Navigator.of(tester.element(find.byType(SubscriptionPackageModal))).pop();
    await tester.pumpAndSettle();

    await tester.tap(join(2));
    await tester.pumpAndSettle();
    expect(find.byType(FreeJoinSheet), findsOneWidget);
  });

  testWidgets('a member sees that they are inside', (tester) async {
    server.mine = [{'id': 1, 'pivot': {'status': 'active'}}];
    await pump(tester);
    expect(inside(join(1), 'ادخل إلى فوجك'), findsOneWidget);
  });

  Map<String, dynamic> enrolled({bool free = false, int left = 1, bool live = false}) => {
        'cohort_id': 1, 'cohort_name': 'فوج البكالوريا', 'subject': 'الرياضيات', 'teacher_name': 'prof de math',
        'sessions_quota': 8, 'sessions_attended': 8 - left, 'sessions_absent': free ? 0 : 2, 'remaining_sessions': left, 'has_remaining_sessions': left > 0,
        'unlimited_sessions': free, 'is_free': free, 'live_access': true, 'library_access': true, 'package_type': 'full_bundle',
        'ends_at': free ? null : DateTime.now().add(const Duration(days: 20)).toIso8601String().substring(0, 10),
        'renewal': free ? null : {'sells_live': true, 'live_price': 2500, 'sells_library': false, 'sells_bundle': true, 'bundle_price': 3500},
        'upcoming_sessions': [
          {'id': 1, 'session_id': 'SES_1', 'cohort_id': 1, 'title': 'الدوال الأسية', 'scheduled_at': DateTime.now().add(Duration(days: live ? 0 : 1)).toIso8601String(), 'duration_minutes': 90, 'status': 'scheduled', 'is_live': live},
        ],
      };

  for (final key in ['teacher_cohort_details_1', 'teacher_cohort_join_1']) {
    testWidgets('a member gets the real details from $key', (tester) async {
      server
        ..mine = [{'id': 1, 'pivot': {'status': 'active'}}]
        ..enrolled = [enrolled()];
      await pump(tester, width: 320);
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('my_cohort_sheet')), findsOneWidget);
      expect(find.text('بقيت 1 من 8'), findsOneWidget);
      expect(find.text('حصص غبت عنها'), findsOneWidget);
      expect(find.byKey(const Key('absence_rule')), findsOneWidget);
      expect(find.text('الدوال الأسية'), findsOneWidget);
      expect(find.byKey(const Key('my_cohort_warning')), findsOneWidget);
      expect(find.textContaining('ملاحظة الخصوصية'), findsNothing);
      await tester.tap(find.byKey(const Key('my_cohort_renew')));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionPackageModal), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a free cohort asks its member for nothing and opens its library', (tester) async {
    server
      ..mine = [{'id': 1, 'pivot': {'status': 'active'}}]
      ..enrolled = [enrolled(free: true)];
    await pump(tester);
    await tester.tap(find.byKey(const Key('teacher_cohort_details_1')));
    await tester.pumpAndSettle();
    expect(find.text('دون حد'), findsOneWidget);
    expect(find.byKey(const Key('absence_rule')), findsNothing);
    expect(find.byKey(const Key('my_cohort_renew')), findsNothing);
    expect(find.byKey(const Key('my_cohort_warning')), findsNothing);
    await tester.tap(find.byKey(const Key('my_cohort_library')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('GET /student/cohorts/1/library'));
  });

  testWidgets('a subscription that ended meanwhile falls back to the offer, a cut is tried again', (tester) async {
    server
      ..mine = [{'id': 1, 'pivot': {'status': 'active'}}]
      ..dashboardFails = true;
    await pump(tester);
    await tester.tap(find.byKey(const Key('teacher_cohort_details_1')));
    await tester.pumpAndSettle();
    server
      ..dashboardFails = false
      ..mine = [];
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('my_cohort_sheet')), findsNothing);
    expect(find.textContaining('ملاحظة الخصوصية'), findsOneWidget);
    expect(inside(join(1), 'انضم إلى الفوج'), findsOneWidget);
  });

  testWidgets('a visitor sees no invented experience or wilaya', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('teacher_cohort_details_1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('خبرة'), findsNothing);
    expect(find.textContaining('العاصمة'), findsNothing);
  });

  testWidgets('following and leaving the page', (tester) async {
    await pump(tester);
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.byKey(const Key('follow_teacher')));
    await tester.pumpAndSettle();
    expect(server.following, isTrue);
    expect(find.text('13'), findsOneWidget);
    expect(find.textContaining('تتابعه'), findsOneWidget);

    await tester.tap(find.byKey(const Key('follow_teacher')));
    await tester.pumpAndSettle();
    expect(server.following, isFalse);
    expect(find.text('متابعة الأستاذ'), findsOneWidget);
  });

  testWidgets('a refused follow says why and changes nothing', (tester) async {
    server.followFails = true;
    await pump(tester);
    await tester.tap(find.byKey(const Key('follow_teacher')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تعذرت المتابعة الآن'), findsOneWidget);
    expect(find.text('متابعة الأستاذ'), findsOneWidget);
  });

  testWidgets('parents and the teacher see the cohorts without buttons for students', (tester) async {
    await pump(tester, role: UserRole.parent);
    expect(find.text('أفواج الأستاذ (3)'), findsOneWidget);
    expect(find.text('ينضم التلميذ من حسابه'), findsNWidgets(3));
    expect(find.byKey(const Key('follow_teacher')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, role: UserRole.teacher, isOwner: true);
    expect(find.text('هكذا يراه التلاميذ'), findsNWidgets(3));
    expect(find.byKey(const Key('follow_teacher')), findsNothing);
    expect(server.calls.where((c) => c.contains('/student/')), isEmpty);
  });

  testWidgets('the cohort that led here comes first', (tester) async {
    await pump(tester, first: 3);
    expect(tester.getTopLeft(find.byKey(const Key('teacher_cohort_3'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('teacher_cohort_1'))).dy));
  });

  testWidgets('no cohort yet, then a failed connection that is tried again', (tester) async {
    server.cohorts = [];
    await pump(tester);
    expect(find.byKey(const Key('teacher_cohorts_empty')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    server.cohortsFail = true;
    await pump(tester);
    expect(find.byKey(const Key('teacher_cohorts_error')), findsOneWidget);
    server
      ..cohortsFail = false
      ..cohorts = [_cohort(1, 'فوج البكالوريا')];
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('teacher_cohort_1')), findsOneWidget);
  });

  testWidgets('courses still show, on a narrow phone too', (tester) async {
    server.courses = [{'id': 4, 'title': 'دورة الدوال', 'description': 'شرح', 'category': 'math', 'price': 1000, 'is_free': false, 'status': 'published'}];
    server.cohorts = [_cohort(1, 'فوج المدرسة', institution: {'id': 2, 'name': 'مدرسة النجاح'})];
    await pump(tester, width: 320);
    expect(find.text('دورات الأستاذ'), findsOneWidget);
    expect(find.text('دورة الدوال'), findsOneWidget);
    expect(find.text('مدرسة النجاح'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the search offers the followed teachers first', (tester) async {
    server.following = true;
    final opened = <SearchResult>[];
    await tester.pumpWidget(MaterialApp(
      home: SearchScreen(
        onOpen: opened.add,
        followed: TeacherPageApi(apiClient: server.api, tokenProvider: () async => 'token').followed,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('أساتذة تتابعهم'), findsOneWidget);
    await tester.tap(find.text('prof de math'));
    expect(opened.single.teacherId, 'TCH_9');
  });

  test('only a real teacher code is taken from the address', () {
    TeacherLink.read(Uri.parse('https://pindofuture.com/app/?teacher=TCH_NOB6J2&cohort=7'));
    expect((TeacherLink.pending, TeacherLink.pendingCohort), ('TCH_NOB6J2', 7));
    TeacherLink.read(Uri.parse('https://pindofuture.com/app/?teacher=../admin'));
    expect(TeacherLink.pending, isNull);
    TeacherLink.read(Uri.parse('https://pindofuture.com/app/'));
    expect(TeacherLink.pending, isNull);
  });
}
