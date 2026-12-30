<?php

namespace Database\Seeders;

use App\Models\User;
use Carbon\Carbon;
use Illuminate\Database\Seeder;
use App\Support\Seeding\SeederEnvironment;

class MasterUserSeeder extends Seeder
{
    public function run(): void
    {
        $email = strtolower(trim((string) env('MASTER_USER_EMAIL', 'master@academia.com')));
        $plainPassword = SeederEnvironment::requireBootstrapSecret('MASTER_USER_PASSWORD', 'usuário master');
        $forcePasswordChange = SeederEnvironment::appEnv() === 'local';

        $user = User::query()->whereRaw('LOWER(email) = ?', [$email])->first();

        if (! $user) {
            $user = new User;
            $user->fill([
                'name' => (string) env('MASTER_USER_NAME', 'Master Academia'),
                'email' => $email,
                'is_admin' => true,
                'is_premium' => true,
                'premium_expires_at' => Carbon::now()->addYears(50),
                'status' => 'active',
                'email_verified_at' => now(),
                'registration_approval_status' => 'approved',
                'created_at' => Carbon::now(),
            ]);
            $user->setPlainPassword($plainPassword, $forcePasswordChange);

            return;
        }

        $user->fill([
            'status' => $user->status ?: 'active',
            'email_verified_at' => $user->email_verified_at ?? now(),
            'registration_approval_status' => $user->registration_approval_status ?: 'approved',
        ]);

        if (! $user->is_admin) {
            $user->is_admin = true;
        }

        $user->save();
    }
}