<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\BilingualTaxonomyService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class UniversityTaxonomyTest extends TestCase
{
    use RefreshDatabase;

    public function test_public_university_taxonomy_endpoint_returns_algerian_specialties_and_modules(): void
    {
        $response = $this->getJson('/api/v1/taxonomy/university');

        $response->assertOk()
            ->assertJsonPath('status', 'success')
            ->assertJsonStructure([
                'status',
                'data' => [
                    'system',
                    'cycles',
                    'specialties' => [
                        '*' => ['domain', 'specialty', 'modules'],
                    ],
                ],
            ]);

        $specialties = collect($response->json('data.specialties'));
        $this->assertGreaterThanOrEqual(20, $specialties->count());
        foreach ($specialties as $entry) {
            $this->assertNotEmpty($entry['modules'], 'Every university specialty must expose its taught modules.');
        }
    }

    public function test_teacher_can_create_university_cohort_with_specialty_and_module_and_student_finds_bilingually(): void
    {
        Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);

        $teacher = User::create([
            'name' => 'Prof. Med Algeria',
            'email' => 'prof.univ@example.com',
            'password' => bcrypt('SecretPass123!'),
            'role' => Role::TEACHER,
            'teacher_id' => 'TCH_UNIV_DZ',
            'teaching_levels' => ['University & Higher Ed'],
            'teaching_years' => ['L1', 'M1'],
            'teaching_subjects' => ['التشريح البشري العام والعضوي (Anatomie)'],
        ]);

        $createResp = $this->actingAs($teacher)->postJson('/api/v1/teacher/cohorts', [
            'name' => 'فوج التشريح البشري - سنة أولى طب الجزائر',
            'academic_level' => 'العلوم الطبية والبيطرية (Médecine)',
            'stream' => 'الطب البشري (Médecine Générale)',
            'subject' => 'التشريح البشري والعضوي والعصبي (Anatomie)',
            'max_students' => 250,
            'live_sessions_price' => 3000,
            'library_price' => 1500,
            'bundle_price' => 4000,
            'include_library' => true,
        ]);

        $createResp->assertStatus(201)
            ->assertJsonPath('data.stream', 'الطب البشري (Médecine Générale)')
            ->assertJsonPath('data.subject', 'التشريح البشري والعضوي والعصبي (Anatomie)');

        // Create second cohort in Engineering (Génie Civil -> RDM)
        $this->actingAs($teacher)->postJson('/api/v1/teacher/cohorts', [
            'name' => 'مقاومة المواد L2/L3 - الهندسة المدنية',
            'academic_level' => 'مهندس دولة والأقسام التحضيرية (Ingéniorat)',
            'stream' => 'الهندسة المدنية والأشغال العمومية (Génie Civil)',
            'subject' => 'مقاومة المواد (RDM - Résistance des Matériaux)',
            'max_students' => 100,
            'live_sessions_price' => 2500,
            'include_library' => false,
        ])->assertStatus(201);

        // Search in Arabic or French via bilingual expansion
        $byFrenchModule = $this->getJson('/api/v1/cohorts?search=Anatomie');
        $byFrenchModule->assertOk();
        $this->assertCount(1, $byFrenchModule->json('data'));
        $this->assertSame('الطب البشري (Médecine Générale)', $byFrenchModule->json('data.0.stream'));

        $byFrenchRdm = $this->getJson('/api/v1/cohorts?subject=' . urlencode('مقاومة المواد'));
        $byFrenchRdm->assertOk();
        $this->assertCount(1, $byFrenchRdm->json('data'));
        $this->assertSame('الهندسة المدنية والأشغال العمومية (Génie Civil)', $byFrenchRdm->json('data.0.stream'));

        $byStream = $this->getJson('/api/v1/cohorts?stream=' . urlencode('الطب البشري'));
        $byStream->assertOk();
        $this->assertCount(1, $byStream->json('data'));

        // Verify BilingualTaxonomyService expands university terms across languages
        $variants = BilingualTaxonomyService::expandSearchVariants('RDM');
        $this->assertTrue(collect($variants)->contains(fn ($v) => str_contains($v, 'مقاومة المواد')));
    }
}
