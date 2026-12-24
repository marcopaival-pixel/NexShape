<?php

namespace Tests\Unit;

use App\Models\User;
use App\Support\PatientAccessGuard;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class PatientAccessGuardTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();

        Schema::dropIfExists('users');

        Schema::create('users', function (Blueprint $table) {
            $table->increments('id');
            $table->string('email')->unique();
            $table->string('password_hash')->nullable();
            $table->string('name')->nullable();
            $table->boolean('is_admin')->default(false);
            $table->unsignedBigInteger('academy_company_id')->nullable();
            $table->unsignedBigInteger('clinic_id')->nullable();
            $table->timestamps();
        });
    }

    public function test_admin_without_impersonation_cannot_access_foreign_patient(): void
    {
        $admin = User::withoutEvents(fn () => User::create([
            'email' => 'admin@nexshape.test',
            'name' => 'Admin',
            'password_hash' => 'hash',
            'is_admin' => true,
        ]));

        $patient = User::withoutEvents(fn () => User::create([
            'email' => 'patient@nexshape.test',
            'name' => 'Patient',
            'password_hash' => 'hash',
            'academy_company_id' => 99,
        ]));

        $this->expectException(AuthorizationException::class);

        PatientAccessGuard::assertProfessionalPatientLink($admin, $patient);
    }

    public function test_admin_with_impersonation_can_access_patient_in_tenant(): void
    {
        session(['impersonated_clinic_id' => 1, 'impersonated_company_id' => 7]);

        $admin = User::withoutEvents(fn () => User::create([
            'email' => 'admin2@nexshape.test',
            'name' => 'Admin',
            'password_hash' => 'hash',
            'is_admin' => true,
        ]));

        $patient = User::withoutEvents(fn () => User::create([
            'email' => 'patient2@nexshape.test',
            'name' => 'Patient',
            'password_hash' => 'hash',
            'academy_company_id' => 7,
        ]));

        $resolved = PatientAccessGuard::assertProfessionalPatientLink($admin, $patient);

        $this->assertSame($patient->id, $resolved->id);
    }
}