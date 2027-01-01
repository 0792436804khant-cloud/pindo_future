import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:pindo_future_mobile/core/notifications/notification_center.dart';
import 'package:pindo_future_mobile/core/errors/exceptions.dart';
import 'package:pindo_future_mobile/core/constants/api_constants.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/core/widgets/bento_card.dart';
import 'package:pindo_future_mobile/core/widgets/glassmorphism.dart';
import 'package:pindo_future_mobile/core/widgets/pindo_brand_logo.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:pindo_future_mobile/features/auth/data/models/admin_dashboard_model.dart';
import 'package:pindo_future_mobile/features/auth/domain/entities/user.dart';
import 'package:pindo_future_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:pindo_future_mobile/features/auth/presentation/widgets/user_account_settings_modal.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/admin_institutions_panel.dart';

class AdminDashboardScreen extends StatefulWidget {
  final User user;
  final AuthController authController;

  const AdminDashboardScreen({
    super.key,
    required this.user,
    required this.authController,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late AdminDashboardModel _dashboard;
  bool _isLoading = false;
  int _selectedTab = 0; // 0: نظرة عامة, 1: التوثيق, 2: السحب المالي, 3: البث المباشر

  static const Color _bgDark = Color(0xFF070B14);
  static const Color _deepIndigo = Color(0xFF311B92);
  static const Color _electricPurple = Color(0xFF7C4DFF);
  static const Color _brightCyan = Color(0xFF00E5FF);
  static const Color _neonGreen = Color(0xFF10B981);

  /// What a tapped notification can open here.
  late final DashboardActions _actions = DashboardActions(openTab: (index) {
    if (!mounted) return;
    setState(() => _selectedTab = index);
    _fetchDashboardData();
  });

  @override
  void dispose() {
    final center = NotificationCenter.instance;
    if (center != null && identical(center.dashboard, _actions)) center.dashboard = null;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    NotificationCenter.instance?.dashboard = _actions;
    _dashboard = AdminDashboardModel.empty();
    _fetchDashboardData();
  }

  Future<void> _fetchDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final apiClient = ApiClient();
      final authLocal = AuthLocalDataSourceImpl();
      final token = await authLocal.getToken();

      final response = await apiClient.get('/admin/dashboard', token: token);
      if (response is Map<String, dynamic> && response['data'] != null) {
        if (mounted) {
          setState(() {
            _dashboard = AdminDashboardModel.fromJson(response);
            _isLoading = false;
          });
        }
        return;
      }
    } catch (_) {
      // Fall through: never replace real queues with invented ones.
    }
    if (mounted) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تحميل لوحة الإدارة من الخادم. الأرقام المعروضة ليست محدثة، أعد المحاولة.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _approveTeacher(int teacherId, String teacherName) async {
    try {
      final apiClient = ApiClient();
      final authLocal = AuthLocalDataSourceImpl();
      final token = await authLocal.getToken();
      await apiClient.post('/admin/teachers/$teacherId/verify', body: {}, token: token);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر اعتماد الأستاذ «$teacherName»: $e'), backgroundColor: Colors.redAccent),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _dashboard = AdminDashboardModel(
          kpis: AdminKpis(
            totalStudentsCount: _dashboard.kpis.totalStudentsCount,
            totalTeachersCount: _dashboard.kpis.totalTeachersCount,
            verifiedTeachersCount: _dashboard.kpis.verifiedTeachersCount + 1,
            pendingVerificationsCount: _dashboard.kpis.pendingVerificationsCount > 0
                ? _dashboard.kpis.pendingVerificationsCount - 1
                : 0,
            totalCohortsCount: _dashboard.kpis.totalCohortsCount,
            activeLiveSessionsCount: _dashboard.kpis.activeLiveSessionsCount,
            grossRevenue: _dashboard.kpis.grossRevenue,
            platformCommission: _dashboard.kpis.platformCommission,
            teacherNetEarnings: _dashboard.kpis.teacherNetEarnings,
            pendingPayoutsCount: _dashboard.kpis.pendingPayoutsCount,
            pendingPayoutsAmount: _dashboard.kpis.pendingPayoutsAmount,
            sfuClusterCapacity: _dashboard.kpis.sfuClusterCapacity,
            sfuClusterStatus: _dashboard.kpis.sfuClusterStatus,
          ),
          pendingVerifications: _dashboard.pendingVerifications.where((t) => t.id != teacherId).toList(),
          pendingPayouts: _dashboard.pendingPayouts,
          pendingReceipts: _dashboard.pendingReceipts,
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم اعتماد الأستاذ «$teacherName» ومنحه الشارة الموثقة بنجاح.'),
          backgroundColor: _neonGreen,
        ),
      );
    }
  }

  Future<void> _approvePayout(int payoutId, String teacherName, double amount) async {
    try {
      final apiClient = ApiClient();
      final authLocal = AuthLocalDataSourceImpl();
      final token = await authLocal.getToken();
      await apiClient.post('/admin/payouts/$payoutId/approve', body: {}, token: token);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('لم يُسجَّل تأكيد التسوية للأستاذ «$teacherName»: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _dashboard = AdminDashboardModel(
          kpis: AdminKpis(
            totalStudentsCount: _dashboard.kpis.totalStudentsCount,
            totalTeachersCount: _dashboard.kpis.totalTeachersCount,
            verifiedTeachersCount: _dashboard.kpis.verifiedTeachersCount,
            pendingVerificationsCount: _dashboard.kpis.pendingVerificationsCount,
            totalCohortsCount: _dashboard.kpis.totalCohortsCount,
            activeLiveSessionsCount: _dashboard.kpis.activeLiveSessionsCount,
            grossRevenue: _dashboard.kpis.grossRevenue,
            platformCommission: _dashboard.kpis.platformCommission,
            teacherNetEarnings: _dashboard.kpis.teacherNetEarnings,
            pendingPayoutsCount: _dashboard.kpis.pendingPayoutsCount > 0
                ? _dashboard.kpis.pendingPayoutsCount - 1
                : 0,
            pendingPayoutsAmount: _dashboard.kpis.pendingPayoutsAmount >= amount
                ? _dashboard.kpis.pendingPayoutsAmount - amount
                : 0.0,
            sfuClusterCapacity: _dashboard.kpis.sfuClusterCapacity,
            sfuClusterStatus: _dashboard.kpis.sfuClusterStatus,
          ),
          pendingVerifications: _dashboard.pendingVerifications,
          pendingPayouts: _dashboard.pendingPayouts.where((p) => p.id != payoutId).toList(),
          pendingReceipts: _dashboard.pendingReceipts,
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تأكيد تسوية مستحقات الأستاذ «$teacherName» بمبلغ ${amount.toStringAsFixed(0)} دج بنجاح.'),
          backgroundColor: _neonGreen,
        ),
      );
    }
  }

  Future<void> _rejectPayout(AdminPendingPayout p, String reason) async {
    try {
      final apiClient = ApiClient();
      final token = widget.user.token ?? await AuthLocalDataSourceImpl().getToken();
      await apiClient.post(
        '/admin/payouts/${p.id}/reject',
        body: {'reason': reason.isEmpty ? 'تم رفض طلب السحب من طرف الإدارة المالية.' : reason},
        token: token,
      );
      if (!mounted) return;
      setState(() {
        _dashboard = AdminDashboardModel(
          kpis: AdminKpis(
            totalStudentsCount: _dashboard.kpis.totalStudentsCount,
            totalTeachersCount: _dashboard.kpis.totalTeachersCount,
            verifiedTeachersCount: _dashboard.kpis.verifiedTeachersCount,
            pendingVerificationsCount: _dashboard.kpis.pendingVerificationsCount,
            totalCohortsCount: _dashboard.kpis.totalCohortsCount,
            activeLiveSessionsCount: _dashboard.kpis.activeLiveSessionsCount,
            grossRevenue: _dashboard.kpis.grossRevenue,
            platformCommission: _dashboard.kpis.platformCommission,
            teacherNetEarnings: _dashboard.kpis.teacherNetEarnings,
            pendingPayoutsCount: _dashboard.kpis.pendingPayoutsCount > 0
                ? _dashboard.kpis.pendingPayoutsCount - 1
                : 0,
            pendingPayoutsAmount: _dashboard.kpis.pendingPayoutsAmount >= p.amount
                ? _dashboard.kpis.pendingPayoutsAmount - p.amount
                : 0.0,
            sfuClusterCapacity: _dashboard.kpis.sfuClusterCapacity,
            sfuClusterStatus: _dashboard.kpis.sfuClusterStatus,
          ),
          pendingVerifications: _dashboard.pendingVerifications,
          pendingPayouts: _dashboard.pendingPayouts.where((item) => item.id != p.id).toList(),
          pendingReceipts: _dashboard.pendingReceipts,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم رفض طلب السحب للأستاذ «${p.teacherName}» وإعادة المبلغ إلى رصيده المتاح.'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر رفض طلب السحب: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showRejectPayoutDialog(AdminPendingPayout p) {
    final ctrl = TextEditingController(text: 'معلومات الحساب البنكي أو CCP غير مطابقة، يرجى التحديث وإعادة الإرسال.');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('رفض طلب سحب الأرباح', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'سبب الرفض (يصل كإشعار للأستاذ مع إرجاع الرصيد)',
            labelStyle: TextStyle(color: Colors.white60),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء', style: TextStyle(color: Colors.white54))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              final reason = ctrl.text.trim();
              Navigator.of(ctx).pop();
              _rejectPayout(p, reason);
            },
            child: const Text('تأكيد الرفض وإرجاع الرصيد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  /// The reviewer writes the amount seen in the picture; the server refuses less than the price.
  Future<double?> _askReceivedAmount(AdminPendingReceipt r) {
    final amount = TextEditingController();
    return showDialog<double>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          title: const Text('كم المبلغ في صورة الوصل؟', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${r.studentName}\n${r.teacherName} • ${r.cohortName}\n${r.packageName}: ${r.priceDzd.toStringAsFixed(0)} دج',
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.6),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('received_amount'),
              controller: amount,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white, fontSize: 18),
              decoration: const InputDecoration(
                labelText: 'المبلغ المكتوب في الوصل (دج)',
                labelStyle: TextStyle(color: Colors.white60),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            TextButton(
              key: const Key('received_confirm'),
              onPressed: () {
                final value = double.tryParse(amount.text.trim().replaceAll(' ', '').replaceAll(',', '.'));
                if (value != null) Navigator.pop(ctx, value);
              },
              child: const Text('قبول الوصل'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _approveReceipt(AdminPendingReceipt r) async {
    final received = await _askReceivedAmount(r);
    if (received == null || !mounted) return;
    try {
      final apiClient = ApiClient();
      final token = widget.user.token ?? await AuthLocalDataSourceImpl().getToken();
      await apiClient.post('/admin/receipts/${r.id}/approve', body: {'received_amount': received}, token: token);
      if (!mounted) return;
      setState(() {
        _dashboard = AdminDashboardModel(
          kpis: _dashboard.kpis,
          pendingVerifications: _dashboard.pendingVerifications,
          pendingPayouts: _dashboard.pendingPayouts,
          pendingReceipts: _dashboard.pendingReceipts.where((item) => item.id != r.id).toList(),
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تأكيد الوصل وتفعيل اشتراك «${r.studentName}» واحتساب مستحقات الأستاذ.'),
          backgroundColor: _neonGreen,
        ),
      );
      await _fetchDashboardData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ServerException ? e.message : 'تعذر تأكيد الوصل. أعد المحاولة.'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _rejectReceipt(AdminPendingReceipt r, String reason) async {
    try {
      final apiClient = ApiClient();
      final token = widget.user.token ?? await AuthLocalDataSourceImpl().getToken();
      await apiClient.post('/admin/receipts/${r.id}/reject', body: {'reason': reason}, token: token);
      if (!mounted) return;
      setState(() {
        _dashboard = AdminDashboardModel(
          kpis: _dashboard.kpis,
          pendingVerifications: _dashboard.pendingVerifications,
          pendingPayouts: _dashboard.pendingPayouts,
          pendingReceipts: _dashboard.pendingReceipts.where((item) => item.id != r.id).toList(),
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم رفض وصل «${r.studentName}» وإشعاره بالسبب.'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر رفض الوصل: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showRejectReceiptDialog(AdminPendingReceipt r) {
    final ctrl = TextEditingController(text: 'صورة الوصل غير واضحة أو المبلغ لا يطابق قيمة الباقة.');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('رفض وصل الدفع', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'سبب الرفض (يصل كإشعار للتلميذ)',
            labelStyle: TextStyle(color: Colors.white60),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء', style: TextStyle(color: Colors.white54))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              final reason = ctrl.text.trim();
              Navigator.of(ctx).pop();
              _rejectReceipt(r, reason);
            },
            child: const Text('تأكيد الرفض', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              color: _bgDark.withValues(alpha: 0.70),
            ),
          ),
        ),
        title: const Row(
          children: [
            PindoBrandLogo(size: 26, showText: false, withGlow: true),
            SizedBox(width: 10),
            Text(
              'Admin Command Center — لوحة الإدارة',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: Colors.white,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
        actions: [
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.only(right: 8.0),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: _brightCyan),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined, color: Colors.white70),
            tooltip: 'Settings & Security',
            onPressed: () => UserAccountSettingsModal.show(
              context,
              user: widget.user,
              authController: widget.authController,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white70),
            tooltip: 'Sign Out',
            onPressed: () => widget.authController.logout(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Executive Admin Profile Banner
                  _buildAdminProfileBanner(),

                  const SizedBox(height: 20),

                  // 2. Navigation Segments (Tabs)
                  _buildSegmentTabs(),

                  const SizedBox(height: 20),

                  // 3. Tab Body
                  if (_selectedTab == 0) _buildOverviewTab(),
                  if (_selectedTab == 1) _buildVerificationsTab(),
                  if (_selectedTab == 2) _buildReceiptsTab(),
                  if (_selectedTab == 3) _buildPayoutsTab(),
                  if (_selectedTab == 4) _buildClusterMonitoringTab(),
                  if (_selectedTab == 5)
                    AdminInstitutionsPanel(
                      api: InstitutionRemoteDataSource(
                        apiClient: ApiClient(),
                        tokenProvider: () => AuthLocalDataSourceImpl().getToken(),
                      ),
                    ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdminProfileBanner() {
    final kpis = _dashboard.kpis;

    return GlassmorphicContainer(
      borderRadius: BorderRadius.circular(24),
      borderColor: _brightCyan.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(20),
      gradient: LinearGradient(
        colors: [
          _deepIndigo.withValues(alpha: 0.70),
          _electricPurple.withValues(alpha: 0.35),
          const Color(0xFF0F172A).withValues(alpha: 0.85),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Column(
        children: [
          Row(
            children: [
              const BentoIconAura(
                icon: Icons.admin_panel_settings_rounded,
                color: _brightCyan,
                size: 28,
                padding: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          widget.user.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const FuturisticGlowBadge(
                          label: 'ROOT ADMIN',
                          color: Color(0xFFF59E0B),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'إشراف العمليات المركزية • خوادم البث المباشر SFU (${kpis.sfuClusterCapacity} مقعد)',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Financial highlight row
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildHeaderMetric('إجمالي المعاملات', '${kpis.grossRevenue.toStringAsFixed(0)} دج', Colors.white),
                _buildHeaderMetric('عمولة المنصة (15% + 10%)', '${kpis.platformCommission.toStringAsFixed(0)} دج', _neonGreen),
                _buildHeaderMetric('مستحقات الأساتذة الصافية', '${kpis.teacherNetEarnings.toStringAsFixed(0)} دج', _brightCyan),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderMetric(String label, String value, Color color) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
      ],
    );
  }

  Widget _buildSegmentTabs() {
    final tabs = [
      {'title': 'نظرة عامة', 'icon': Icons.dashboard_rounded},
      {'title': 'توثيق الأساتذة (${_dashboard.pendingVerifications.length})', 'icon': Icons.verified_user_rounded},
      {'title': 'إيصالات الدفع (${_dashboard.pendingReceipts.length})', 'icon': Icons.receipt_long_rounded},
      {'title': 'طلبات السحب (${_dashboard.pendingPayouts.length})', 'icon': Icons.payments_rounded},
      {'title': 'مراقبة البث SFU', 'icon': Icons.speed_rounded},
      {'title': 'المدارس والأكاديميات', 'icon': Icons.apartment_rounded},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(tabs.length, (idx) {
          final isSelected = _selectedTab == idx;
          final item = tabs[idx];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => setState(() => _selectedTab = idx),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? _electricPurple : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isSelected ? _brightCyan : Colors.white12),
                ),
                child: Row(
                  children: [
                    Icon(item['icon'] as IconData, size: 16, color: isSelected ? _brightCyan : Colors.white70),
                    const SizedBox(width: 6),
                    Text(
                      item['title'] as String,
                      style: TextStyle(
                        color: isSelected ? Colors.white : Colors.white70,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildOverviewTab() {
    final kpis = _dashboard.kpis;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '📊 مؤشرات أداء المنظومة الحية',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.6,
          children: [
            _buildKpiCard('إجمالي التلاميذ', '${kpis.totalStudentsCount}', Icons.school_rounded, _neonGreen),
            _buildKpiCard('الأساتذة المعتمدين', '${kpis.verifiedTeachersCount}/${kpis.totalTeachersCount}', Icons.verified_rounded, _brightCyan),
            _buildKpiCard('الأفواج الدراسية', '${kpis.totalCohortsCount}', Icons.groups_rounded, _electricPurple),
            _buildKpiCard('قاعات البث المباشر الآن', '${kpis.activeLiveSessionsCount}', Icons.sensors_rounded, Colors.redAccent),
            _buildKpiCard('طلبات توثيق قيد المراجعة', '${kpis.pendingVerificationsCount}', Icons.pending_actions_rounded, Colors.orangeAccent),
            _buildKpiCard('سحوبات تنتظر الموافقة', '${kpis.pendingPayoutsCount} (${kpis.pendingPayoutsAmount.toStringAsFixed(0)} دج)', Icons.account_balance_wallet_rounded, Colors.amber),
          ],
        ),
        const SizedBox(height: 24),
        BentoCard(
          isHero: true,
          title: 'خوادم WebRTC SFU Clusters (سعة 30,000 طالب)',
          subtitle: 'حالة الخوادم: ${kpis.sfuClusterStatus} • دعم البث فائق السرعة وجودة الصوت التكيفية لشبكات الجزائر.',
          icon: Icons.cloud_done_rounded,
          accentColor: _brightCyan,
          secondaryAccent: _neonGreen,
          badgeText: 'ONLINE',
          badgeColor: _neonGreen,
          onTap: () {},
        ),
      ],
    );
  }

  Widget _buildVerificationsTab() {
    final list = _dashboard.pendingVerifications;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '🛡️ طلبات توثيق واعتماد الأساتذة الجدد',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 4),
        const Text(
          'مراجعة هويات الأساتذة ومؤهلاتهم ومنح الشارة الرسمية (Verification Badge)',
          style: TextStyle(fontSize: 12, color: Colors.white60),
        ),
        const SizedBox(height: 16),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(
              child: Text('لا توجد طلبات توثيق جديدة حالياً.', style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, idx) {
              final t = list[idx];
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _electricPurple.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(t.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(t.submittedAt, style: const TextStyle(color: Colors.amber, fontSize: 11)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${t.email} • ${t.wilaya}', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: t.subjects.map((s) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _brightCyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(s, style: const TextStyle(color: _brightCyan, fontSize: 11)),
                      )).toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _approveTeacher(t.id, t.name),
                            icon: const Icon(Icons.verified_rounded, size: 16),
                            label: const Text('قبول واعتماد الشارة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _neonGreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: () {
                            setState(() {
                              _dashboard = AdminDashboardModel(
                                kpis: _dashboard.kpis,
                                pendingVerifications: _dashboard.pendingVerifications.where((item) => item.id != t.id).toList(),
                                pendingPayouts: _dashboard.pendingPayouts,
                              );
                            });
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                          ),
                          child: const Text('رفض', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildReceiptsTab() {
    final list = _dashboard.pendingReceipts;
    final origin = ApiConstants.defaultBaseUrl.replaceFirst(RegExp(r'/api/v\d+$'), '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '🧾 مراجعة وتفعيل وصولات دفع الطلاب (حصري للإدارة)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 4),
        const Text(
          'فحص وصولات BaridiMob / CCP وتفعيل اشتراكات الطلبة واحتساب مستحقات الأساتذة تلقائياً',
          style: TextStyle(fontSize: 12, color: Colors.white60),
        ),
        const SizedBox(height: 16),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(
              child: Text('لا توجد وصولات دفع قيد المراجعة حالياً.', style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, idx) {
              final r = list[idx];
              final fullImageUrl = (r.receiptUrl != null && r.receiptUrl!.startsWith('/'))
                  ? '$origin${r.receiptUrl}'
                  : r.receiptUrl;

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _brightCyan.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${r.studentName} • ${r.cohortName}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        Text(
                          '${r.priceDzd.toStringAsFixed(0)} دج',
                          style: const TextStyle(color: _brightCyan, fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'الأستاذ: ${r.teacherName} • ${r.packageName} • ${r.paymentMethod}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'المرجع: ${r.referenceNumber} • حصة الأستاذ: ${r.teacherPayoutDzd.toStringAsFixed(0)} دج • عمولة المنصة: ${r.platformCommissionDzd.toStringAsFixed(0)} دج',
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                    if (fullImageUrl != null && fullImageUrl.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          fullImageUrl,
                          height: 140,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            padding: const EdgeInsets.all(10),
                            color: Colors.black26,
                            child: Text('ملف الوصل: ${r.receiptName ?? r.orderNumber}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _approveReceipt(r),
                            icon: const Icon(Icons.check_circle_rounded, size: 16),
                            label: const Text('تأكيد الدفع وتفعيل الاشتراك', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _neonGreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: () => _showRejectReceiptDialog(r),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                          ),
                          child: const Text('رفض الوصل', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildPayoutsTab() {
    final list = _dashboard.pendingPayouts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '💳 طلبات السحب المالي لمستحقات الأساتذة',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 4),
        const Text(
          'مراجعة عمليات السحب والتحويل عبر بريدي موب (BaridiMob) والحساب البريدي الجاري (CCP)',
          style: TextStyle(fontSize: 12, color: Colors.white60),
        ),
        const SizedBox(height: 16),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(
              child: Text('لا توجد طلبات سحب معلقة حالياً.', style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, idx) {
              final p = list[idx];
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            p.teacherName,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        Text(
                          '${p.amount.toStringAsFixed(0)} ${p.currency}',
                          style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'طريقة التحويل: ${p.payoutMethodLabel} • المستفيد: ${(p.accountHolderName != null && p.accountHolderName!.isNotEmpty) ? p.accountHolderName : p.teacherName}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    if (p.ccpAccount != null && p.ccpAccount!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '📮 حساب CCP / بريدي موب: ${p.ccpAccount}',
                        style: const TextStyle(color: _brightCyan, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (p.bankName != null && p.bankName!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '🏦 البنك: ${p.bankName} • RIB: ${p.bankAccountRib ?? "-"}',
                        style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ] else ...[
                      const SizedBox(height: 4),
                      Text(
                        'الحساب المطلوب: ${p.destinationAccount}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                    if (p.teacherPhone != null && p.teacherPhone!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        '📱 هاتف الأستاذ: ${p.teacherPhone}',
                        style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text('المرجع: ${p.reference} • ${p.requestedAt}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _approvePayout(p.id, p.teacherName, p.amount),
                            icon: const Icon(Icons.check_circle_rounded, size: 16),
                            label: const Text('تأكيد التحويل وإتمام الدفع', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.amber.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: () => _showRejectPayoutDialog(p),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                          ),
                          child: const Text('رفض الطلب', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildClusterMonitoringTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '🌐 مراقبة شبكة البث المباشر (WebRTC SFU Telemetry)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _brightCyan.withValues(alpha: 0.3)),
          ),
          child: Column(
            children: [
              _buildClusterRow('سعة القنوات المباشرة', '30,000 قناة متزامنة', _neonGreen),
              const Divider(color: Colors.white12, height: 20),
              _buildClusterRow('عقد التوزيع التلقائي (Autoscaling)', '8 Nodes Ready', _brightCyan),
              const Divider(color: Colors.white12, height: 20),
              _buildClusterRow('متوسط استجابة البث (Latency)', '45 ms (Adaptive Bitrate)', Colors.white),
              const Divider(color: Colors.white12, height: 20),
              _buildClusterRow('حماية التسجيلات والـ DRM', 'Floating Watermark Active', _electricPurple),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClusterRow(String label, String value, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
      ],
    );
  }

  Widget _buildKpiCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
              Icon(icon, color: color, size: 18),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
