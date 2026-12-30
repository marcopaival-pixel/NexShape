<?php

namespace Database\Seeders;

use App\Models\AcademyCompany;
use App\Models\Clinic;
use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;

/**
 * Clínicas demonstrativas vinculadas à empresa modelo — somente QA (fail-closed em produção).
 */
class ClinicSeeder extends Seeder
{
    use GuardsSeederEnvironment;

    private const DEMO_SLUG_PREFIX = 'demo-';

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $company = AcademyCompany::query()->where('slug', 'principal')->first();
        if (! $company) {
            $this->command?->warn('ClinicSeeder: empresa slug=principal não encontrada — execute AcademyCompanySeeder antes.');

            return;
        }

        $clinics = [
            [
                'slug' => self::DEMO_SLUG_PREFIX.'clinica-viva-bem',
                'name' => '[DEMO] Clínica Viva Bem',
                'primary_color' => '#10b981',
            ],
            [
                'slug' => self::DEMO_SLUG_PREFIX.'clinica-corpo-saudavel',
                'name' => '[DEMO] Clínica Corpo Saudável',
                'primary_color' => '#3b82f6',
            ],
        ];

        foreach ($clinics as $data) {
            Clinic::query()->updateOrCreate(
                [
                    'slug' => $data['slug'],
                    'academy_company_id' => $company->id,
                ],
                [
                    'name' => $data['name'],
                    'primary_color' => $data['primary_color'],
                    'is_active' => true,
                ]
            );
        }
    }
}