<?php

namespace Database\Seeders;

use App\Models\AcademyCompany;
use App\Models\User;
use App\Support\Seeding\SeederEnvironment;
use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Cenário multi-tenant para testes de isolamento (C2) — não executar em produção.
 */
class TenantSecurityTestSeeder extends Seeder
{
    use GuardsSeederEnvironment;

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $qaPassword = SeederEnvironment::syntheticUserPassword('TENANT_TEST_USER_PASSWORD');

        $clinicaAlpha = AcademyCompany::updateOrCreate(
            ['slug' => 'clinica-alpha'],
            [
                'name' => 'Clínica Alpha - Unidade Norte [SYNTHETIC]',
                'is_active' => true,
            ]
        );
        if (! $clinicaAlpha->uuid) {
            $clinicaAlpha->uuid = (string) Str::uuid();
            $clinicaAlpha->save();
        }

        $clinicaBeta = AcademyCompany::updateOrCreate(
            ['slug' => 'clinica-beta'],
            [
                'name' => 'Clínica Beta - Unidade Sul [SYNTHETIC]',
                'is_active' => true,
            ]
        );
        if (! $clinicaBeta->uuid) {
            $clinicaBeta->uuid = (string) Str::uuid();
            $clinicaBeta->save();
        }

        $users = [
            ['email' => 'pro@test.com', 'name' => 'Dr. João Silva [SYNTHETIC]', 'role' => 'professional'],
            ['email' => 'pac@test.com', 'name' => 'Maria Souza (Multi-Clínica) [SYNTHETIC]', 'role' => 'paciente'],
            ['email' => 'jose@test.com', 'name' => 'José Santos (Apenas Alpha) [SYNTHETIC]', 'role' => 'paciente'],
            ['email' => 'aluno@test.com', 'name' => 'Carlos Aluno (Sem Clínica) [SYNTHETIC]', 'role' => 'aluno'],
        ];

        $createdUsers = [];

        foreach ($users as $userData) {
            $user = User::query()->where('email', $userData['email'])->first();

            if (! $user) {
                $user = new User([
                    'email' => $userData['email'],
                    'name' => $userData['name'],
                    'uuid' => (string) Str::uuid(),
                    'status' => 'active',
                    'email_verified_at' => now(),
                    'registration_approval_status' => 'approved',
                ]);
                $user->setPlainPassword($qaPassword, SeederEnvironment::appEnv() !== 'local');
            } else {
                $user->name = $userData['name'];
                if (! $user->uuid) {
                    $user->uuid = (string) Str::uuid();
                }
                $user->status = $user->status ?: 'active';
                $user->email_verified_at = $user->email_verified_at ?? now();
                $user->registration_approval_status = $user->registration_approval_status ?: 'approved';
                $user->save();
            }

            $user->assignRole($userData['role']);
            $createdUsers[$userData['email']] = $user;
        }

        $profissional = $createdUsers['pro@test.com'];
        $maria = $createdUsers['pac@test.com'];
        $jose = $createdUsers['jose@test.com'];

        $this->linkUserToClinic($profissional, $clinicaAlpha, 'professional');
        $this->linkUserToClinic($profissional, $clinicaBeta, 'professional');
        $this->linkUserToClinic($maria, $clinicaAlpha, 'patient');
        $this->linkUserToClinic($maria, $clinicaBeta, 'patient');
        $this->linkUserToClinic($jose, $clinicaAlpha, 'patient');

        $this->upsertTreatmentPlan(
            $maria->id,
            $profissional->id,
            $clinicaAlpha->id,
            'Tratamento Maria na Clínica ALPHA',
            'Fisioterapia 2x por semana'
        );
        $this->upsertTreatmentPlan(
            $maria->id,
            $profissional->id,
            $clinicaBeta->id,
            'Tratamento Maria na Clínica BETA',
            'Hidroginástica 3x por semana'
        );
        $this->upsertTreatmentPlan(
            $jose->id,
            $profissional->id,
            $clinicaAlpha->id,
            'Tratamento José na Clínica ALPHA',
            null
        );
    }

    private function linkUserToClinic(User $user, AcademyCompany $clinic, string $role): void
    {
        $existing = DB::table('clinic_user')
            ->where('user_id', $user->id)
            ->where('academy_company_id', $clinic->id)
            ->where('role', $role)
            ->first();

        DB::table('clinic_user')->updateOrInsert(
            [
                'user_id' => $user->id,
                'academy_company_id' => $clinic->id,
                'role' => $role,
            ],
            [
                'uuid' => $existing?->uuid ?? (string) Str::uuid(),
                'status' => 'active',
                'created_at' => $existing?->created_at ?? now(),
                'updated_at' => now(),
            ]
        );
    }

    private function upsertTreatmentPlan(
        int $patientId,
        int $professionalId,
        int $companyId,
        string $diagnosis,
        ?string $carePlan,
    ): void {
        $match = [
            'patient_id' => $patientId,
            'professional_id' => $professionalId,
            'academy_company_id' => $companyId,
            'diagnosis' => $diagnosis,
        ];

        $existing = DB::table('patient_treatment_plans')->where($match)->first();

        $payload = [
            'care_plan' => $carePlan,
            'updated_at' => now(),
        ];

        if ($existing) {
            DB::table('patient_treatment_plans')->where('id', $existing->id)->update($payload);

            return;
        }

        DB::table('patient_treatment_plans')->insert(array_merge($match, $payload, [
            'created_at' => now(),
        ]));
    }
}