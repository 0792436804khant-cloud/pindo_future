import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/courses/domain/entities/academic_curriculum.dart';
import 'package:pindo_future_mobile/features/profile_showcase/data/profile_showcase_api.dart';
import 'package:pindo_future_mobile/features/profile_showcase/domain/story_feed.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/data/teacher_search_api.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_home_tab.dart';

class _NoStories extends ProfileShowcaseApi {
  _NoStories() : super(tokenProvider: () async => null);

  @override
  Future<List<StoryFeedGroup>> fetchFeed() async => const [];
}

class _FakeSearch extends TeacherSearchApi {
  final calls = <Map<String, String?>>[];
  bool fail = false;

  @override
  Future<List<TeacherDirectoryItem>> search({String query = '', String? subject, String? track}) async {
    calls.add({'q': query, 'subject': subject, 'track': track});
    if (fail) throw Exception('offline');
    if (query.toLowerCase().contains('zennir') || subject == 'الرياضيات') {
      return [
        TeacherDirectoryItem.fromJson(<String, dynamic>{
          'id': 7,
          'name': 'Mehdi Zennir',
          'teacher_id': 'T7001',
          'teaching_subjects': <dynamic>['الرياضيات'],
          'headline': 'أستاذ رياضيات',
        }),
      ];
    }
    return const [];
  }
}

void main() {
  late _FakeSearch api;
  String? opened;

  Future<void> pumpHome(WidgetTester tester) async {
    api = _FakeSearch();
    opened = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentHomeTab(
            dashboardData: StudentDashboardData.fallback('تلميذ', 's@example.com'),
            onRefresh: () {},
            onJoinLiveClassroom: (_) {},
            onOpenRecording: (_) {},
            onOpenExamBank: () {},
            onOpenWeeklySchedule: () {},
            onManageSubscriptions: () {},
            onOpenAccountSettings: () {},
            onOpenTeacherShowcase: (id) => opened = id,
            storiesApi: _NoStories(),
            teacherSearchApi: api,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Items near the top sit under the dashboard header: bring them to the middle first.
  Future<void> tapInView(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.dragFrom(const Offset(200, 400), const Offset(0, 250));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> typeSearch(WidgetTester tester, String text) async {
    final field = find.byKey(const Key('teacher_search_field'));
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 400)); // debounce
    await tester.pump(const Duration(milliseconds: 50)); // results
  }

  testWidgets('typing a teacher name asks the server and lists the teacher', (tester) async {
    await pumpHome(tester);

    await typeSearch(tester, 'mehdi zennir');

    expect(api.calls.last['q'], 'mehdi zennir');
    expect(find.byKey(const Key('teacher_search_results')), findsOneWidget);
    expect(find.text('Mehdi Zennir'), findsOneWidget);

    await tapInView(tester, find.byKey(const Key('teacher_search_result_T7001')));
    expect(opened, 'T7001');
  });

  testWidgets('typing quickly sends one request after the pause', (tester) async {
    await pumpHome(tester);
    final field = find.byKey(const Key('teacher_search_field'));
    await tester.ensureVisible(field);

    await tester.enterText(field, 'me');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'mehdi');
    await tester.pump(const Duration(milliseconds: 400));

    expect(api.calls.length, 1);
    expect(api.calls.single['q'], 'mehdi');
  });

  testWidgets('a subject chip searches that subject, languages uses the track', (tester) async {
    await pumpHome(tester);

    await tapInView(tester, find.byKey(const Key('teacher_search_chip_1')));
    expect(api.calls.last['subject'], 'الرياضيات');
    expect(find.text('Mehdi Zennir'), findsOneWidget);

    await tapInView(tester, find.byKey(const Key('teacher_search_chip_5')));
    expect(api.calls.last['track'], 'languages');
    expect(api.calls.last['subject'], isNull);
  });

  testWidgets('no match and network errors say what to do', (tester) async {
    await pumpHome(tester);

    await typeSearch(tester, 'xyz');
    expect(find.byKey(const Key('teacher_search_empty')), findsOneWidget);

    api.fail = true;
    await typeSearch(tester, 'zennir');
    expect(find.byKey(const Key('teacher_search_error')), findsOneWidget);

    api.fail = false;
    await tapInView(tester, find.text('إعادة المحاولة'));
    expect(find.text('Mehdi Zennir'), findsOneWidget);
  });

  testWidgets('clearing the box hides the results', (tester) async {
    await pumpHome(tester);

    await typeSearch(tester, 'zennir');
    expect(find.text('Mehdi Zennir'), findsOneWidget);

    await tapInView(tester, find.byKey(const Key('teacher_search_clear')));
    expect(find.text('Mehdi Zennir'), findsNothing);
    expect(find.byKey(const Key('teacher_search_results')), findsNothing);
  });
}
