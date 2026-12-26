import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../domain/entities/user.dart';
import '../controllers/auth_controller.dart';
import '../widgets/privacy_policy_modal.dart';
import '../widgets/forgot_password_sheet.dart';
import '../../../../core/constants/algerian_education_constants.dart';
import '../../../../core/widgets/glassmorphism.dart';

class LoginScreen extends StatefulWidget {
  final AuthController authController;

  const LoginScreen({
    super.key,
    required this.authController,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _signInFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();

  // Sign In Controllers
  final _loginEmailController = TextEditingController();
  final _loginPasswordController = TextEditingController();
  bool _loginObscurePassword = true;

  // Register Controllers
  final _registerNameController = TextEditingController();
  final _registerEmailController = TextEditingController();
  final _registerPhoneController = TextEditingController();
  final _registerPasswordController = TextEditingController();
  final _registerConfirmPasswordController = TextEditingController();
  final _registerTeacherIdController = TextEditingController();
  final _registerStudentIdController = TextEditingController();
  final _registerSubjectsController = TextEditingController();

  // Language school / academy registration
  final _registerInstitutionNameController = TextEditingController();
  String _institutionType = 'language_school';
  int? _institutionWilaya;

  // Teacher Classification Form State
  final List<String> _teacherAvailableLevels = [
    'Primary School (Primaire)',
    'Middle School (CEM)',
    'High School (Secondary)',
    'University & Higher Ed',
  ];
  final Set<String> _teacherSelectedLevels = {'High School (Secondary)'};

  /// Arabic labels of the levels (the stored values stay as the server already knows them).
  static const Map<String, String> _teacherLevelLabels = {
    'Primary School (Primaire)': 'الابتدائي',
    'Middle School (CEM)': 'المتوسط',
    'High School (Secondary)': 'الثانوي',
    'University & Higher Ed': 'الجامعي والتعليم العالي',
  };

  final List<String> _teacherAvailableYears = [
    '1AP', '2AP', '3AP', '4AP', '5AP',
    '1AM', '2AM', '3AM', '4AM (BEM)',
    '1AS', '2AS', '3AS (BAC)',
    'L1', 'L2', 'L3', 'M1', 'M2',
    'Ingéniorat / CP', 'Sciences Médicales', 'Doctorat / Résidanat',
  ];
  final Set<String> _teacherSelectedYears = {'3AS (BAC)', '2AS'};
  String _selectedRegisterUnivSpecialty = AlgerianEducationConstants.universitySpecialties.first;

  UserRole _registerRole = UserRole.student;
  bool _registerObscurePassword = true;
  bool _registerObscureConfirmPassword = true;
  bool _agreedToSecurityPolicy = true;

  // Tabs: 0 = Sign In, 1 = Create Account
  int _activeTabIndex = 0;

  // On mobile phones (< 960px), present the animated brand feature showcase before login/register
  bool _showMobileShowcaseIntro = true;

  // Ambient mesh animation
  late AnimationController _ambientAnimationController;

  @override
  void initState() {
    super.initState();
    _ambientAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat(reverse: true);

    _registerPasswordController.addListener(() {
      setState(() {});
    });
    _registerConfirmPasswordController.addListener(() {
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ambientAnimationController.dispose();
    _loginEmailController.dispose();
    _loginPasswordController.dispose();
    _registerNameController.dispose();
    _registerEmailController.dispose();
    _registerPhoneController.dispose();
    _registerPasswordController.dispose();
    _registerConfirmPasswordController.dispose();
    _registerTeacherIdController.dispose();
    _registerStudentIdController.dispose();
    _registerSubjectsController.dispose();
    _registerInstitutionNameController.dispose();
    super.dispose();
  }

  // Password Security Analysis Engine
  int _calculatePasswordStrength(String password) {
    if (password.isEmpty) return 0;
    int score = 0;
    if (password.length >= 8) score++;
    if (password.contains(RegExp(r'[A-Z]'))) score++;
    if (password.contains(RegExp(r'[a-z]'))) score++;
    if (password.contains(RegExp(r'[0-9]'))) score++;
    if (password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'))) score++;
    return score;
  }

  String _getPasswordStrengthLabel(int score) {
    switch (score) {
      case 0:
        return 'لم تُكتب كلمة سر';
      case 1:
        return 'ضعيفة جداً';
      case 2:
        return 'ضعيفة';
      case 3:
        return 'متوسطة';
      case 4:
        return 'قوية';
      case 5:
        return 'قوية جداً';
      default:
        return 'متوسطة';
    }
  }

  Color _getPasswordStrengthColor(int score) {
    switch (score) {
      case 1:
        return const Color(0xFFEF4444);
      case 2:
        return const Color(0xFFF97316);
      case 3:
        return const Color(0xFFFBBF24);
      case 4:
        return const Color(0xFF3B82F6);
      case 5:
        return const Color(0xFF10B981);
      default:
        return Colors.grey.shade400;
    }
  }

  Future<void> _submitSignIn() async {
    if (!(_signInFormKey.currentState?.validate() ?? false)) return;
    var success = await widget.authController.login(
      email: _loginEmailController.text.trim(),
      password: _loginPasswordController.text,
    );
    // Admin accounts protected by two-step verification: ask for the authenticator code.
    while (!success && widget.authController.twoFactorRequired && mounted) {
      final code = await _askTwoFactorCode(widget.authController.errorMessage);
      if (code == null) break;
      success = await widget.authController.login(
        email: _loginEmailController.text.trim(),
        password: _loginPasswordController.text,
        twoFactorCode: code,
      );
    }
    // Hand the browser / password manager the email + password that really signed in, so it
    // saves them for this account (and never attaches the password to another saved account).
    // A failed attempt is discarded so a wrong password is never offered for saving.
    TextInput.finishAutofillContext(shouldSave: success);
  }

  Future<void> _forgotPassword() async {
    final messenger = ScaffoldMessenger.of(context);
    final email = await ForgotPasswordSheet.show(context, initialEmail: _loginEmailController.text.trim());
    if (email == null || !mounted) return;
    _loginEmailController.text = email;
    _loginPasswordController.clear();
    messenger.showSnackBar(const SnackBar(
      content: Text('تم تغيير كلمة السر. ادخل الآن بكلمة السر الجديدة.', textDirection: TextDirection.rtl),
      backgroundColor: Color(0xFF10B981),
    ));
  }

  Future<String?> _askTwoFactorCode(String? message) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('التحقق بخطوتين'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(message ?? 'أدخل الرمز المكوّن من 6 أرقام من تطبيق المصادقة.'),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('two_factor_code_field'),
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.visiblePassword,
                textAlign: TextAlign.center,
                maxLength: 21,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(hintText: '123456 أو رمز استرداد'),
                onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  void _submitRegister() async {
    if (!_agreedToSecurityPolicy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('وافق على سياسة الاستخدام والأمان للمتابعة.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    if (_registerRole == UserRole.teacher) {
      if (_teacherSelectedLevels.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اختر طوراً تعليمياً واحداً على الأقل تدرّسه.'),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        return;
      }
      if (_teacherSelectedYears.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اختر سنة دراسية واحدة على الأقل تدرّسها.'),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        return;
      }
      if (_registerSubjectsController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اكتب المادة أو المواد التي تدرّسها.'),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        return;
      }
    }

    if (_registerFormKey.currentState?.validate() ?? false) {
      final success = await widget.authController.register(
        name: _registerNameController.text.trim(),
        email: _registerEmailController.text.trim(),
        phone: _registerPhoneController.text.trim(),
        password: _registerPasswordController.text,
        passwordConfirmation: _registerConfirmPasswordController.text,
        role: _registerRole,
        teacherId: _registerRole == UserRole.teacher && _registerTeacherIdController.text.trim().isNotEmpty
            ? _registerTeacherIdController.text.trim()
            : null,
        studentId: _registerRole == UserRole.parent && _registerStudentIdController.text.trim().isNotEmpty
            ? _registerStudentIdController.text.trim()
            : null,
        teachingLevels: _registerRole == UserRole.teacher ? _teacherSelectedLevels.toList() : null,
        teachingYears: _registerRole == UserRole.teacher ? _teacherSelectedYears.toList() : null,
        teachingSubjects: _registerRole == UserRole.teacher
            ? _registerSubjectsController.text
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList()
            : null,
        institution: _registerRole == UserRole.institution
            ? {
                'institution_type': _institutionType,
                'institution_name': _registerInstitutionNameController.text.trim(),
                if (_institutionWilaya != null) 'wilaya': _institutionWilaya,
              }
            : null,
      );

      if (success && mounted) {
        TextInput.finishAutofillContext();
        // Authenticated user is automatically routed by main.dart ListenableBuilder
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authController = widget.authController;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
      backgroundColor: const Color(0xFF070B14),
      body: Stack(
        children: [
          // 1. Deep Cosmic Radial & Mesh Gradient Background
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.2, -0.4),
                  radius: 1.4,
                  colors: [
                    Color(0xFF1E1B4B), // Cosmic Indigo
                    Color(0xFF0F172A), // Slate Navy
                    Color(0xFF070B14), // Deep Midnight
                  ],
                  stops: [0.0, 0.50, 1.0],
                ),
              ),
            ),
          ),

          // 2. Animated Ambient Gradient Glow Orbs
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _ambientAnimationController,
              builder: (context, _) {
                final val = _ambientAnimationController.value;
                return CustomPaint(
                  painter: _AmbientGlowPainter(animationValue: val),
                );
              },
            ),
          ),

          // 3. Foreground Responsive Content
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: MediaQuery.sizeOf(context).width < 460 ? 16 : 24,
                  vertical: 28,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWideScreen = constraints.maxWidth >= 960;

                      if (isWideScreen) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Left Brand Hero Showcase
                            Expanded(
                              flex: 5,
                              child: _buildHeroShowcase(),
                            ),
                            const SizedBox(width: 50),

                            // Right Glassmorphic Auth Card
                            Expanded(
                              flex: 6,
                              child: _buildAuthGlassCard(authController),
                            ),
                          ],
                        );
                      } else {
                        return AnimatedSwitcher(
                          duration: const Duration(milliseconds: 450),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.04),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: _showMobileShowcaseIntro
                              ? KeyedSubtree(
                                  key: const ValueKey('mobile_showcase_intro'),
                                  child: _buildMobileAnimatedShowcaseIntro(),
                                )
                              : KeyedSubtree(
                                  key: const ValueKey('mobile_auth_workspace'),
                                  child: Column(
                                    children: [
                                      _buildCompactMobileHeader(),
                                      const SizedBox(height: 14),
                                      InkWell(
                                        onTap: () => setState(() => _showMobileShowcaseIntro = true),
                                        borderRadius: BorderRadius.circular(999),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: const Color(0xFF2DD4BF).withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.auto_awesome, color: Color(0xFF2DD4BF), size: 15),
                                              SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  'عرض مميزات المنصة',
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: Color(0xFF5EEAD4),
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 18),
                                      _buildAuthGlassCard(authController),
                                    ],
                                  ),
                                ),
                        );
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  // ==========================================
  // Mobile Animated Showcase Intro (Before Auth)
  // ==========================================
  Widget _buildMobileAnimatedShowcaseIntro() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('mobile_showcase_skip_btn'),
            onPressed: () => setState(() => _showMobileShowcaseIntro = false),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF94A3B8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
            ),
            icon: const Text(
              'تخطي',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            label: const Icon(Icons.arrow_forward_rounded, size: 15),
          ),
        ),
        const SizedBox(height: 8),
        _buildHeroShowcase(isCompactMobile: true),
        const SizedBox(height: 24),
        GlassmorphicScaleButton(
          key: const Key('mobile_showcase_continue_btn'),
          onPressed: () => setState(() {
            _activeTabIndex = 1;
            _showMobileShowcaseIntro = false;
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0D9488), Color(0xFF2563EB)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2DD4BF).withValues(alpha: 0.30),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 19),
                SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'ابدأ الآن: إنشاء حساب أو الدخول',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
              ],
            ),
          ),
        )
            .animate()
            .fadeIn(delay: 520.ms, duration: 420.ms)
            .slideY(begin: 0.18, end: 0, delay: 520.ms, duration: 420.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () => setState(() {
              _activeTabIndex = 0;
              _showMobileShowcaseIntro = false;
            }),
            child: const Text(
              'لديك حساب بالفعل؟ تسجيل الدخول',
              style: TextStyle(
                color: Color(0xFF5EEAD4),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ).animate().fadeIn(delay: 600.ms, duration: 350.ms),
      ],
    );
  }

  // ==========================================
  // Left Hero Showcase (Desktop & Mobile Intro)
  // ==========================================
  Widget _buildHeroShowcase({bool isCompactMobile = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Official Pindo Future Brand Logo with Hero Flight
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hero(
              tag: 'pindo_brand_logo_hero',
              child: Container(
                width: isCompactMobile ? 52 : 58,
                height: isCompactMobile ? 52 : 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0D9488), Color(0xFF4F46E5)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2DD4BF).withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(3),
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/pindo_logo_badge.png',
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return const Icon(Icons.school, color: Colors.white, size: 28);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: isCompactMobile ? 26 : 30,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                      fontFamily: 'Roboto',
                    ),
                    children: const [
                      TextSpan(text: 'Pindo ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                      TextSpan(text: 'Future', style: TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        )
            .animate()
            .fadeIn(duration: 420.ms)
            .slideX(begin: -0.06, end: 0, duration: 420.ms, curve: Curves.easeOutCubic),
        SizedBox(height: isCompactMobile ? 16 : 22),

        // Live Security & SFU Status Pill
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'منصة آمنة • حصص مباشرة لآلاف التلاميذ',
                    style: TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
            ],
          ),
        )
            .animate()
            .fadeIn(delay: 90.ms, duration: 400.ms)
            .slideY(begin: 0.15, end: 0, delay: 90.ms, duration: 400.ms, curve: Curves.easeOutCubic),
        SizedBox(height: isCompactMobile ? 16 : 20),

        // Brand Title
        RichText(
          text: TextSpan(
            style: TextStyle(
              fontSize: isCompactMobile ? 30 : 38,
              fontWeight: FontWeight.bold,
              height: 1.15,
              fontFamily: 'Roboto',
            ),
            children: const [
              TextSpan(text: 'تعلّم مباشر\n', style: TextStyle(color: Colors.white)),
              TextSpan(
                text: 'مع أفضل الأساتذة',
                style: TextStyle(
                  color: Color(0xFF2DD4BF),
                ),
              ),
            ],
          ),
        )
            .animate()
            .fadeIn(delay: 160.ms, duration: 450.ms)
            .slideY(begin: 0.12, end: 0, delay: 160.ms, duration: 450.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 14),

        Text(
          'حصص مباشرة تفاعلية، سبورة مشتركة، دعم مدرسي ولغات وأكاديميات، دفع بالدينار الجزائري، وحسابات محمية.',
          style: TextStyle(
            color: const Color(0xFF94A3B8),
            fontSize: isCompactMobile ? 13.5 : 14,
            height: 1.5,
          ),
        )
            .animate()
            .fadeIn(delay: 220.ms, duration: 450.ms),
        SizedBox(height: isCompactMobile ? 20 : 28),

        // 4 Modern Feature Cards (Staggered Entrance Animation)
        _buildFeatureItem(
          icon: Icons.security,
          iconColor: const Color(0xFF10B981),
          title: 'حسابات محمية',
          subtitle: 'تشفير الجلسات وحماية من محاولات التخمين المتكررة.',
        )
            .animate()
            .fadeIn(delay: 260.ms, duration: 380.ms)
            .slideX(begin: -0.06, end: 0, delay: 260.ms, duration: 380.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 14),
        _buildFeatureItem(
          icon: Icons.draw,
          iconColor: const Color(0xFF38BDF8),
          title: 'سبورة تفاعلية',
          subtitle: 'رسم متزامن فوري، أدوات هندسية، وحفظ لقطات السبورة.',
        )
            .animate()
            .fadeIn(delay: 340.ms, duration: 380.ms)
            .slideX(begin: -0.06, end: 0, delay: 340.ms, duration: 380.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 14),
        _buildFeatureItem(
          icon: Icons.payments,
          iconColor: const Color(0xFFF59E0B),
          title: 'الدفع بالدينار الجزائري',
          subtitle: 'يحتفظ الأستاذ بـ 85% من الحصص المباشرة و90% من المكتبة، والسحب عبر CCP.',
        )
            .animate()
            .fadeIn(delay: 420.ms, duration: 380.ms)
            .slideX(begin: -0.06, end: 0, delay: 420.ms, duration: 380.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 14),
        _buildFeatureItem(
          icon: Icons.family_restroom,
          iconColor: const Color(0xFFA855F7),
          title: 'متابعة الأولياء',
          subtitle: 'يتابع الولي الحضور والنتائج لحظة بلحظة.',
        )
            .animate()
            .fadeIn(delay: 500.ms, duration: 380.ms)
            .slideX(begin: -0.06, end: 0, delay: 500.ms, duration: 380.ms, curve: Curves.easeOutCubic),
      ],
    );
  }

  Widget _buildFeatureItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactMobileHeader() {
    return Column(
      children: [
        Hero(
          tag: 'pindo_brand_logo_hero',
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF0D9488), Color(0xFF4F46E5)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2DD4BF).withValues(alpha: 0.35),
                  blurRadius: 20,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: const EdgeInsets.all(4),
            child: ClipOval(
              child: Image.asset(
                'assets/images/pindo_logo_badge.png',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const Icon(Icons.school, color: Colors.white, size: 36),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        RichText(
          text: const TextSpan(
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: -0.5),
            children: [
              TextSpan(text: 'Pindo ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
              TextSpan(text: 'Future', style: TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'منصة تعليمية آمنة',
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
        ),
      ],
    );
  }

  // ==========================================
  // Right Auth Glassmorphic Card
  // ==========================================
  Widget _buildAuthGlassCard(AuthController authController) {
    return GlassmorphicContainer(
      borderRadius: BorderRadius.circular(24),
      blurSigma: 20.0,
      borderWidth: 1.2,
      borderColor: Colors.white.withValues(alpha: 0.18),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.12),
          const Color(0xFF1E1B4B).withValues(alpha: 0.65), // Cosmic Indigo
          const Color(0xFF0F172A).withValues(alpha: 0.85), // Deep Navy Slate
        ],
        stops: const [0.0, 0.45, 1.0],
      ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF6366F1).withValues(alpha: 0.20),
          blurRadius: 32,
          offset: const Offset(0, 8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.50),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 460 ? 20 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Animated Tab Switcher (Sign In vs Create Account)
          _buildAnimatedTabSwitcher(),
          const SizedBox(height: 22),

          // 2. Error Banner (If any)
          if (authController.errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: Color(0xFFF87171), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      authController.errorMessage!,
                      style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],

          // 3. Tab Form Content
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: _activeTabIndex == 0
                ? _buildSignInForm(authController)
                : _buildRegisterForm(authController),
          ),

          const SizedBox(height: 24),

          // Apple & Google Compliant Privacy Policy & Terms Link
          Center(
            child: InkWell(
              onTap: () => PrivacyPolicyModal.show(context),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_outlined, color: Color(0xFF2DD4BF), size: 14),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'سياسة الخصوصية وشروط الاستخدام',
                        style: TextStyle(
                          color: Color(0xFF2DD4BF),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFF2DD4BF),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // Animated Tab Switcher
  // ==========================================
  Widget _buildAnimatedTabSwitcher() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF030712).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _tabPill(
              title: 'تسجيل الدخول',
              icon: Icons.login,
              isSelected: _activeTabIndex == 0,
              onTap: () => setState(() => _activeTabIndex = 0),
            ),
          ),
          Expanded(
            child: _tabPill(
              title: 'إنشاء حساب',
              icon: Icons.person_add_alt_1,
              isSelected: _activeTabIndex == 1,
              onTap: () => setState(() => _activeTabIndex = 1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabPill({
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0D9488) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.45),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.white : const Color(0xFF94A3B8)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? Colors.white : const Color(0xFF94A3B8),
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // Sign In Form View
  // ==========================================
  Widget _buildSignInForm(AuthController authController) {
    return Form(
      key: _signInFormKey,
      // One autofill group = one browser "form": the password manager sees the email and the
      // password together and saves them as one credential for this account.
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildGlassField(
            controller: _loginEmailController,
            label: 'البريد الإلكتروني',
            hint: 'name@pindofuture.com',
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            textInputAction: TextInputAction.next,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'البريد الإلكتروني مطلوب';
              if (!v.contains('@') || !v.contains('.')) return 'أدخل بريداً إلكترونياً صحيحاً';
              return null;
            },
          ),
          const SizedBox(height: 16),

          _buildGlassField(
            controller: _loginPasswordController,
            label: 'كلمة السر',
            hint: '••••••••••••',
            icon: Icons.lock_outline,
            obscureText: _loginObscurePassword,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submitSignIn(),
            suffixIcon: IconButton(
              icon: Icon(
                _loginObscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                color: const Color(0xFF94A3B8),
                size: 18,
              ),
              onPressed: () => setState(() => _loginObscurePassword = !_loginObscurePassword),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'كلمة السر مطلوبة';
              return null;
            },
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('forgot_password_link'),
              onPressed: _forgotPassword,
              child: const Text('نسيت كلمة السر؟', style: TextStyle(color: Color(0xFF93C5FD), fontSize: 12.5)),
            ),
          ),
          const SizedBox(height: 4),

          // Security Protection Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: const Row(
              children: [
                Icon(Icons.shield, color: Color(0xFF10B981), size: 14),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'حسابك محمي بتشفير الجلسات وبحد لمحاولات الدخول الخاطئة.',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Dynamic Animated Submit Button
          _buildDynamicSubmitButton(
            label: 'دخول',
            icon: Icons.login,
            isLoading: authController.isAuthenticating,
            onPressed: _submitSignIn,
          ),
        ],
      ),
      ),
    );
  }

  // ==========================================
  // Register Form View with Live Security Meter
  // ==========================================
  Widget _buildRegisterForm(AuthController authController) {
    final passwordText = _registerPasswordController.text;
    final confirmPasswordText = _registerConfirmPasswordController.text;
    final strengthScore = _calculatePasswordStrength(passwordText);
    final strengthLabel = _getPasswordStrengthLabel(strengthScore);
    final strengthColor = _getPasswordStrengthColor(strengthScore);

    final bool hasLength = passwordText.length >= 8;
    final bool hasUpper = passwordText.contains(RegExp(r'[A-Z]'));
    final bool hasLower = passwordText.contains(RegExp(r'[a-z]'));
    final bool hasNumber = passwordText.contains(RegExp(r'[0-9]'));
    final bool hasSpecial = passwordText.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));
    final bool passwordsMatch = passwordText.isNotEmpty && passwordText == confirmPasswordText;

    return Form(
      key: _registerFormKey,
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Role Selection Cards
          const Text(
            'نوع الحساب',
            style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _rolePill(UserRole.student, 'تلميذ', Icons.school),
              const SizedBox(width: 6),
              _rolePill(UserRole.teacher, 'أستاذ', Icons.cast_for_education),
              const SizedBox(width: 6),
              _rolePill(UserRole.parent, 'ولي', Icons.family_restroom),
              const SizedBox(width: 6),
              _rolePill(UserRole.institution, 'مؤسسة', Icons.apartment_rounded, key: const Key('role_institution')),
            ],
          ),
          const SizedBox(height: 16),

          _buildGlassField(
            controller: _registerNameController,
            autofillHints: const [AutofillHints.name],
            label: _registerRole == UserRole.institution ? 'الاسم الكامل لمالك المؤسسة' : 'الاسم الكامل',
            hint: 'مثال: أمين بن علي',
            icon: Icons.person_outline,
            validator: (v) => (v == null || v.trim().length < 2) ? 'الاسم مطلوب (حرفان على الأقل)' : null,
          ),
          const SizedBox(height: 14),

          _buildGlassField(
            controller: _registerEmailController,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            label: 'البريد الإلكتروني',
            hint: 'name@domain.com',
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'البريد الإلكتروني مطلوب';
              if (!v.contains('@') || !v.contains('.')) return 'أدخل بريداً إلكترونياً صحيحاً';
              return null;
            },
          ),
          const SizedBox(height: 14),

          _buildGlassField(
            controller: _registerPhoneController,
            autofillHints: const [AutofillHints.telephoneNumber],
            label: 'رقم الهاتف (للتواصل معك)',
            hint: 'مثال: 0550 12 34 56',
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            validator: (v) {
              final cleaned = (v ?? '').trim();
              if (cleaned.isEmpty) {
                return 'رقم الهاتف مطلوب للتواصل معك';
              }
              if (!RegExp(r'^[0-9+\s()-]{8,25}$').hasMatch(cleaned)) {
                return 'أدخل رقم هاتف صحيحاً';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),

          if (_registerRole == UserRole.teacher) ...[
            _buildGlassField(
              controller: _registerTeacherIdController,
              label: 'رمز صفحة الأستاذ (اختياري)',
              hint: 'مثال: TCH_AMINE_2026',
              icon: Icons.badge_outlined,
            ),
            const SizedBox(height: 14),

            _buildTeacherClassificationSection(),
            const SizedBox(height: 14),
          ],

          if (_registerRole == UserRole.institution) ...[
            _buildInstitutionSection(),
            const SizedBox(height: 14),
          ],

          if (_registerRole == UserRole.parent) ...[
            _buildGlassField(
              controller: _registerStudentIdController,
              label: 'رمز ربط ولي الأمر (إجباري)',
              hint: 'PINDO-STU-XXXX-XXXX-XXXX',
              icon: Icons.family_restroom,
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'رمز التلميذ إجباري لإنشاء حساب ولي';
                }
                return null;
              },
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.verified_user_outlined, size: 14, color: Color(0xFF2DD4BF)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'اطلب من ابنك الرمز السري الظاهر في «حسابي» داخل تطبيقه. الرموز القديمة لم تعد تعمل.',
                      style: TextStyle(color: Color(0xFF99F6E4), fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          _buildGlassField(
            controller: _registerPasswordController,
            autofillHints: const [AutofillHints.newPassword],
            label: 'كلمة السر',
            hint: '8 أحرف على الأقل، حرف كبير، رقم ورمز',
            icon: Icons.lock_outline,
            obscureText: _registerObscurePassword,
            suffixIcon: IconButton(
              icon: Icon(
                _registerObscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                color: const Color(0xFF94A3B8),
                size: 18,
              ),
              onPressed: () => setState(() => _registerObscurePassword = !_registerObscurePassword),
            ),
            validator: (v) {
              if (v == null || v.length < 8) return 'كلمة السر 8 أحرف على الأقل';
              if (!v.contains(RegExp(r'[A-Z]'))) return 'أضف حرفاً لاتينياً كبيراً واحداً على الأقل';
              if (!v.contains(RegExp(r'[0-9]'))) return 'أضف رقماً واحداً على الأقل';
              return null;
            },
          ),
          const SizedBox(height: 8),

          // Live Password Strength Bar
          if (passwordText.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('قوة كلمة السر:', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                Text(
                  strengthLabel,
                  style: TextStyle(color: strengthColor, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (strengthScore / 5.0).clamp(0.0, 1.0),
                backgroundColor: Colors.white10,
                color: strengthColor,
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 10),

            // Security Rule Checklist
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF030712).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
              ),
              child: Column(
                children: [
                  _ruleCheck('8 أحرف على الأقل', hasLength),
                  const SizedBox(height: 4),
                  _ruleCheck('حرف لاتيني كبير (A-Z)', hasUpper),
                  const SizedBox(height: 4),
                  _ruleCheck('حرف لاتيني صغير (a-z)', hasLower),
                  const SizedBox(height: 4),
                  _ruleCheck('رقم (0-9)', hasNumber),
                  const SizedBox(height: 4),
                  _ruleCheck('رمز خاص (!@#\$%^&*)', hasSpecial),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          _buildGlassField(
            controller: _registerConfirmPasswordController,
            autofillHints: const [AutofillHints.newPassword],
            label: 'تأكيد كلمة السر',
            hint: 'أعد كتابة كلمة السر',
            icon: Icons.lock_reset,
            obscureText: _registerObscureConfirmPassword,
            suffixIcon: IconButton(
              icon: Icon(
                _registerObscureConfirmPassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                color: const Color(0xFF94A3B8),
                size: 18,
              ),
              onPressed: () => setState(() => _registerObscureConfirmPassword = !_registerObscureConfirmPassword),
            ),
            validator: (v) {
              if (v != _registerPasswordController.text) return 'كلمتا السر غير متطابقتين';
              return null;
            },
          ),
          if (confirmPasswordText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  passwordsMatch ? Icons.check_circle : Icons.cancel,
                  size: 14,
                  color: passwordsMatch ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                ),
                const SizedBox(width: 6),
                Text(
                  passwordsMatch ? 'كلمتا السر متطابقتان' : 'كلمتا السر غير متطابقتين بعد',
                  style: TextStyle(
                    fontSize: 11,
                    color: passwordsMatch ? const Color(0xFF34D399) : const Color(0xFFF87171),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),

          // Security Agreement Checkbox
          CheckboxListTile(
            value: _agreedToSecurityPolicy,
            onChanged: (v) => setState(() => _agreedToSecurityPolicy = v ?? false),
            contentPadding: EdgeInsets.zero,
            dense: true,
            activeColor: const Color(0xFF0D9488),
            title: const Text(
              'أوافق على سياسة الاستخدام والخصوصية والأمان.',
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          const SizedBox(height: 14),

          // Dynamic Animated Register Button
          _buildDynamicSubmitButton(
            label: _registerRole == UserRole.institution ? 'إنشاء حساب المؤسسة' : 'إنشاء الحساب',
            icon: Icons.person_add_alt_1,
            isLoading: authController.isAuthenticating,
            onPressed: _submitRegister,
          ),
        ],
      ),
      ),
    );
  }

  /// Language school / academy: type, name and wilaya. The owner's ID card is sent after
  /// registration from the institution dashboard.
  Widget _buildInstitutionSection() {
    Widget typeOption(String value, String title, String subtitle, IconData icon) {
      final selected = _institutionType == value;
      return Expanded(
        child: InkWell(
          key: Key('institution_type_$value'),
          onTap: () => setState(() => _institutionType = value),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFF0D9488).withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? const Color(0xFF2DD4BF) : Colors.white24, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: selected ? const Color(0xFF2DD4BF) : Colors.white60),
                const SizedBox(height: 6),
                Text(title, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2DD4BF).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'نوع المؤسسة',
            style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              typeOption('language_school', 'مدرسة لغات', 'لغات بمستويات A1 إلى C2', Icons.translate_rounded),
              const SizedBox(width: 8),
              typeOption('academy', 'أكاديمية', 'برمجة، تصميم، قرآن، موسيقى...', Icons.workspace_premium_outlined),
            ],
          ),
          const SizedBox(height: 14),
          _buildGlassField(
            controller: _registerInstitutionNameController,
            label: 'اسم المؤسسة',
            hint: _institutionType == 'academy' ? 'مثال: أكاديمية المبرمج الصغير' : 'مثال: مدرسة النجاح للغات',
            icon: Icons.apartment_rounded,
            validator: (v) => (_registerRole == UserRole.institution && (v == null || v.trim().length < 2))
                ? 'اكتب اسم المؤسسة'
                : null,
          ),
          const SizedBox(height: 14),
          const Text(
            'الولاية',
            style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            key: const Key('institution_wilaya'),
            initialValue: _institutionWilaya,
            isExpanded: true,
            dropdownColor: const Color(0xFF0F172A),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            hint: const Text('اختر الولاية', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
              ),
            ),
            items: AlgerianEducationConstants.wilayas.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.key} - ${e.value}', overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) => setState(() => _institutionWilaya = v),
          ),
          const SizedBox(height: 12),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.badge_outlined, size: 15, color: Color(0xFF5EEAD4)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'بعد إنشاء الحساب ترفع صورة بطاقة هوية المالك من لوحة المؤسسة. تراجعها الإدارة، وبعد القبول تدعو أساتذتك وتفتح أفواجك.',
                  style: TextStyle(color: Color(0xFF99F6E4), fontSize: 11, height: 1.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTeacherClassificationSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF311B92).withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.40)),
                ),
                child: const Icon(Icons.psychology_alt_rounded, color: Color(0xFF00E5FF), size: 18),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تخصص الأستاذ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.2,
                      ),
                    ),
                    Text(
                      'حدد الأطوار والسنوات والمواد ليجدك التلاميذ',
                      style: TextStyle(
                        color: Colors.white60,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. Levels Taught (Multi-select)
          const Text(
            '1. الأطوار التي تدرّسها:',
            style: TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _teacherAvailableLevels.map((lvl) {
              final isSelected = _teacherSelectedLevels.contains(lvl);
              return GlassmorphicScaleButton(
                onPressed: () {
                  setState(() {
                    if (isSelected) {
                      _teacherSelectedLevels.remove(lvl);
                    } else {
                      _teacherSelectedLevels.add(lvl);
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF00E5FF).withValues(alpha: 0.25)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? const Color(0xFF00E5FF) : Colors.white24,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isSelected ? Icons.check_circle : Icons.circle_outlined,
                        size: 13,
                        color: isSelected ? const Color(0xFF00E5FF) : Colors.white60,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _teacherLevelLabels[lvl] ?? lvl,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontSize: 11.5,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // 2. Years / Grades Taught (Multi-select)
          const Text(
            '2. السنوات الدراسية:',
            style: TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _teacherAvailableYears.map((yr) {
              final isSelected = _teacherSelectedYears.contains(yr);
              return GlassmorphicScaleButton(
                onPressed: () {
                  setState(() {
                    if (isSelected) {
                      _teacherSelectedYears.remove(yr);
                    } else {
                      _teacherSelectedYears.add(yr);
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF7C4DFF).withValues(alpha: 0.35)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? const Color(0xFF7C4DFF) : Colors.white24,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          yr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontSize: 11.5,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.check, size: 12, color: Colors.white),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // 3. Subjects Taught
          _buildGlassField(
            controller: _registerSubjectsController,
            label: '3. المواد التي تدرّسها (افصل بينها بفاصلة ,):',
            hint: 'مثال: الرياضيات, العلوم الفيزيائية',
            icon: Icons.menu_book_rounded,
          ),
          const SizedBox(height: 6),
          // Quick Tap Subject Pills
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              'الرياضيات',
              'العلوم الفيزيائية',
              'العلوم الطبيعية',
              'اللغة العربية وآدابها',
              'التاريخ والجغرافيا',
              'العلوم الإسلامية',
              'الإعلام الآلي',
              'الفلسفة',
              'اللغة الفرنسية',
              'اللغة الإنجليزية',
              'الاقتصاد والمحاسبة',
              'الهندسة',
            ].map((sub) {
              return GlassmorphicScaleButton(
                onPressed: () {
                  final current = _registerSubjectsController.text.trim();
                  if (current.isEmpty) {
                    _registerSubjectsController.text = sub;
                  } else if (!current.contains(sub)) {
                    _registerSubjectsController.text = '$current, $sub';
                  }
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.add, color: Color(0xFF00E5FF), size: 12),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          sub,
                          style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          if (_teacherSelectedLevels.contains('University & Higher Ed') ||
              _teacherSelectedYears.any((y) => AlgerianEducationConstants.isUniversityYearLabel(y))) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'التخصص الجامعي والمقاييس (التعليم العالي - MESRS):',
                    style: TextStyle(color: Color(0xFFFBBF24), fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRegisterUnivSpecialty,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: 0.35),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                      ),
                    ),
                    items: AlgerianEducationConstants.universitySpecialties
                        .map((sp) => DropdownMenuItem(value: sp, child: Text(sp, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedRegisterUnivSpecialty = val);
                    },
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: (AlgerianEducationConstants.universitySpecialtyModules[_selectedRegisterUnivSpecialty] ?? [])
                        .map((mod) {
                      return InkWell(
                        onTap: () {
                          final current = _registerSubjectsController.text.trim();
                          if (current.isEmpty) {
                            _registerSubjectsController.text = mod;
                          } else if (!current.contains(mod)) {
                            _registerSubjectsController.text = '$current, $mod';
                          }
                          setState(() {});
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.add, color: Color(0xFFFBBF24), size: 12),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  mod,
                                  style: const TextStyle(color: Colors.white, fontSize: 10.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ruleCheck(String label, bool isSatisfied) {
    return Row(
      children: [
        Icon(
          isSatisfied ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 13,
          color: isSatisfied ? const Color(0xFF10B981) : const Color(0xFF64748B),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isSatisfied ? Colors.white70 : const Color(0xFF64748B),
            fontWeight: isSatisfied ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  Widget _rolePill(UserRole role, String label, IconData icon, {Key? key}) {
    final isSelected = _registerRole == role;

    return Expanded(
      child: InkWell(
        key: key,
        onTap: () => setState(() => _registerRole = role),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF0D9488).withValues(alpha: 0.25) : const Color(0xFF030712).withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? const Color(0xFF0D9488) : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 16, color: isSelected ? const Color(0xFF2DD4BF) : const Color(0xFF94A3B8)),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? Colors.white : const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // True Glassmorphic Input Text Field
  // ==========================================
  Widget _buildGlassField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool obscureText = false,
    Widget? suffixIcon,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
    Iterable<String>? autofillHints,
    TextInputAction? textInputAction,
    ValueChanged<String>? onFieldSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFCBD5E1),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
              ),
              child: TextFormField(
                controller: controller,
                obscureText: obscureText,
                keyboardType: keyboardType,
                validator: validator,
                autofillHints: autofillHints,
                textInputAction: textInputAction,
                onFieldSubmitted: onFieldSubmitted,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: false,
                  hintText: hint,
                  hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  prefixIcon: Icon(icon, color: const Color(0xFF2DD4BF), size: 19),
                  suffixIcon: suffixIcon,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF2DD4BF), width: 1.5),
                  ),
                  errorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.2),
                  ),
                  focusedErrorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // Dynamic Animated Submit Button
  // ==========================================
  Widget _buildDynamicSubmitButton({
    required String label,
    required IconData icon,
    required bool isLoading,
    required VoidCallback onPressed,
  }) {
    return GlassmorphicScaleButton(
      pressedScale: 0.94,
      onPressed: isLoading ? null : onPressed,
      builder: (context, isPressed, isHovered) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 50,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                Color(0xFF0D9488), // Brand Teal
                Color(0xFF10B981), // Emerald
                Color(0xFF2563EB), // Royal Blue
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Colors.white.withValues(alpha: isHovered ? 0.40 : 0.25),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0D9488).withValues(alpha: isHovered ? 0.55 : 0.38),
                blurRadius: isHovered ? 20 : 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: isLoading
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        'لحظة من فضلك...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, color: Colors.white, size: 18),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

// ==========================================
// Ambient Background Glow Painter
// ==========================================
class _AmbientGlowPainter extends CustomPainter {
  final double animationValue;

  _AmbientGlowPainter({required this.animationValue});

  @override
  void paint(Canvas canvas, Size size) {
    // Top-left Teal Orb
    final tealPaint = Paint()
      ..color = const Color(0xFF0D9488).withValues(alpha: 0.18 + (animationValue * 0.06))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 120);

    canvas.drawCircle(
      Offset(size.width * 0.15, size.height * (0.2 + (animationValue * 0.05))),
      size.width * 0.35,
      tealPaint,
    );

    // Bottom-right Royal Blue Orb
    final bluePaint = Paint()
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.14 + ((1 - animationValue) * 0.05))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 140);

    canvas.drawCircle(
      Offset(size.width * 0.85, size.height * (0.75 - (animationValue * 0.05))),
      size.width * 0.4,
      bluePaint,
    );

    // Subtle Center Emerald Pulse
    final centerPaint = Paint()
      ..color = const Color(0xFF10B981).withValues(alpha: 0.06 + (math.sin(animationValue * math.pi) * 0.04))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 100);

    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.5),
      size.width * 0.25,
      centerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientGlowPainter oldDelegate) =>
      oldDelegate.animationValue != animationValue;
}
