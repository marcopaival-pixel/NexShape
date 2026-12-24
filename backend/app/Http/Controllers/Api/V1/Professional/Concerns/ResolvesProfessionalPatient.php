<?php

namespace App\Http\Controllers\Api\V1\Professional\Concerns;

use App\Models\User;
use App\Support\PatientAccessGuard;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Http\Request;

trait ResolvesProfessionalPatient
{
    protected function assertProfessionalPatient(Request $request, int $patientId): User
    {
        $professional = $request->user();

        try {
            $patient = PatientAccessGuard::assertProfessionalPatientLink($professional, $patientId);
        } catch (AuthorizationException $e) {
            abort(403, $e->getMessage());
        }

        if (! $professional->isAdministrator()) {
            $linked = $professional->patients()
                ->where('users.id', $patientId)
                ->where('pacientes.status', 'Sim')
                ->exists();

            if (! $linked) {
                abort(403, 'Paciente não vinculado a este profissional.');
            }
        }

        return $patient;
    }
}
