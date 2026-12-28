import 'package:flutter/material.dart';
import 'core/network/api_client.dart';
import 'core/theme/app_theme.dart';
import 'core/update/android_update_checker.dart';
import 'core/update/app_update_overlay.dart';
import 'core/update/app_update_service.dart';
import 'features/auth/data/datasources/auth_local_datasource.dart';
import 'features/auth/data/datasources/auth_remote_datasource.dart';
import 'features/auth/data/impersonation_service.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/domain/entities/user.dart';
import 'features/auth/domain/usecases/delete_account_usecase.dart';
import 'features/auth/domain/usecases/get_current_user_usecase.dart';
import 'features/auth/domain/usecases/login_usecase.dart';
import 'features/auth/domain/usecases/logout_usecase.dart';
import 'features/auth/domain/usecases/register_usecase.dart';
import 'features/auth/presentation/controllers/auth_controller.dart';
import 'features/auth/presentation/screens/dashboards/admin_dashboard_screen.dart';
import 'features/auth/presentation/screens/dashboards/parent_dashboard_screen.dart';
import 'features/institutions/presentation/screens/institution_dashboard_screen.dart';
import 'features/auth/presentation/screens/dashboards/student_dashboard_screen.dart';
import 'features/auth/presentation/screens/dashboards/teacher_dashboard_screen.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/widgets/impersonation_banner.dart';
import 'features/classroom/presentation/screens/class_recorder_screen.dart';
import 'features/monetization/web_handoff/browser_address.dart';
import 'features/monetization/web_handoff/join_on_web_flow.dart';
import 'features/monetization/web_handoff/pending_subscription_launcher.dart';
import 'features/monetization/web_handoff/web_handoff_service.dart';
import 'features/notifications/presentation/widgets/notification_scope.dart';
import 'features/splash/presentation/screens/splash_screen.dart';
import 'features/teachers/presentation/open_teacher_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // LiveKit's server recorder opens `/app/?recorder=1…`: show only the class, signed in as nobody,
  // and never reload into a new build in the middle of a recording.
  final recorder = ClassRecorderApp.fromAddress(Uri.base);
  if (recorder != null) {
    runApp(recorder);
    return;
  }

  // Instantiate Clean Architecture Auth Dependencies
  final apiClient = ApiClient();
  final remoteDataSource = AuthRemoteDataSourceImpl(apiClient: apiClient);
  final localDataSource = AuthLocalDataSourceImpl();
  final authRepository = AuthRepositoryImpl(
    remoteDataSource: remoteDataSource,
    localDataSource: localDataSource,
  );

  final authController = AuthController(
    loginUseCase: LoginUseCase(authRepository),
    registerUseCase: RegisterUseCase(authRepository),
    getCurrentUserUseCase: GetCurrentUserUseCase(authRepository),
    logoutUseCase: LogoutUseCase(authRepository),
    deleteAccountUseCase: DeleteAccountUseCase(authRepository),
    impersonationService: ImpersonationService(remote: remoteDataSource, local: localDataSource),
  );

  // A frozen account is signed out wherever the server notices it.
  ApiClient.onAccountSuspended = authController.handleAccountSuspended;

  // Support staff open `/app/?impersonate=CODE` from the control center (read-only, in memory);
  // the Google Play app opens `/app/?handoff=CODE` to finish a subscription on the website;
  // everyone else resumes their saved session.
  TeacherLink.read(Uri.base);
  removeQueryParameterFromAddressBar(TeacherLink.queryParameter);
  removeQueryParameterFromAddressBar(TeacherLink.cohortParameter);
  final impersonationCode = Uri.base.queryParameters['impersonate'];
  final handoffCode = Uri.base.queryParameters[WebHandoffService.queryParameter];
  if (impersonationCode != null && impersonationCode.length == 48) {
    authController.startImpersonation(impersonationCode);
  } else if (handoffCode != null && handoffCode.length == 48) {
    removeQueryParameterFromAddressBar(WebHandoffService.queryParameter);
    authController.signInWithHandoff(handoffCode);
  } else {
    authController.checkAuthSession();
  }

  // Google Play app: back from the website after sending a receipt.
  AppReturnLinkListener.start(PindoFutureApp.navigatorKey);

  // Keep users on the latest version: web reloads into new builds, Android is offered new APKs.
  AppUpdateService.instance.start();
  AndroidUpdateChecker.instance.start();

  runApp(PindoFutureApp(authController: authController));
}

class PindoFutureApp extends StatefulWidget {
  final AuthController authController;

  const PindoFutureApp({super.key, required this.authController});

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  State<PindoFutureApp> createState() => _PindoFutureAppState();
}

class _PindoFutureAppState extends State<PindoFutureApp> {
  bool _hasSeenSplash = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Pindo Future',
          navigatorKey: PindoFutureApp.navigatorKey,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          builder: (context, child) => AppUpdateOverlay(child: child ?? const SizedBox.shrink()),
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 650),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,
            child: !_hasSeenSplash
                ? SplashScreen(
                    key: const ValueKey('splash_screen'),
                    authController: widget.authController,
                    onFinished: () {
                      if (mounted) {
                        setState(() {
                          _hasSeenSplash = true;
                        });
                      }
                    },
                  )
                : _resolveRootScreen(widget.authController),
          ),
        );
      },
    );
  }

  Widget _resolveRootScreen(AuthController controller) {
    // 1. Initial boot / token verification
    if (controller.status == AuthStatus.initial) {
      return const Scaffold(
        backgroundColor: Color(0xFF070B14),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Color(0xFF2DD4BF)),
              SizedBox(height: 16),
              Text(
                'Connecting to Pindo Future SFU Gateway...',
                style: TextStyle(fontSize: 13, color: Colors.white60),
              ),
            ],
          ),
        ),
      );
    }

    // 2. Role-Based Routing for Authenticated User
    if (controller.isAuthenticated && controller.currentUser != null) {
      final user = controller.currentUser!;
      final Widget dashboard;
      switch (user.role) {
        case UserRole.admin:
          dashboard = AdminDashboardScreen(user: user, authController: controller);
        case UserRole.teacher:
          dashboard = TeacherDashboardScreen(user: user, authController: controller);
        case UserRole.student:
          dashboard = StudentDashboardScreen(user: user, authController: controller);
        case UserRole.parent:
          dashboard = ParentDashboardScreen(user: user, authController: controller);
        case UserRole.institution:
          dashboard = InstitutionDashboardScreen(user: user, authController: controller);
      }
      // One notification session per signed-in account (polling, push, live banner).
      final scoped = NotificationScope(
        key: ValueKey('notifications_${user.id}_${user.role.name}'),
        user: user,
        authController: controller,
        child: dashboard,
      );
      final support = controller.impersonation;
      // Kept in the tree for every account so the dashboard is never rebuilt from scratch; it only
      // acts when the website was opened from the Google Play app.
      if (support == null) {
        return PendingSubscriptionLauncher(
          key: ValueKey('pending_subscription_${user.id}'),
          authController: controller,
          child: TeacherLinkLauncher(user: user, child: scoped),
        );
      }

      return ImpersonationBanner(session: support, onExit: controller.endImpersonation, child: scoped);
    }

    // 3. Unauthenticated: Show Login Screen
    return LoginScreen(authController: controller);
  }
}
