import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/data/student_photo_api.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_my_account_tab.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _FakePhotoApi extends StudentPhotoApi {
  // Created inside the test: a completer made in setUp would not answer to pump().
  late final answer = Completer<String?>();
  final uploads = <Uint8List>[];
  int removals = 0;

  @override
  Future<String?> upload(Uint8List bytes) {
    uploads.add(bytes);
    return answer.future;
  }

  @override
  Future<void> remove() async => removals++;
}

Map<String, dynamic> _cohort({int quota = 16, int remaining = 15, bool unlimited = false, bool library = false}) => {
      'cohort_id': 7,
      'cohort_name': 'فوج الرياضيات',
      'sessions_quota': quota,
      'remaining_sessions': remaining,
      'live_access': true,
      'library_access': library,
      'unlimited_sessions': unlimited,
    };

StudentDashboardData _data({Map<String, dynamic> student = const {}, List<Map<String, dynamic>> cohorts = const [], int taught = 0, int came = 0}) =>
    StudentDashboardData.fromJson({
      'student': {'id': 5, 'name': 'سارة', 'email': 'sara@example.com', 'student_id': 'STU_ABC123', ...student},
      'enrolled_cohorts': cohorts,
      'attendance': {'attendance_rate': taught == 0 ? 100 : came * 100 ~/ taught, 'attended_sessions': came, 'total_sessions': taught},
    });

void main() {
  late _FakePhotoApi api;
  late int changed;
  late List<bool> picks;
  Uint8List? picked;

  setUp(() {
    api = _FakePhotoApi();
    changed = 0;
    picks = [];
    picked = _png;
  });

  Future<void> open(WidgetTester tester, StudentDashboardData data, {Size size = const Size(1200, 1800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: StudentMyAccountTab(
            dashboardData: data,
            onOpenAccountSettings: () {},
            onLogout: () {},
            onPhotoChanged: () => changed++,
            photoApi: api,
            pickPhoto: ({required bool camera}) async {
              picks.add(camera);
              return picked;
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.byIcon(Icons.camera_alt));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(option));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  ImageProvider? photo(WidgetTester tester) => tester.widget<CircleAvatar>(find.byType(CircleAvatar).first).foregroundImage;

  testWidgets('nothing invented is shown to a new student', (tester) async {
    await open(tester, _data());

    for (final invented in ['القبة', 'الجزائر العاصمة', 'ثانوية', 'موثّق', 'قادري', 'Samsung', '8 مواضيع', '24.5', 'آمن 100%', 'غير محدد']) {
      expect(find.textContaining(invented), findsNothing, reason: invented);
    }
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('الولاية'), findsNothing);
    expect(find.textContaining('المستوى'), findsNothing);
    expect(find.text('STU_ABC123'), findsOneWidget);
    expect(find.text('100%'), findsNothing);
    expect(find.text('لم تُعقد حصص بعد'), findsOneWidget);
    expect(find.text('لا يوجد اشتراك'), findsOneWidget);
  });

  testWidgets('the details and the balance are the real ones', (tester) async {
    await open(
      tester,
      _data(
        student: {'wilaya': 25, 'academic_level': '3 ثانوي', 'stream': 'رياضيات'},
        cohorts: [_cohort(library: true)],
        taught: 4,
        came: 3,
      ),
    );

    expect(find.textContaining('قسنطينة'), findsOneWidget);
    expect(find.text('3 ثانوي • رياضيات'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(find.text('حضرت 3 من 4'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('من 16 حصة'), findsOneWidget);
    expect(find.text('متاحة'), findsOneWidget);
    expect(find.textContaining('الرصيد: 15 حصص متبقية'), findsOneWidget);
  });

  testWidgets('a free cohort has no balance to count', (tester) async {
    await open(tester, _data(cohorts: [_cohort(quota: 0, remaining: 0, unlimited: true)]));
    expect(find.text('فوج مجاني'), findsOneWidget);
    expect(find.textContaining('الرصيد:'), findsNothing);
  });

  testWidgets('a chosen photo is sent, and "saved" appears only after the server answers', (tester) async {
    await open(tester, _data());
    expect(photo(tester), isNull);

    await choose(tester, 'اختيار صورة من معرض الصور');
    expect(picks, [false]);
    expect(api.uploads.single, _png);
    expect(photo(tester), isA<MemoryImage>());
    expect(find.text('حُفظت صورتك.'), findsNothing);

    api.answer.complete('https://example.com/storage/profile_media/u5/photo-x.png');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('حُفظت صورتك.'), findsOneWidget);
    expect(photo(tester), isA<MemoryImage>(), reason: 'no flash while the saved file loads');
    expect(changed, 1);

    // Another photo saved from another phone replaces it.
    await open(tester, _data(student: {'avatar_url': 'https://example.com/other.png'}));
    expect((photo(tester)! as NetworkImage).url, endsWith('other.png'));
  });

  testWidgets('a refused photo brings the previous one back and says why', (tester) async {
    await open(tester, _data(student: {'avatar_url': 'https://example.com/old.jpg'}));
    await choose(tester, 'التقاط صورة جديدة بالكاميرا');
    expect(picks, [true]);

    api.answer.completeError(const ServerException(message: 'حجم الصورة يجب ألا يتجاوز 6 ميغا.', statusCode: 422));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('حجم الصورة يجب ألا يتجاوز 6 ميغا.'), findsOneWidget);
    expect(find.text('حُفظت صورتك.'), findsNothing);
    expect((photo(tester)! as NetworkImage).url, 'https://example.com/old.jpg');
    expect(changed, 0);
  });

  testWidgets('closing the camera without a photo sends nothing', (tester) async {
    picked = null;
    await open(tester, _data());
    await choose(tester, 'التقاط صورة جديدة بالكاميرا');
    expect(api.uploads, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the photo can be removed', (tester) async {
    await open(tester, _data(student: {'avatar_url': 'https://example.com/old.jpg'}));
    await choose(tester, 'إزالة الصورة');
    expect(api.removals, 1);
    expect(photo(tester), isNull);
    expect(find.text('أُزيلت صورتك.'), findsOneWidget);
  });

  testWidgets('it fits a 320-wide phone with long details', (tester) async {
    await open(
      tester,
      _data(
        student: {'name': 'عبد الرحمان بن عبد القادر الطويل', 'academic_level': 'السنة الثالثة ثانوي', 'stream': 'شعبة تقني رياضي هندسة كهربائية', 'wilaya': 25},
        cohorts: [_cohort(library: true)],
      ),
      size: const Size(320, 2000),
    );
    expect(tester.takeException(), isNull);
  });
}
