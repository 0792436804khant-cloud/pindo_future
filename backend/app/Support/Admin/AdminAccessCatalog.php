<?php

namespace App\Support\Admin;

/**
 * Single source of truth for administrative permissions and the default staff roles.
 *
 * A permission is "section.action". Guards check the permission, never the role name, so a role
 * can be reshaped from the panel without touching code. Super-only permissions are never granted
 * to a staff role: only the super admin (users.role = admin) holds them.
 */
final class AdminAccessCatalog
{
    /** @var array<string, array{0: string, 1: string}> permission => [group, Arabic label] */
    public const PERMISSIONS = [
        'dashboard.view' => ['dashboard', 'عرض النظرة العامة'],

        'users.view' => ['users', 'عرض المستخدمين وملف 360°'],
        'users.suspend' => ['users', 'تجميد الحسابات وفكّ تجميدها'],
        'users.notes' => ['users', 'كتابة ملاحظات داخلية على المستخدمين'],
        'users.reset_password' => ['users', 'إعادة تعيين كلمة السر'],
        'users.impersonate' => ['users', 'الدخول بصفة مستخدم (مشاهدة فقط)'],
        'users.delete' => ['users', 'حذف الحسابات نهائياً'],

        'teachers.view' => ['teachers', 'عرض الأساتذة وبطاقات الأداء'],
        'teachers.approve' => ['teachers', 'قبول ورفض ملفات توثيق الأساتذة'],
        'teachers.suspend' => ['teachers', 'تعليق الأساتذة مؤقتاً'],
        'teachers.visits' => ['teachers', 'تسجيل الزيارات الميدانية للأساتذة'],

        'institutions.view' => ['institutions', 'عرض مدارس اللغات والأكاديميات'],
        'institutions.approve' => ['institutions', 'قبول ورفض المدارس والأكاديميات (بطاقة هوية المالك)'],
        'institutions.suspend' => ['institutions', 'تعليق مدرسة أو أكاديمية'],

        'students.view' => ['students', 'عرض التلاميذ والأولياء'],
        'students.manage' => ['students', 'تمديد الاشتراكات وربط الأولياء'],

        'cohorts.view' => ['cohorts', 'عرض الأفواج والدروس'],
        'cohorts.manage' => ['cohorts', 'إغلاق الأفواج ونقل التلاميذ والموافقة على الأفواج المجانية'],

        'live.view' => ['live', 'متابعة مركز البث المباشر'],
        'live.monitor' => ['live', 'الدخول الخفي لمراقبة حصة'],
        'live.kick' => ['live', 'طرد مشارك أو كتمه أو مراسلة الحصة'],
        'live.terminate' => ['live', 'إنهاء حصة مباشرة'],

        'library.view' => ['library', 'عرض المكتبة والتسجيلات'],
        'library.manage' => ['library', 'إخفاء وحذف محتوى المكتبة'],

        'exams.view' => ['exams', 'عرض بنك الامتحانات'],
        'exams.manage' => ['exams', 'إضافة وتعديل ونشر المواضيع'],

        'receipts.view' => ['finance', 'عرض وصولات الدفع'],
        'receipts.approve' => ['finance', 'قبول ورفض وصولات BaridiMob'],
        'payouts.view' => ['finance', 'عرض طلبات السحب وأرباح الأساتذة'],
        'payouts.approve' => ['finance', 'الموافقة على السحوبات ورفضها'],
        'finance.export' => ['finance', 'تصدير التقارير المالية'],

        'content.moderate' => ['moderation', 'معالجة البلاغات والإشراف'],
        'notifications.send' => ['notifications', 'إرسال رسائل وإشعارات للمستخدمين'],

        'map.view' => ['analytics', 'خريطة الأساتذة وإحصائيات الولايات'],
        'reports.view' => ['analytics', 'التحليلات والتقارير'],
        'reports.export' => ['analytics', 'تصدير التقارير'],

        'audit.view' => ['security', 'مراجعة سجل التدقيق'],
        'roles.manage' => ['security', 'إدارة الأدوار والموظفين'],
        'settings.manage' => ['security', 'الإعدادات والعمولات'],
    ];

    /** Never given to a staff role (plan: roles, deleting accounts and commissions stay with you). */
    public const SUPER_ONLY = ['roles.manage', 'settings.manage', 'users.delete'];

    /** Arabic names of the permission groups, in display order. */
    public const GROUPS = [
        'dashboard' => 'النظرة العامة',
        'users' => 'المستخدمون',
        'teachers' => 'الأساتذة',
        'institutions' => 'المدارس والأكاديميات',
        'students' => 'التلاميذ والأولياء',
        'cohorts' => 'الأفواج والدروس',
        'live' => 'البث المباشر',
        'library' => 'المكتبة',
        'exams' => 'بنك الامتحانات',
        'finance' => 'المالية',
        'moderation' => 'البلاغات والإشراف',
        'notifications' => 'الإشعارات',
        'analytics' => 'الخريطة والتحليلات',
        'security' => 'الأمان والإعدادات',
    ];

    /**
     * Default staff roles (the plan's matrix). Seeded once; afterwards the super admin edits them
     * from the panel and the seeder never overwrites those choices.
     *
     * @var array<string, array{label: string, description: string, requires_scope: bool, permissions: list<string>}>
     */
    public const ROLES = [
        'operations_manager' => [
            'label' => 'مدير العمليات',
            'description' => 'الإشراف اليومي على كل الأقسام عدا الأدوار والعمولات.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'users.view', 'users.suspend', 'users.notes', 'users.reset_password',
                'teachers.view', 'teachers.approve', 'teachers.suspend', 'teachers.visits',
                'institutions.view', 'institutions.approve', 'institutions.suspend',
                'students.view', 'students.manage', 'cohorts.view', 'cohorts.manage',
                'live.view', 'live.monitor', 'live.kick', 'live.terminate',
                'library.view', 'library.manage', 'exams.view', 'exams.manage',
                'receipts.view', 'receipts.approve', 'payouts.view',
                'content.moderate', 'notifications.send', 'map.view', 'reports.view', 'reports.export',
                'audit.view',
            ],
        ],
        'teacher_reviewer' => [
            'label' => 'مراجع الأساتذة',
            'description' => 'قبول ورفض ملفات الأساتذة (الهوية والشهادة). يمكن حصره في ولايات.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'teachers.view', 'teachers.approve', 'live.view',
                'institutions.view', 'institutions.approve',
            ],
        ],
        'finance' => [
            'label' => 'المالية',
            'description' => 'مراجعة وصولات BaridiMob والموافقة على السحوبات.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'receipts.view', 'receipts.approve', 'payouts.view', 'payouts.approve',
                'finance.export', 'students.view', 'map.view', 'reports.view', 'reports.export',
            ],
        ],
        'live_monitor' => [
            'label' => 'مراقب البث',
            'description' => 'متابعة الحصص المباشرة، طرد مشارك، إنهاء حصة. يمكن حصره في ولايات أو مستويات.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'teachers.view', 'live.view', 'live.monitor', 'live.kick', 'live.terminate',
            ],
        ],
        'content_moderator' => [
            'label' => 'مشرف المحتوى',
            'description' => 'البلاغات، المكتبة، بنك الامتحانات. يمكن حصره في مستويات.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'teachers.view', 'content.moderate', 'library.view', 'library.manage',
                'exams.view', 'exams.manage', 'cohorts.view',
            ],
        ],
        'support' => [
            'label' => 'الدعم الفني',
            'description' => 'البحث عن مستخدم، الدخول بصفته للمشاهدة فقط، الملاحظات الداخلية.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'users.view', 'users.notes', 'users.reset_password', 'users.impersonate',
                'teachers.view', 'students.view', 'cohorts.view', 'live.view', 'receipts.view',
            ],
        ],
        'regional_supervisor' => [
            'label' => 'مشرف جهوي',
            'description' => 'مراجعة الأساتذة ومتابعة البث والبلاغات داخل ولاياته فقط.',
            'requires_scope' => true,
            'permissions' => [
                'dashboard.view', 'users.view', 'teachers.view', 'teachers.approve', 'teachers.visits',
                'students.view', 'cohorts.view', 'live.view', 'live.monitor', 'live.kick', 'live.terminate',
                'content.moderate', 'map.view', 'reports.view', 'reports.export',
            ],
        ],
        'analyst' => [
            'label' => 'محلل (قراءة فقط)',
            'description' => 'الإحصائيات والخريطة والتقارير دون أي تعديل.',
            'requires_scope' => false,
            'permissions' => [
                'dashboard.view', 'teachers.view', 'students.view', 'cohorts.view', 'live.view',
                'map.view', 'reports.view', 'reports.export',
            ],
        ],
    ];

    public static function label(string $permission): string
    {
        return self::PERMISSIONS[$permission][1] ?? $permission;
    }

    public static function exists(string $permission): bool
    {
        return isset(self::PERMISSIONS[$permission]);
    }

    public static function isSuperOnly(string $permission): bool
    {
        return in_array($permission, self::SUPER_ONLY, true);
    }

    /** @return array<string, array<string, string>> group label => [permission => label] */
    public static function grouped(bool $includeSuperOnly = true): array
    {
        $out = [];
        foreach (self::GROUPS as $group => $groupLabel) {
            foreach (self::PERMISSIONS as $name => [$g, $label]) {
                if ($g === $group && ($includeSuperOnly || ! self::isSuperOnly($name))) {
                    $out[$groupLabel][$name] = $label;
                }
            }
        }

        return $out;
    }
}
