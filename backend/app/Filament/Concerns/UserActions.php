<?php

namespace App\Filament\Concerns;

use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\ImpersonationService;
use App\Services\Admin\StaffScopeService;
use App\Services\Admin\UserAdminService;
use App\Services\Support\SupportCaseService;
use Filament\Actions\Action;
use Filament\Forms\Components\FileUpload;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Notifications\Notification;
use Filament\Support\Icons\Heroicon;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;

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

    /**
     * Writes to one person. They get it in the app, with a notification, and can answer.
     *
     * @param  \Closure(Model): ?User|null  $to  whom the message goes to, when the row is not a user
     */
    public static function sendMessage(?\Closure $to = null): Action
    {
        $to ??= fn (Model $record) => $record;

        return Action::make('sendMessage')
            ->label('إرسال رسالة')
            ->icon(Heroicon::OutlinedChatBubbleLeftRight)
            ->color('primary')
            ->visible(fn (Model $record) => self::me()->hasAdminPermission('notifications.send') && ($user = $to($record)) && ! $user->isSuspended())
            ->modalHeading(fn (Model $record) => "رسالة إلى {$to($record)?->name}")
            ->modalDescription('تصله في التطبيق مع إشعار، ويستطيع الرد عليك. تجد ردّه في «الشكاوى والدعم».')
            ->modalSubmitActionLabel('إرسال')
            ->schema(self::messageFields())
            ->action(fn (Model $record, array $data) => RunsAdminActions::run(
                fn () => app(SupportCaseService::class)->message($to($record), self::me(), $data['message'] ?? null, $data['image'] ?? null),
                'أُرسلت الرسالة.'
            ));
    }

    /** The same message to people chosen by name, e-mail, phone or number. */
    public static function newMessage(): Action
    {
        return Action::make('newMessage')
            ->label('رسالة جديدة')
            ->icon(Heroicon::OutlinedPencilSquare)
            ->visible(fn () => self::me()->hasAdminPermission('notifications.send'))
            ->modalDescription('تصل كل شخص وحده في التطبيق مع إشعار، ويستطيع الرد عليك هنا.')
            ->modalSubmitActionLabel('إرسال')
            ->schema([
                Select::make('people')->label('إلى')->required()->multiple()->maxItems(50)->searchable()
                    ->placeholder('ابحث بالاسم أو البريد أو الهاتف')
                    ->getSearchResultsUsing(fn (string $search) => self::findPeople($search))
                    ->getOptionLabelsUsing(fn (array $values) => User::whereKey($values)->get()->mapWithKeys(fn (User $u) => [$u->id => self::personLabel($u)])->all()),
                ...self::messageFields(),
            ])
            ->action(function (array $data) {
                $missed = [];
                $people = User::whereNotIn('role', ['admin', 'staff'])->whereKey($data['people'])->get();
                foreach ($people as $user) {
                    try {
                        app(SupportCaseService::class)->message($user, self::me(), $data['message'] ?? null, $data['image'] ?? null);
                    } catch (AdminActionException $e) {
                        $missed[] = "{$user->name}: {$e->getMessage()}";
                    }
                }
                $sent = $people->count() - count($missed);
                $missed === []
                    ? Notification::make()->title("أُرسلت الرسالة. عدد المستلمين: {$sent}")->success()->send()
                    : Notification::make()->title("أُرسلت إلى {$sent}، ولم تصل إلى " . count($missed))->body(implode("\n", $missed))->warning()->persistent()->send();
            });
    }

    /** @return list<Textarea|FileUpload> */
    private static function messageFields(): array
    {
        return [
            Textarea::make('message')->label('الرسالة')->rows(5)->maxLength(2000)->requiredWithout('image')
                ->validationMessages(['required_without' => 'اكتب رسالة أو أرفق صورة.']),
            FileUpload::make('image')->label('صورة (اختياري)')->image()->acceptedFileTypes(['image/jpeg', 'image/png', 'image/webp'])->maxSize(8192)->storeFiles(false),
        ];
    }

    /** @return array<int, string> */
    private static function findPeople(string $search): array
    {
        $like = '%' . mb_strtolower(trim($search)) . '%';

        return User::whereNotIn('role', ['admin', 'staff'])->whereNull('suspended_at')
            ->where(function (Builder $q) use ($like) {
                foreach (['name', 'email', 'phone', 'student_id', 'teacher_id'] as $column) {
                    $q->orWhereRaw("lower({$column}) like ?", [$like]);
                }
            })
            ->orderBy('name')->limit(50)->get()
            ->filter(fn (User $user) => app(StaffScopeService::class)->allowsUser(self::me(), $user))
            ->mapWithKeys(fn (User $user) => [$user->id => self::personLabel($user)])->all();
    }

    private static function personLabel(User $user): string
    {
        return $user->name . ' · ' . (AdminFormat::ROLES[$user->role] ?? $user->role) . " · {$user->email}";
    }

    /**
     * @param  bool  $withMessage  false where the page shows «إرسال رسالة» as its own button
     * @return list<Action>
     */
    public static function all(string $suspendPermission = 'users.suspend', bool $withMessage = true): array
    {
        return [
            ...($withMessage ? [self::sendMessage()] : []),
            self::suspend($suspendPermission),
            self::reactivate($suspendPermission),
            self::addNote(),
            self::resetPassword(),
            self::impersonate(),
            self::delete(),
        ];
    }
}
