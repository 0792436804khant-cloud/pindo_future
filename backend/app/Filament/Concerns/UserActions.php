<?php

namespace App\Filament\Concerns;

use App\Models\User;
use App\Services\Admin\ImpersonationService;
use App\Services\Admin\UserAdminService;
use Filament\Actions\Action;
use Filament\Forms\Components\Textarea;
use Filament\Notifications\Notification;
use Filament\Support\Icons\Heroicon;

/** Account actions shared by the users, teachers and students sections. */
final class UserActions
{
    public static function reasonField(string $label = 'السبب (يُحفظ في سجل التدقيق)', int $min = 5): Textarea
    {
        return Textarea::make('reason')->label($label)->required()->minLength($min)->maxLength(500)->rows(3);
    }

    private static function service(): UserAdminService
    {
        return app(UserAdminService::class);
    }

    private static function me(): User
    {
        /** @var User $user */
        $user = auth()->user();

        return $user;
    }

    public static function suspend(string $permission = 'users.suspend'): Action
    {
        return Action::make('suspend')
            ->label('تجميد الحساب')
            ->icon(Heroicon::OutlinedLockClosed)
            ->color('danger')
            ->visible(fn (User $record) => ! $record->isSuspended() && self::me()->hasAdminPermission($permission) && ! $record->isSuperAdmin())
            ->modalDescription('سيتم إخراج الحساب من كل الأجهزة فوراً ولن يستطيع الدخول حتى إعادة التفعيل.')
            ->schema([self::reasonField()])
            ->action(fn (User $record, array $data) => RunsAdminActions::run(
                fn () => self::service()->suspend($record, $data['reason'], self::me(), $permission),
                'تم تجميد الحساب.'
            ));
    }

    public static function reactivate(string $permission = 'users.suspend'): Action
    {
        return Action::make('reactivate')
            ->label('إعادة التفعيل')
            ->icon(Heroicon::OutlinedLockOpen)
            ->color('success')
            ->visible(fn (User $record) => $record->isSuspended() && self::me()->hasAdminPermission($permission))
            ->schema([self::reasonField()])
            ->action(fn (User $record, array $data) => RunsAdminActions::run(
                fn () => self::service()->reactivate($record, $data['reason'], self::me(), $permission),
                'تمت إعادة تفعيل الحساب.'
            ));
    }

    public static function addNote(): Action
    {
        return Action::make('addNote')
            ->label('ملاحظة داخلية')
            ->icon(Heroicon::OutlinedPencilSquare)
            ->color('gray')
            ->visible(fn () => self::me()->hasAdminPermission('users.notes'))
            ->schema([Textarea::make('body')->label('الملاحظة (لا يراها المستخدم)')->required()->maxLength(2000)->rows(4)])
            ->action(fn (User $record, array $data) => RunsAdminActions::run(
                fn () => self::service()->addNote($record, $data['body'], self::me()),
                'تم حفظ الملاحظة.'
            ));
    }

    public static function resetPassword(): Action
    {
        return Action::make('resetPassword')
            ->label('كلمة سر مؤقتة')
            ->icon(Heroicon::OutlinedKey)
            ->color('warning')
            ->visible(fn (User $record) => self::me()->hasAdminPermission('users.reset_password') && ! $record->isSuperAdmin())
            ->modalDescription('ستُنشأ كلمة سر مؤقتة تظهر لك مرة واحدة، ويُخرج الحساب من كل الأجهزة. أبلغها للمستخدم بطريقة آمنة.')
            ->schema([self::reasonField()])
            ->action(function (User $record, array $data) {
                try {
                    $password = self::service()->resetPassword($record, $data['reason'], self::me());
                } catch (\App\Services\Admin\AdminActionException $e) {
                    Notification::make()->title($e->getMessage())->danger()->send();

                    return;
                }
                Notification::make()
                    ->title('كلمة السر المؤقتة')
                    ->body("كلمة السر الجديدة: {$password}\nتظهر مرة واحدة فقط.")
                    ->success()
                    ->persistent()
                    ->send();
            });
    }

    public static function impersonate(): Action
    {
        return Action::make('impersonate')
            ->label('الدخول بصفته (مشاهدة فقط)')
            ->icon(Heroicon::OutlinedEye)
            ->color('info')
            ->visible(fn (User $record) => self::me()->hasAdminPermission('users.impersonate')
                && in_array($record->role, ['student', 'teacher', 'parent'], true)
                && ! $record->isSuspended())
            ->modalDescription('ستفتح التطبيق بحساب هذا المستخدم لمدة 15 دقيقة للمشاهدة فقط، مع شريط تنبيه. يُسجَّل ذلك في سجل التدقيق.')
            ->schema([self::reasonField('سبب الدخول (مثال: تذكرة دعم رقم ...)', 10)])
            ->action(function (User $record, array $data) {
                try {
                    $result = app(ImpersonationService::class)->start($record, $data['reason'], self::me());
                } catch (\App\Services\Admin\AdminActionException $e) {
                    Notification::make()->title($e->getMessage())->danger()->send();

                    return;
                }
                Notification::make()
                    ->title('رابط الدخول جاهز (صالح مرة واحدة لمدة 15 دقيقة)')
                    ->success()
                    ->persistent()
                    ->actions([
                        Action::make('open')->label('فتح التطبيق بصفته')->button()->url($result['url'], shouldOpenInNewTab: true),
                    ])
                    ->send();
            });
    }

    public static function delete(): Action
    {
        return Action::make('deleteAccount')
            ->label('حذف نهائي')
            ->icon(Heroicon::OutlinedTrash)
            ->color('danger')
            ->visible(fn (User $record) => self::me()->isSuperAdmin() && ! $record->isSuperAdmin())
            ->requiresConfirmation()
            ->modalHeading('حذف الحساب نهائياً')
            ->modalDescription('لا يمكن التراجع عن الحذف. الحسابات المرتبطة بسجلات مالية لا تُحذف (جمّدها بدلاً من ذلك).')
            ->schema([self::reasonField()])
            ->action(function (User $record, array $data, Action $action) {
                $ok = RunsAdminActions::run(fn () => self::service()->delete($record, $data['reason'], self::me()), 'تم حذف الحساب.');
                if ($ok) {
                    $action->redirect(\App\Filament\Resources\Users\UserResource::getUrl());
                }
            });
    }

    /** @return list<Action> */
    public static function all(string $suspendPermission = 'users.suspend'): array
    {
        return [
            self::suspend($suspendPermission),
            self::reactivate($suspendPermission),
            self::addNote(),
            self::resetPassword(),
            self::impersonate(),
            self::delete(),
        ];
    }
}
