<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** The file a teacher sends for verification. Only the teacher and the administration see it. */
class TeacherVerification extends Model
{
    /** Anyone who teaches, with or without an official post. */
    public const KINDS = [
        'state_teacher' => 'أستاذ مرسّم في التعليم العمومي',
        'contract_teacher' => 'أستاذ متعاقد أو مستخلف',
        'private_school_teacher' => 'أستاذ في مدرسة خاصة',
        'university_teacher' => 'أستاذ جامعي',
        'retired_teacher' => 'أستاذ متقاعد',
        'private_tutor' => 'أقدّم دروساً خصوصية',
        'graduate' => 'متخرّج من الجامعة أو المعهد',
        'university_student' => 'طالب جامعي',
        'language_trainer' => 'مدرّب لغات',
        'skills_trainer' => 'مدرّب مهارات (برمجة، تصميم، موسيقى...)',
        'quran_teacher' => 'معلّم قرآن أو علوم شرعية',
        'professional' => 'مهني أو صاحب خبرة في مجالي',
        'other' => 'شيء آخر',
    ];

    public const ID_TYPES = [
        'national_id' => 'بطاقة التعريف الوطنية',
        'passport' => 'جواز السفر',
        'driving_license' => 'رخصة السياقة',
        'residence_card' => 'بطاقة الإقامة',
    ];

    public const PROOF_TYPES = [
        'diploma' => 'شهادة جامعية',
        'work_certificate' => 'شهادة عمل أو قرار تعيين',
        'training_certificate' => 'شهادة تكوين أو شهادة لغة',
        'student_card' => 'بطاقة طالب',
        'cv' => 'سيرة ذاتية',
        'other' => 'وثيقة أخرى',
    ];

    protected $fillable = [
        'teacher_id', 'kind', 'kind_details', 'id_document_type', 'id_document_path', 'proof_type', 'proof_path', 'submitted_at',
    ];

    protected $hidden = ['id_document_path', 'proof_path'];

    protected function casts(): array
    {
        return ['submitted_at' => 'datetime'];
    }

    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'teacher_id');
    }

    public function kindLabel(): ?string
    {
        $label = self::KINDS[$this->kind] ?? null;

        return $label && filled($this->kind_details) ? "{$label}: {$this->kind_details}" : $label;
    }
}
