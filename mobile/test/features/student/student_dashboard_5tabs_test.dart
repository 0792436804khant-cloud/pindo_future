import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pindo_future_mobile/features/cohorts/domain/entities/cohort_offers.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/auth/presentation/screens/dashboards/student_dashboard_screen.dart';
import 'package:pindo_future_mobile/features/student/data/models/student_dashboard_model.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/student_bottom_nav_bar.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/subscription_package_modal.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/modals/algerian_payment_sheet_modal.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/views/cohort_session_history_view.dart';
import 'package:pindo_future_mobile/features/student/presentation/widgets/tabs/student_my_account_tab.dart';

// Mock minimal AuthController for widget tests
class _MockAuthController extends ChangeNotifier implements AuthController {
  @override
  User? get currentUser => const User(
        id: 1,
        name: 'Ada Lovelace',
        email: 'ada@pindofuture.com',
        role: UserRole.student,
      );

  @override
  bool get isAuthenticated => true;

  @override
  bool get isAuthenticating => false;

  @override
  String? get errorMessage => null;

  @override
  AuthStatus get status => AuthStatus.authenticated;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Student Experience 3 Pillars Architecture Tests', () {
    test('StudentDashboardData DTO correctly falls back and parses mock payload', () {
      final fallback = StudentDashboardData.fallback('Ada Lovelace', 'ada@pindofuture.com');

      expect(fallback.student.name, 'Ada Lovelace');
      expect(fallback.student.email, 'ada@pindofuture.com');
      expect(fallback.nextSession, isNotNull);
      expect(fallback.nextSession!.sessionId, 'SES_8PP4LVG1');
      expect(fallback.subscriptions.remainingCredits, 4);
      expect(fallback.subscriptions.libraryAccess, isTrue);
      expect(fallback.todaySchedule.length, 2);
      expect(fallback.recentRecordings.isNotEmpty, isTrue);
      expect(fallback.attendance.attendanceRate, 96);
      expect(fallback.notifications.length, 3);
    });

    testWidgets('StudentBottomNavBar renders 5 primary tabs with Arabic labels', (tester) async {
      int selectedTab = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: Scaffold(
            bottomNavigationBar: StudentBottomNavBar(
              currentIndex: selectedTab,
              onTap: (idx) => selectedTab = idx,
              unreadNotificationsCount: 2,
            ),
          ),
        ),
      );

      expect(find.text('الرئيسية'), findsOneWidget);
      expect(find.text('حصصي'), findsOneWidget);
      expect(find.text('الاشتراكات'), findsOneWidget);
      expect(find.text('مكتبتي'), findsOneWidget);
      expect(find.text('حسابي'), findsOneWidget);

      // Tap on Tab 1 (حصصي)
      await tester.tap(find.text('حصصي'));
      await tester.pump();
      expect(selectedTab, 1);

      // Tap on Tab 2 (الاشتراكات)
      await tester.tap(find.text('الاشتراكات'));
      await tester.pump();
      expect(selectedTab, 2);
    });

    testWidgets('StudentDashboardScreen renders 5 tabs and allows tab navigation across the 3 pillars', (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockAuthController = _MockAuthController();
      const mockUser = User(
        id: 1,
        name: 'Ada Lovelace',
        email: 'ada@pindofuture.com',
        role: UserRole.student,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: StudentDashboardScreen(
            user: mockUser,
            authController: mockAuthController,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Header & Bottom Nav
      expect(find.byType(StudentBottomNavBar), findsOneWidget);
      expect(find.text('الرئيسية'), findsOneWidget);
      expect(find.text('حصصي'), findsOneWidget);
      expect(find.text('الاشتراكات'), findsOneWidget);
      expect(find.text('مكتبتي'), findsOneWidget);
      expect(find.text('حسابي'), findsOneWidget);

      // Verify Pillar 3 on Tab 0 (Home):
      // - Teacher Stories Tray: real stories only, hidden while there are none (no server here)
      expect(find.byKey(const Key('student_stories_tray')), findsNothing);
      // - Quick Live Join Bar
      expect(find.textContaining('الانضمام السريع لحصة تفاعلية مباشرة'), findsOneWidget);
      // - Search box
      expect(find.byKey(const Key('search_entry_box')), findsOneWidget);
      // - Educational Cycles Promotional Banner
      expect(find.textContaining('الطور'), findsWidgets);
      // - Today's Master Schedule with Alarms
      expect(find.textContaining('جدول اليوم والرزنامة الأساسية'), findsOneWidget);

      // Switch to Pillar 2 (حصصي والدروس واللايف)
      await tester.tap(find.text('حصصي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('حصصي والدروس المباشرة'), findsWidgets);
      // A student with no loaded cohort sees the honest empty state, not an invented demo cohort.
      expect(find.textContaining('لم تنضم إلى أي فوج دراسي بعد'), findsOneWidget);
      expect(find.textContaining('محادثة الفوج'), findsNothing);

      // Switch to Pillar 1 (واجهة الاشتراكات والدفع)
      await tester.tap(find.text('الاشتراكات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('اشتراكاتي وباقات الدفع'), findsWidgets);
      expect(find.textContaining('دفع الاشتراك / تغيير الباقة'), findsWidgets);
      // No subscription loaded: honest "no active subscription" state instead of a fake renewable plan.
      expect(find.textContaining('لا توجد اشتراكات نشطة حالياً'), findsOneWidget);
      expect(find.textContaining('تجديد الاشتراك ⚡'), findsNothing);

      // Switch to Tab 3 (مكتبتي)
      await tester.tap(find.text('مكتبتي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('مكتبتي'), findsWidgets);

      // Switch to Tab 4 (حسابي)
      await tester.tap(find.text('حسابي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('الملف الشخصي وحسابي'), findsWidgets);
      expect(find.textContaining('جواز التعلّم وإحصائيات المواظبة'), findsOneWidget);
      expect(find.textContaining('أمان الحساب وحماية المحتوى الرقمي'), findsOneWidget);
      expect(find.textContaining('تفضيلات التنبيهات والإشعارات الذكية'), findsOneWidget);
    });

    testWidgets('Pillar 1: SubscriptionPackageModal and AlgerianPaymentSheetModal open smoothly', (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => SubscriptionPackageModal.show(
                      ctx,
                      cohortName: 'فوج النخبة للبكالوريا',
                      teacherName: 'الأستاذ بن عيسى',
                      subject: 'الرياضيات',
                      offers: const CohortOffers(live: 2500, library: 1500, bundle: 3500),
                      currentPackageType: 'live_only',
                    ),
                    child: const Text('Open Package Modal'),
                  ),
                  ElevatedButton(
                    onPressed: () => AlgerianPaymentSheetModal.show(
                      ctx,
                      cohortName: 'فوج النخبة للبكالوريا',
                      teacherName: 'الأستاذ بن عيسى',
                      subject: 'الرياضيات',
                      packageName: 'باقة الحصص فقط',
                      priceDzd: 2500,
                      isQuickRenewal: true,
                    ),
                    child: const Text('Open Payment Modal'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Open Package Modal
      await tester.tap(find.text('Open Package Modal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('اختر باقة الاشتراك المناسبة'), findsOneWidget);
      for (final offer in ['live_only', 'library_only', 'full_bundle']) {
        expect(find.byKey(Key('package_$offer')), findsOneWidget);
      }

      // Close modal
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Open Payment Modal
      await tester.tap(find.text('Open Payment Modal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('تجديد الاشتراك الفوري'), findsOneWidget);
      expect(find.textContaining('بريدي موب (BaridiMob)'), findsWidgets);
      expect(find.textContaining('البطاقة الذهبية / CIB'), findsWidgets);
      expect(find.textContaining('حوالة CCP'), findsWidgets);
    });

    testWidgets('CohortSessionHistoryView shows the real classes and the real presence', (tester) async {
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var fails = true;
      Map<String, dynamic> row(int n, String status, {bool past = true, int? recording}) => {
            'session_number': n, 'session_id': 'SES_$n', 'title': 'الدرس $n', 'date': '2027-01-0$n', 'time': '18:00',
            'status': status, 'is_past': past, 'is_live': false, 'recording_id': recording, 'has_recording': recording != null,
          };
      await tester.pumpWidget(MaterialApp(
        home: CohortSessionHistoryView(
          cohortId: '7',
          cohortName: 'فوج النخبة',
          teacherName: 'الأستاذ محمد أمين بن عيسى',
          subject: 'الرياضيات',
          studentName: 'أحمد أمين',
          studentEmail: 's@example.test',
          remainingCredits: 4,
          onJoinLiveClassroom: (_) {},
          loadSessions: (_) async => fails
              ? throw Exception('offline')
              : {'sessions': [row(5, 'قادمة ⏳', past: false), row(4, 'لم تُعقد'), row(3, 'غائب'), row(2, 'متأخر'), row(1, 'حاضر', recording: 5)]},
        ),
      ));
      await tester.pump();
      fails = false;
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('الحصة #'), findsNWidgets(5));
      Finder pill(String label, String value) => find.descendant(
          of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first, matching: find.text(value));
      expect(pill('حضرت:', '2'), findsOneWidget);
      expect(pill('غبت:', '1'), findsOneWidget);
      expect(pill('لم تُعقد:', '1'), findsOneWidget);
      expect(find.textContaining('وإذا غاب الأستاذ فلا تُحسب عليك'), findsOneWidget);
      expect(find.textContaining('92%'), findsNothing);
      expect(find.textContaining('مشاهدة التسجيل'), findsOneWidget);
      expect(find.textContaining('لا يوجد تسجيل'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('StudentMyAccountTab allows setting photo de profil and toggling preferences', (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final fallback = StudentDashboardData.fallback('أحمد أمين', 'student.amine@pindofuture.com');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudentMyAccountTab(
              dashboardData: fallback,
              onOpenAccountSettings: () {},
              onLogout: () {},
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('الملف الشخصي وحسابي'), findsOneWidget);
      expect(find.textContaining('جواز التعلّم وإحصائيات المواظبة'), findsOneWidget);
      expect(find.textContaining('أمان الحساب وحماية المحتوى الرقمي'), findsOneWidget);
      expect(find.textContaining('تفضيلات التنبيهات والإشعارات الذكية'), findsOneWidget);

      // Tap on the camera icon to open photo de profil options
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('صورة الملف الشخصي (Photo de profil)'), findsOneWidget);
      expect(find.textContaining('التقاط صورة جديدة بالكاميرا'), findsOneWidget);
      expect(find.textContaining('اختيار صورة من معرض الصور'), findsOneWidget);

      // Choose camera photo
      await tester.tap(find.textContaining('التقاط صورة جديدة بالكاميرا'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify toggle switch exists and can be tapped
      final switchFinder = find.byType(Switch).first;
      expect(switchFinder, findsOneWidget);
      await tester.tap(switchFinder);
      await tester.pump();
    });
  });
}
