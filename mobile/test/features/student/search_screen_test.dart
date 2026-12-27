import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/profile_showcase/data/profile_showcase_api.dart';
import 'package:pindo_future_mobile/features/profile_showcase/domain/story_feed.dart';
import 'package:pindo_future_mobile/features/search/data/search_api.dart';
import 'package:pindo_future_mobile/features/search/presentation/search_screen.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_home_tab.dart';

const _people = [
  SearchResult(kind: SearchKind.teacher, id: 1, name: 'Yacine Brahimi', subtitle: 'الرياضيات', teacherId: 'TCH_1', verified: true),
  SearchResult(kind: SearchKind.teacher, id: 2, name: 'Yousra Amrani', teacherId: 'TCH_2', isLive: true),
  SearchResult(kind: SearchKind.institution, id: 3, name: 'Youth Academy', subtitle: 'أكاديمية', slug: 'youth', institutionType: 'academy'),
  SearchResult(kind: SearchKind.live, id: 4, name: 'مراجعة الدوال', teacherId: 'TCH_2', sessionId: 'SES_4', isLive: true, canJoin: true),
];

class _FakeSearch extends SearchApi {
  final calls = <String>[];
  bool fail = false;
  final slow = <String, Completer<void>>{};

  @override
  Future<SearchPage> search(String query, {String? type, int offset = 0}) async {
    calls.add('$query|$type|$offset');
    await slow[query]?.future;
    if (fail) throw Exception('offline');
    final items = _people
        .where((r) => r.name.toLowerCase().startsWith(query.toLowerCase()) && (type == null || r.kind.name == type))
        .toList();
    if (query == 'many') {
      return SearchPage([SearchResult(kind: SearchKind.cohort, id: offset + 1, name: 'فوج ${offset + 1}')], total: 2, hasMore: offset == 0);
    }
    return SearchPage(items, total: items.length);
  }
}

class _NoStories extends ProfileShowcaseApi {
  _NoStories() : super(tokenProvider: () async => null);

  @override
  Future<List<StoryFeedGroup>> fetchFeed() async => const [];
}

void main() {
  late _FakeSearch api;
  late List<SearchResult> opened;

  Future<void> pump(WidgetTester tester, {String? type}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeSearch();
    opened = [];
    await tester.pumpWidget(MaterialApp(home: SearchScreen(api: api, initialType: type, onOpen: opened.add)));
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('search_field')), text);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
  }

  Finder result(String key) => find.byKey(Key('search_result_$key'));

  testWidgets('one letter lists every account that begins with it', (tester) async {
    await pump(tester);
    expect(api.calls, isEmpty);

    await type(tester, 'y');
    expect(result('teacher_1'), findsOneWidget);
    expect(result('teacher_2'), findsOneWidget);
    expect(result('institution_3'), findsOneWidget);

    await type(tester, 'yac');
    expect(result('teacher_1'), findsOneWidget);
    expect(result('teacher_2'), findsNothing);

    await tester.tap(result('teacher_1'));
    expect(opened.single.teacherId, 'TCH_1');
  });

  testWidgets('deleting a letter shows the known results without asking again', (tester) async {
    await pump(tester);
    await type(tester, 'y');
    await type(tester, 'yac');
    final calls = api.calls.length;
    await tester.enterText(find.byKey(const Key('search_field')), 'y');
    await tester.pump();
    expect(result('teacher_2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.calls.length, calls);
  });

  testWidgets('fast typing asks once, and a slow old answer never replaces the new one', (tester) async {
    await pump(tester);
    final field = find.byKey(const Key('search_field'));
    await tester.enterText(field, 'y');
    await tester.pump(const Duration(milliseconds: 50));
    api.slow['yo'] = Completer<void>();
    await type(tester, 'yo');
    expect(api.calls, ['yo|null|0']);
    await type(tester, 'yac');
    api.slow['yo']!.complete();
    await tester.pump();
    expect(result('teacher_1'), findsOneWidget);
    expect(result('teacher_2'), findsNothing);
  });

  testWidgets('a kind lists all of it, even before typing', (tester) async {
    await pump(tester, type: 'live');
    expect(api.calls.single, '|live|0');
    expect(result('live_4'), findsOneWidget);
    expect(find.text('ادخل الآن'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search_type_teacher')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(api.calls.last, '|teacher|0');
    expect(result('live_4'), findsNothing);
    expect(result('teacher_1'), findsOneWidget);
  });

  testWidgets('more results are added below', (tester) async {
    await pump(tester);
    await type(tester, 'many');
    await tester.tap(find.byKey(const Key('search_more')));
    await tester.pump();
    await tester.pump();
    expect(api.calls.last, 'many|null|1');
    expect(find.text('فوج 1'), findsOneWidget);
    expect(find.text('فوج 2'), findsOneWidget);
    expect(find.byKey(const Key('search_more')), findsNothing);
  });

  testWidgets('no match, network errors and clearing', (tester) async {
    await pump(tester);
    await type(tester, 'zzz');
    expect(find.byKey(const Key('search_empty')), findsOneWidget);

    api.fail = true;
    await type(tester, 'you');
    expect(find.byKey(const Key('search_error')), findsOneWidget);
    api.fail = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    await tester.pump();
    expect(result('teacher_2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search_clear')));
    await tester.pump();
    expect(result('teacher_2'), findsNothing);
    expect(find.text('ابدأ بأول حرف من الاسم'), findsOneWidget);
  });

  testWidgets('the home page opens the search, on everything or on one kind', (tester) async {
    final asked = <String?>[];
    await tester.pumpWidget(MaterialApp(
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
          onSearch: asked.add,
          storiesApi: _NoStories(),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('search_entry_box')));
    await tester.tap(find.byKey(const Key('search_entry_live')));
    expect(asked, [null, 'live']);
  });

  testWidgets('the home page tells what the subscription really opens', (tester) async {
    Future<void> home(bool live, bool library) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StudentHomeTab(
            key: UniqueKey(),
            dashboardData: StudentDashboardData.fromJson({
              'student': {'id': 1, 'name': 'تلميذ'},
              'enrolled_cohorts': [
                {'cohort_id': 1, 'cohort_name': 'ف', 'remaining_sessions': 8, 'live_access': live, 'library_access': library},
              ],
            }),
            onRefresh: () {},
            onJoinLiveClassroom: (_) {},
            onOpenRecording: (_) {},
            onOpenExamBank: () {},
            onOpenWeeklySchedule: () {},
            onManageSubscriptions: () {},
            onOpenAccountSettings: () {},
            onSearch: (_) {},
            storiesApi: _NoStories(),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));
    }

    String text(String key) => tester.widget<Text>(find.byKey(Key(key), skipOffstage: false)).data!;
    await home(true, false);
    expect([text('home_remaining_sessions'), text('home_library_state')], ['8 حصص', 'غير متاحة']);
    await home(false, true);
    expect([text('home_remaining_sessions'), text('home_library_state')], ['0 حصص', 'متاحة ✓']);
  });

  test('results of a kind added later are skipped', () {
    expect(SearchResult.fromJson({'type': 'planet', 'id': 1}), isNull);
    expect(SearchResult.fromJson({'type': 'teacher', 'id': 1, 'name': 'A'})!.name, 'A');
  });
}
