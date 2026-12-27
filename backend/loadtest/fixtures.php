<?php

/** Extra synthetic rows for probe.py, on top of `pindo:seed-loadtest`. Refuses production. */

use App\Http\Controllers\Api\Student\CohortLibraryController;
use App\Models\Course;
use App\Models\ExamPaper;
use App\Models\Order;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use Illuminate\Contracts\Console\Kernel;
use Illuminate\Support\Facades\Storage;

$base = getenv('APP_BASE') ?: '/var/www';
require $base . '/vendor/autoload.php';
$app = require $base . '/bootstrap/app.php';
$app->make(Kernel::class)->bootstrap();
if ($app->environment('production')) {
    exit("Refusing to run in production\n");
}

$storm = StudyCohort::where('cohort_code', 'LOADTEST-STORM-1800')->firstOrFail();
$teacher = User::findOrFail($storm->teacher_id);
$rec = SessionRecording::where('recording_code', 'LT_REC_000001')->firstOrFail();
$rec->update(['teacher_id' => $teacher->id]);

$path = Storage::disk('public')->path($rec->video_storage_path);
@mkdir(dirname($path), 0777, true);
$file = fopen($path, 'wb');
for ($i = 0; $i < 60; $i++) {
    fwrite($file, random_bytes(1048576));
}
fclose($file);

$free = StudyCohort::create([
    'teacher_id' => $teacher->id, 'name' => 'Last seat', 'subject' => 'x', 'academic_level' => '3AS', 'is_active' => true, 'max_students' => 1,
]);
$free->forceFill(['free_status' => 'approved'])->saveQuietly();   // free cohorts open with the administration's agreement
$paid = StudyCohort::create([
    'teacher_id' => $teacher->id, 'name' => 'Paid', 'subject' => 'x', 'academic_level' => '3AS', 'is_active' => true, 'max_students' => 500,
    'included_sessions_count' => 8, 'sells_live' => true, 'live_sessions_price' => 2500,
]);
$payer = User::where('email', 'stu_999@loadtest.local')->first() ?? User::where('email', 'like', 'stu_%')->latest('id')->firstOrFail();
$order = Order::create([
    'user_id' => $payer->id, 'cohort_id' => $paid->id, 'package_type' => 'live_only', 'amount' => 10000, 'currency' => 'DZD',
    'status' => Order::STATUS_COMPLETED, 'payment_method' => 'BaridiMob', 'paid_at' => now(),
]);
TeacherEarning::create([
    'teacher_id' => $teacher->id, 'order_id' => $order->id, 'cohort_id' => $paid->id, 'gross_amount' => 10000, 'net_amount' => 8500, 'platform_fee' => 1500, 'status' => 'available',
]);

echo json_encode([
    'stream_url' => CohortLibraryController::buildSignedRecordingUrl($rec->fresh(), $teacher->id),
    'free_cohort' => $free->id,
    'paid_cohort' => $paid->id,
    'exam' => ExamPaper::query()->value('id'),
    'message' => App\Models\CohortChatMessage::where('cohort_id', $storm->id)->max('id'),
    'teacher_id' => $teacher->id,
    'teacher_code' => $teacher->teacher_id,
]);
