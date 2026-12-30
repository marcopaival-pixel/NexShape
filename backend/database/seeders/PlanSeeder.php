<?php

namespace Database\Seeders;

use App\Models\AiCreditPackage;
use App\Models\Plan;
use App\Models\PlanFeature;
use App\Models\Role;
use Illuminate\Database\Seeder;

/**
 * Catálogo idempotente de planos: identificador estável em {@see Plan::$code}.
 * Valores comerciais (preço, limites, comissão) só são aplicados na criação do plano.
 */
class PlanSeeder extends Seeder
{
    /** @var list<string> */
    private const COMMERCIAL_ATTRIBUTES = [
        'price',
        'ai_credits',
        'max_workouts',
        'max_diets',
        'max_assessments',
        'max_patients',
        'max_professionals',
        'price_per_professional',
        'min_professionals',
        'commission_rate',
        'trial_days',
    ];

    public function run(): void
    {
        $this->ensurePlanProfileRolesExist();

        foreach ($this->catalogPlans() as $definition) {
            $this->upsertPlan($definition);
        }

        foreach ($this->catalogCreditPackages() as $definition) {
            $this->upsertCreditPackage($definition);
        }
    }

    private function ensurePlanProfileRolesExist(): void
    {
        $profileRoles = [
            ['name' => 'personal', 'label' => 'Personal Trainer', 'description' => 'Profissional de educação física — gerencia alunos, treinos e avaliações individuais.'],
            ['name' => 'nutricionista', 'label' => 'Nutricionista', 'description' => 'Profissional de nutrição — gerencia pacientes, dietas e acompanhamento nutricional.'],
            ['name' => 'academia', 'label' => 'Academia / Estúdio', 'description' => 'Empresa B2B com múltiplos alunos e colaboradores vinculados.'],
        ];

        foreach ($profileRoles as $role) {
            Role::firstOrCreate(['name' => $role['name']], [
                'label' => $role['label'],
                'description' => $role['description'],
            ]);
        }
    }

    /**
     * @param  array<string, mixed>  $definition
     */
    private function upsertPlan(array $definition): void
    {
        $code = $definition['code'];
        $features = $definition['features'];
        $roleNames = $definition['roles'];
        unset($definition['features'], $definition['roles']);

        $commercial = [];
        foreach (self::COMMERCIAL_ATTRIBUTES as $key) {
            if (array_key_exists($key, $definition)) {
                $commercial[$key] = $definition[$key];
                unset($definition[$key]);
            }
        }

        $catalogMeta = $definition;
        $catalogMeta['is_active'] ??= true;

        /** @var Plan $plan */
        $plan = Plan::query()->firstOrNew(['code' => $code]);

        if (! $plan->exists) {
            $legacy = Plan::query()
                ->whereNull('code')
                ->where('type', $catalogMeta['type'])
                ->where('name', $catalogMeta['name'])
                ->first();

            if ($legacy) {
                $plan = $legacy;
                $plan->code = $code;
            }
        }

        if (! $plan->exists) {
            $commercial = array_merge([
                'commission_rate' => 10.00,
                'min_professionals' => 1,
                'price_per_professional' => 0,
            ], $commercial);
            $plan->fill(array_merge($catalogMeta, $commercial));
            $plan->save();
        } else {
            if ($plan->code === null) {
                $plan->code = $code;
            }
            $plan->fill($catalogMeta);
            $plan->save();
        }

        $this->syncPlanFeatures($plan, $features);

        if ($roleNames !== []) {
            $roleIds = Role::query()->whereIn('name', $roleNames)->pluck('id');
            $plan->roles()->sync($roleIds);
        }
    }

    /**
     * @param  list<string>  $enabledFeatures
     */
    private function syncPlanFeatures(Plan $plan, array $enabledFeatures): void
    {
        foreach ($enabledFeatures as $featureKey) {
            PlanFeature::query()->updateOrCreate(
                [
                    'plan_id' => $plan->id,
                    'feature_key' => $featureKey,
                ],
                ['is_enabled' => true]
            );
        }
    }

    /**
     * @param  array<string, mixed>  $definition
     */
    private function upsertCreditPackage(array $definition): void
    {
        $code = $definition['code'];
        $commercial = [
            'credits' => $definition['credits'],
            'price' => $definition['price'],
        ];
        $meta = [
            'name' => $definition['name'],
            'is_active' => $definition['is_active'] ?? true,
        ];

        $package = AiCreditPackage::query()->firstOrNew(['code' => $code]);

        if (! $package->exists) {
            $legacy = AiCreditPackage::query()
                ->whereNull('code')
                ->where('credits', $commercial['credits'])
                ->first();

            if ($legacy) {
                $package = $legacy;
                $package->code = $code;
            }
        }

        if (! $package->exists) {
            $package->fill(array_merge(['code' => $code], $meta, $commercial));
            $package->save();

            return;
        }

        if ($package->code === null) {
            $package->code = $code;
        }
        $package->fill($meta);
        $package->save();
    }

    /**
     * @return list<array<string, mixed>>
     */
    private function catalogPlans(): array
    {
        $studentPlans = [
            [
                'code' => 'student_free',
                'name' => 'Free',
                'description' => 'Acesso básico gratuito para acompanhar seus treinos e evolução inicial.',
                'type' => 'student',
                'price' => 0,
                'ai_credits' => 10,
                'max_workouts' => 3,
                'max_diets' => 1,
                'max_assessments' => 1,
                'trial_days' => 0,
                'is_active' => true,
                'roles' => ['aluno'],
                'features' => [
                    'workout_view',
                    'create_workout',
                    'diet_view',
                    'basic_chat',
                    'community_access',
                    'agenda_view',
                    'dashboard_basic',
                    'profile_access',
                ],
            ],
            [
                'code' => 'student_premium',
                'name' => 'Premium',
                'description' => 'Experiência completa com IA, bioimpedância detalhada e relatórios de performance.',
                'type' => 'student',
                'price' => 29.90,
                'ai_credits' => 1000,
                'max_workouts' => 20,
                'max_diets' => 10,
                'max_assessments' => 50,
                'trial_days' => 7,
                'is_active' => true,
                'roles' => ['aluno'],
                'features' => [
                    'workout_view',
                    'diet_view',
                    'full_chat',
                    'ai_insights',
                    'bioimpedance_history',
                    'evolution_photos',
                    'ai_training',
                    'ai_nutrition',
                    'medical_records',
                    'advanced_reports',
                    'workout_log',
                    'active_rest',
                    'trophies_access',
                ],
            ],
        ];

        $proPlans = [
            [
                'code' => 'professional_starter',
                'name' => 'Profissional Starter',
                'description' => 'Para profissionais que estão começando sua consultoria digital.',
                'type' => 'professional',
                'price' => 29.90,
                'ai_credits' => 2000,
                'max_patients' => 10,
                'trial_days' => 14,
                'is_active' => true,
                'roles' => ['personal', 'nutricionista'],
                'features' => ['patient_management', 'create_workout', 'training_builder', 'nutrition_builder', 'agenda_basics'],
            ],
            [
                'code' => 'professional_pro',
                'name' => 'Profissional PRO',
                'description' => 'O plano ideal para quem quer escalar sua base de clientes com IA e relatórios.',
                'type' => 'professional',
                'price' => 59.90,
                'ai_credits' => 5000,
                'max_patients' => 50,
                'trial_days' => 14,
                'is_active' => true,
                'roles' => ['personal', 'nutricionista'],
                'features' => ['patient_management', 'create_workout', 'training_builder', 'nutrition_builder', 'agenda_full', 'pdf_reports', 'ai_assistance', 'ai_training', 'ai_nutrition', 'create_workout_model'],
            ],
            [
                'code' => 'professional_expert',
                'name' => 'Profissional Expert / Premium',
                'description' => 'Recursos ilimitados, White-Label e automação total para profissionais de elite.',
                'type' => 'professional',
                'price' => 119.90,
                'ai_credits' => 15000,
                'max_patients' => 9999,
                'trial_days' => 14,
                'is_active' => true,
                'roles' => ['personal', 'nutricionista'],
                'features' => ['patient_management', 'create_workout', 'training_builder', 'nutrition_builder', 'agenda_full', 'pdf_reports', 'ai_unlimited', 'white_label', 'marketing_tools', 'ai_training', 'ai_nutrition', 'create_workout_model', 'automated_actions'],
            ],
        ];

        $clinicPlans = [
            [
                'code' => 'clinic_basic',
                'name' => 'Basic / Estúdio',
                'description' => 'Gestão essencial para pequenos estúdios e clínicas multidisciplinares.',
                'type' => 'clinic',
                'price' => 197.00,
                'max_patients' => 100,
                'max_professionals' => 3,
                'ai_credits' => 5000,
                'trial_days' => 30,
                'is_corporate' => true,
                'is_active' => true,
                'roles' => ['academia'],
                'features' => ['clinic_dashboard', 'financial_management', 'multi_professional', 'basic_crm'],
            ],
            [
                'code' => 'clinic_business',
                'name' => 'Business / Clinic',
                'description' => 'Controle avançado de alunos, profissionais e relatórios gerenciais.',
                'type' => 'clinic',
                'price' => 397.00,
                'max_patients' => 500,
                'max_professionals' => 10,
                'ai_credits' => 15000,
                'trial_days' => 30,
                'is_corporate' => true,
                'is_active' => true,
                'roles' => ['academia'],
                'features' => ['clinic_dashboard', 'financial_management', 'multi_professional', 'advanced_crm', 'sales_funnel', 'ai_manager'],
            ],
            [
                'code' => 'clinic_enterprise',
                'name' => 'Enterprise',
                'description' => 'Escala ilimitada para grandes academias e redes de clínicas.',
                'type' => 'clinic',
                'price' => 897.00,
                'max_patients' => 99999,
                'max_professionals' => 999,
                'ai_credits' => 50000,
                'trial_days' => 30,
                'is_corporate' => true,
                'is_active' => true,
                'roles' => ['academia'],
                'features' => ['clinic_dashboard', 'financial_management', 'multi_professional', 'advanced_crm', 'custom_branding', 'api_access', 'audit_logs'],
            ],
        ];

        return array_merge($studentPlans, $proPlans, $clinicPlans);
    }

    /**
     * @return list<array<string, mixed>>
     */
    private function catalogCreditPackages(): array
    {
        return [
            ['code' => 'ai_credits_5k', 'name' => 'Pacote 5k Créditos', 'credits' => 5000, 'price' => 49.90, 'is_active' => true],
            ['code' => 'ai_credits_10k', 'name' => 'Pacote 10k Créditos', 'credits' => 10000, 'price' => 89.90, 'is_active' => true],
            ['code' => 'ai_credits_20k', 'name' => 'Pacote 20k Créditos', 'credits' => 20000, 'price' => 159.90, 'is_active' => true],
        ];
    }
}