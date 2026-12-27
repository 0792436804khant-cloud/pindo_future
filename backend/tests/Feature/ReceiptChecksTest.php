<?php

namespace Tests\Feature;

use App\Filament\Pages\PlatformSettingsPage;
use App\Filament\Resources\Receipts\Pages\ListReceipts;
use App\Filament\Resources\Receipts\Pages\ViewReceipt;
use App\Filament\Resources\Receipts\ReceiptResource;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Payments\PlatformAccount;
use App\Services\Payments\ReceiptChecks;
use App\Services\Payments\ReceiptQueue;
use App\Support\PostalAccount;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Livewire\Livewire;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** What the student writes about the transfer, what the reviewer is warned about, and in which order. */
class ReceiptChecksTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private const OURS = '00799999004147536876';

    private User $root;

    private StudyCohort $cohort;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        Storage::fake('public');
        $this->root = $this->superAdmin();
        $this->cohort = $this->cohort();
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    private function cohort(): StudyCohort
    {
        return StudyCohort::create([
            'teacher_id' => $this->makeUser('teacher')->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'included_sessions_count' => 8, 'max_students' => 50, 'sells_live' => true, 'live_sessions_price' => 2500,
        ])->refresh();
    }

    private function post_receipt(User $student, array $extra = [], ?string $url = null)
    {
        return $this->actingAs($student, 'sanctum')->post('/api/v1/student/' . ($url ?? "cohorts/{$this->cohort->id}/subscribe-receipt"), $extra + [
            'receipt' => UploadedFile::fake()->createWithContent('r.pdf', '%PDF-1.4 ' . uniqid('', true)),
            'payment_method' => 'BaridiMob',
        ], ['Accept' => 'application/json']);
    }

    private function details(array $extra = []): array
    {
        return $extra + [
            'sender_account' => PostalAccount::ripOf('12345678'), 'sender_name' => 'كمال بن علي', 'paid_amount' => 2500,
            'transfer_date' => now('Africa/Algiers')->toDateString(), 'destination_account' => self::OURS, 'tx_reference' => 'AB' . random_int(100000, 999999),
        ];
    }

    private function sent(array $extra = [], ?User $student = null): Order
    {
        return Order::findOrFail($this->post_receipt($student ?? $this->makeUser('student'), $extra)->assertCreated()->json('data.order_id'));
    }

    /** @return list<string> */
    private function problems(Order $order): array
    {
        return array_column(app(ReceiptChecks::class)->problems($order->fresh()), 'text');
    }

    private function notices(Order $order): string
    {
        return collect(app(ReceiptChecks::class)->all($order->fresh()))->where('level', ReceiptChecks::NOTICE)->pluck('text')->implode(' ');
    }

    /* ------------------------------------------------------------------ what the student sends */

    public function test_the_transfer_details_are_kept_and_a_clean_receipt_raises_nothing(): void
    {
        $order = $this->sent($this->details(['sender_account' => '٠٠٧ ' . substr(PostalAccount::ripOf('12345678'), 3)]));

        $this->assertSame([PostalAccount::ripOf('12345678'), '0012345678', 'كمال بن علي', '2500.00', self::OURS],
            [$order->sender_account, $order->sender_ccp, $order->sender_name, $order->paid_amount, $order->destination_account]);
        $this->assertSame([], app(ReceiptChecks::class)->all($order));
        $this->assertEqualsWithDelta(24 * 60, now()->diffInMinutes($order->review_due_at), 1);
        $this->assertArrayNotHasKey('sender_account', $order->toArray());
    }

    public function test_a_receipt_of_an_older_app_is_still_accepted(): void
    {
        $order = $this->sent();
        $this->assertNull($order->sender_account);
        $this->assertSame([], $this->problems($order));
        $this->assertStringContainsString('نسخة قديمة', $this->notices($order));
    }

    public function test_impossible_details_are_refused_in_arabic(): void
    {
        $student = $this->makeUser('student');
        $cases = [
            'غير كامل' => ['sender_account' => '0079999900123'],
            'حساب المنصة' => ['sender_account' => self::OURS],
            'لم يأت بعد' => ['transfer_date' => now()->addDays(3)->toDateString()],
            'غير صحيح' => ['transfer_date' => '12/05/2026'],
            'بالأرقام' => ['paid_amount' => 'ألفان'],
        ];
        foreach ($cases as $said => $wrong) {
            $message = $this->post_receipt($student, $this->details($wrong))->assertStatus(422)->json('message');
            $this->assertStringContainsString($said, $message);
            $this->assertDoesNotMatchRegularExpression('/and \d+ more/', $message);
        }
        $this->assertSame(0, Order::count());
    }

    public function test_a_doubtful_key_is_shown_to_the_reviewer_not_refused(): void
    {
        $order = $this->sent($this->details(['sender_account' => '00799999001234567800']));
        $this->assertStringContainsString('مفتاح RIP', $this->notices($order));
    }

    public function test_the_app_asks_the_server_for_the_account(): void
    {
        $this->getJson('/api/v1/student/payment-account')->assertUnauthorized();
        $this->actingAs($this->makeUser('student'), 'sanctum')->getJson('/api/v1/student/payment-account')->assertOk()
            ->assertJsonPath('data.rip', self::OURS)->assertJsonPath('data.ccp_number', '0041475368')->assertJsonPath('data.ccp_key', '76')
            ->assertJsonPath('data.review_eta_hours', 24);
    }

    /* ---------------------------------------------------------------- what the reviewer is told */

    public function test_problems_are_pointed_out(): void
    {
        $this->assertStringContainsString('أقل من السعر', implode($this->problems($this->sent($this->details(['paid_amount' => 2000])))));
        $this->assertStringContainsString('حساب غير حساب المنصة', implode($this->problems($this->sent($this->details(['destination_account' => PostalAccount::ripOf('999999')])))));
        $this->assertStringContainsString('التحويل قديم', implode($this->problems($this->sent($this->details(['transfer_date' => now()->subDays(40)->toDateString()])))));
        $this->assertStringContainsString('أكثر من السعر', $this->notices($this->sent($this->details(['paid_amount' => 3000]))));
    }

    public function test_the_same_transfer_sent_twice_is_found_even_with_another_picture(): void
    {
        $first = $this->sent($this->details(['tx_reference' => 'TRX-778899']));
        $sameNumber = $this->sent($this->details(['tx_reference' => 'trx-778899', 'paid_amount' => 2600]));
        $this->assertStringContainsString("نفس رقم العملية في طلب آخر: {$first->order_number}", implode($this->problems($sameNumber)));

        $noNumber = $this->sent($this->details(['tx_reference' => null]));
        $this->assertStringContainsString('نفس المرسل والمبلغ والتاريخ', implode($this->problems($noNumber)));

        // A father paying twice the same day for two children: two transaction numbers.
        $brother = $this->sent($this->details(['tx_reference' => 'TRX-112233']));
        $this->assertStringNotContainsString($first->order_number, implode($this->problems($brother)));
        $this->assertStringContainsString('دفع لتلاميذ آخرين', $this->notices($brother));
    }

    public function test_another_sender_than_last_time_is_only_a_notice(): void
    {
        $student = $this->makeUser('student');
        $first = $this->sent($this->details(), $student);
        app(ReceiptReviewService::class)->approve($first, $this->root);
        $second = $this->sent($this->details(['sender_account' => PostalAccount::ripOf('555555')]), $student);

        $this->assertSame([], $this->problems($second));
        $this->assertStringContainsString('من حساب آخر', $this->notices($second));

        $third = $this->makeUser('student');
        app(ReceiptReviewService::class)->approve($this->sent($this->details(['sender_account' => PostalAccount::ripOf('777777')]), $third), $this->root);
        $sameAsCcp = $this->sent($this->details(['sender_account' => '777777']), $third);
        $this->assertStringNotContainsString('من حساب آخر', $this->notices($sameAsCcp));
    }

    /* -------------------------------------------------------------------------- platform account */

    public function test_only_the_owner_changes_the_account_with_a_password_and_everyone_knows(): void
    {
        $new = PostalAccount::ripOf('87654321');
        $waiting = $this->sent($this->details());
        $old = $this->sent();
        $form = ['rip' => $new, 'rip_again' => $new, 'ccp_key' => '12', 'holder' => 'بيندو', 'password' => 'Secret-Pass-123'];

        $this->actingAs($this->root, 'web');
        $page = fn () => Livewire::test(PlatformSettingsPage::class)->assertOk();
        $page()->assertSee('0041475368');
        $page()->callAction('changeAccount', ['password' => 'wrong'] + $form)->assertHasActionErrors(['password']);
        $page()->callAction('changeAccount', ['rip_again' => self::OURS] + $form)->assertHasActionErrors(['rip_again']);
        $page()->callAction('changeAccount', ['rip' => '00799999008765432100', 'rip_again' => '00799999008765432100'] + $form)->assertHasActionErrors(['rip']);
        $this->assertSame(self::OURS, app(PlatformAccount::class)->rip());

        $page()->callAction('changeAccount', $form)->assertHasNoActionErrors();
        $this->assertSame([$new, '0087654321', '12'], [app(PlatformAccount::class)->rip(), app(PlatformAccount::class)->current()['ccp_number'], app(PlatformAccount::class)->current()['ccp_key']]);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $this->root->id, 'type' => 'payment_account_changed']);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'settings.updated']);

        $this->assertStringContainsString('حساب غير حساب المنصة', implode($this->problems($waiting)));
        $this->assertStringContainsString('نسخة قديمة', implode($this->problems($old)));
    }

    public function test_saving_the_other_settings_keeps_the_account(): void
    {
        $this->actingAs($this->root, 'web');
        Livewire::test(PlatformSettingsPage::class)->set('data.payments__review_eta_hours', 12)->call('save')->assertHasNoErrors();
        $this->assertSame(self::OURS, app(PlatformAccount::class)->rip());
        $this->assertEqualsWithDelta(12 * 60, now()->diffInMinutes($this->sent()->review_due_at), 1);
    }

    public function test_staff_cannot_change_the_account(): void
    {
        $this->expectException(AdminActionException::class);
        app(PlatformAccount::class)->change(PostalAccount::ripOf('87654321'), '12', 'x', $this->staff(['finance']));
    }

    /* ---------------------------------------------------------------------- order and deadlines */

    public function test_the_nearest_deadline_comes_first_and_an_extra_session_before_it_starts(): void
    {
        $student = $this->makeUser('student');
        app(ReceiptReviewService::class)->approve($this->sent([], $student), $this->root);
        $oldest = $this->sent();
        $this->travel(2)->hours();
        $newer = $this->sent();
        $session = ClassroomSession::create(['user_id' => $this->cohort->teacher_id, 'cohort_id' => $this->cohort->id, 'title' => 'مراجعة', 'status' => 'scheduled',
            'scheduled_at' => now()->addHours(3), 'session_category' => 'extra_paid', 'extra_price_dzd' => 600]);
        $extra = Order::findOrFail($this->post_receipt($student, [], "sessions/{$session->session_id}/receipt")->assertCreated()->json('data.order_id'));

        $this->assertEqualsWithDelta(180, now()->diffInMinutes($extra->review_due_at), 1);
        $queue = app(ReceiptQueue::class);
        $this->assertSame([$extra->id, $oldest->id, $newer->id, $extra->id],
            [$queue->next()->id, $queue->next($extra)->id, $queue->next($oldest)->id, $queue->next($newer)->id]);

        $this->actingAs($this->root, 'web');
        Livewire::test(ListReceipts::class)->assertCanSeeTableRecords([$extra, $oldest, $newer], inOrder: true);
    }

    public function test_answering_a_receipt_opens_the_next_one(): void
    {
        [$a, $b] = [$this->sent(), $this->sent()];
        $this->actingAs($this->root, 'web');

        Livewire::test(ViewReceipt::class, ['record' => $a->id])->callAction('approveReceipt', ['received' => 2500, 'arrived' => true])->assertRedirect(ReceiptResource::getUrl('view', ['record' => $b]));
        Livewire::test(ViewReceipt::class, ['record' => $b->id])->callAction('rejectReceipt', ['reason' => 'الوصل غير واضح.'])->assertRedirect(ReceiptResource::getUrl('index'));
        $this->assertSame(['completed', 'failed'], [$a->fresh()->status, $b->fresh()->status]);
    }

    public function test_a_receipt_is_accepted_only_after_comparing_it_and_never_with_a_smaller_amount(): void
    {
        $order = $this->sent($this->details());
        $this->actingAs($this->root, 'web');
        $page = fn () => Livewire::test(ViewReceipt::class, ['record' => $order->id]);
        $all = ['received' => 2500, 'account_ok' => true, 'arrived' => true];

        $page()->callAction('approveReceipt')->assertHasActionErrors(['received', 'account_ok', 'arrived']);
        // The student wrote 2500, the picture shows 2000
        $page()->callAction('approveReceipt', ['received' => 2000] + $all)->assertHasActionErrors(['received']);
        $page()->callAction('approveReceipt', ['account_ok' => false] + $all)->assertHasActionErrors(['account_ok']);
        $this->assertSame('pending', $order->fresh()->status);

        $page()->callAction('approveReceipt', $all)->assertHasNoActionErrors();
        $this->assertSame(['completed', '2500.00'], [$order->fresh()->status, $order->fresh()->verified_amount]);
    }

    public function test_a_stated_shortage_is_refused_unless_the_picture_shows_the_whole_price(): void
    {
        $order = $this->sent($this->details(['paid_amount' => 250]));
        try {
            app(ReceiptReviewService::class)->approve($order, $this->root);
            $this->fail('A short payment was accepted.');
        } catch (AdminActionException $e) {
            $this->assertStringContainsString('ينقص 2250 دج', $e->getMessage());
        }
        // It was only a typing mistake
        app(ReceiptReviewService::class)->approve($order, $this->root, received: 2500.0);
        $this->assertSame('completed', $order->fresh()->status);
    }

    public function test_the_review_page_shows_what_to_compare(): void
    {
        $order = $this->sent($this->details(['paid_amount' => 1000]));
        $this->actingAs($this->root, 'web');
        Livewire::test(ViewReceipt::class, ['record' => $order->id])
            ->assertSee('كمال بن علي')->assertSee(PostalAccount::format(PostalAccount::ripOf('12345678')))
            ->assertSee('ناقص')->assertSee('الفوج 1 من 1: فوج')->assertSee('أقل من السعر')->assertSee('بقي 23 سا');
        $this->get('/control/receipts/' . $order->id)->assertOk();
        $this->travel(30)->hours();
        Livewire::test(ListReceipts::class)->assertSee('متأخر 6 سا')->assertSee('تجاوزت مهلتها: 1');
    }

    public function test_reviewers_are_alerted_once_before_the_deadline(): void
    {
        $finance = $this->staff(['finance']);
        $support = $this->staff(['support'], email: 'support@pindofuture.test');
        $this->sent();
        $this->artisan('pindo:alert-late-receipts')->assertSuccessful();
        $this->assertSame(0, AppNotification::where('type', 'receipts_due')->count());

        $this->travel(21)->hours();
        $this->artisan('pindo:alert-late-receipts')->assertSuccessful();
        $this->artisan('pindo:alert-late-receipts')->assertSuccessful();
        $told = AppNotification::where('type', 'receipts_due')->pluck('user_id')->sort()->values()->all();
        $this->assertSame([$this->root->id, $finance->id], $told);
        $this->assertNotContains($support->id, $told);
    }
}
