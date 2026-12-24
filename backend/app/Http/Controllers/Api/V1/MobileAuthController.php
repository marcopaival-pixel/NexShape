<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Plan;
use App\Models\User;
use App\Models\UserConsent;
use App\Models\UserProfile;
use App\Models\WeightEntry;
use App\Rules\CpfValido;
use App\Support\ApiAuthGuard;
use App\Support\ApiTokenIssuer;
use App\Support\Cpf;
use Google_Client;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

class MobileAuthController extends Controller
{
    /**
     * Registrar um novo usuário mobile (paridade com cadastro web do aluno).
     */
    public function register(Request $request): JsonResponse
    {
        $request->merge([
            'cpf' => Cpf::normalize($request->input('cpf')),
        ]);

        $validated = $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'email' => ['required', 'string', 'email', 'max:255', 'unique:users,email'],
            'password' => [
                'required',
                'string',
                'min:8',
                'confirmed',
                'regex:/[A-Z]/',
                'regex:/[0-9]/',
                'regex:/[!@#$%^&*(),.?":{}|<>]/',
            ],
            'account_type' => ['nullable', 'string', 'in:aluno,student,athlete'],
            'birth_date' => ['nullable', 'date', 'before:today'],
            'phone' => ['nullable', 'string', 'max:30'],
            'cpf' => ['nullable', 'string', 'size:11', new CpfValido(), Rule::unique('users', 'cpf')],
            'sex' => ['nullable', 'string', 'in:M,F,m,f,male,female,Masculino,Feminino'],
            'height_cm' => ['nullable', 'integer', 'min:50', 'max:250'],
            'current_weight_kg' => ['nullable', 'numeric', 'min:20', 'max:500'],
            'goal' => ['nullable', 'string', 'max:100'],
            'activity_level' => ['nullable', 'string', 'max:50'],
            'has_injury' => ['nullable', 'boolean'],
            'injury_details' => ['nullable', 'string', 'max:2000'],
            'has_disease' => ['nullable', 'boolean'],
            'disease_details' => ['nullable', 'string', 'max:2000'],
            'uses_medication' => ['nullable', 'boolean'],
            'medication_details' => ['nullable', 'string', 'max:2000'],
            'fitness_notes' => ['nullable', 'string', 'max:2000'],
            'accepted_terms' => ['accepted'],
        ], [
            'password.regex' => 'A senha deve conter pelo menos uma letra maiúscula, um número e um caractere especial.',
            'accepted_terms.accepted' => 'É necessário aceitar os termos de uso e política de privacidade.',
        ]);

        $verificacaoAtiva = \App\Models\SystemSetting::isTrue('verificacao_email_ativa', true);
        $freePlan = Plan::where('name', 'Free')->where('type', 'student')->first();

        $user = DB::transaction(function () use ($validated, $request, $verificacaoAtiva, $freePlan): User {
            $user = new User();
            $user->fill([
                'name' => $validated['name'],
                'email' => $validated['email'],
                'phone' => $validated['phone'] ?? null,
                'cpf' => $validated['cpf'] ?? null,
                'plan_id' => $freePlan?->id,
                'status' => $verificacaoAtiva ? 'pending_email_verification' : 'active',
                'onboarding_status' => $this->hasOnboardingPayload($validated) ? 'completed' : 'pending',
                'profile_completion_percentage' => $this->hasOnboardingPayload($validated) ? 90 : 0,
                'email_verified_at' => $verificacaoAtiva ? null : now(),
            ]);
            $user->setPlainPassword($validated['password']);
            $user->save();

            $user->assignRole('aluno');

            $sex = isset($validated['sex'])
                ? strtoupper(substr((string) $validated['sex'], 0, 1))
                : null;
            if ($sex && ! in_array($sex, ['M', 'F'], true)) {
                $sex = str_contains(strtolower((string) $validated['sex']), 'f') ? 'F' : 'M';
            }

            UserProfile::create([
                'user_id' => $user->id,
                'birth_date' => $validated['birth_date'] ?? null,
                'sex' => $sex ?? '',
                'height_cm' => $validated['height_cm'] ?? null,
                'goal' => $validated['goal'] ?? null,
                'activity_level' => $validated['activity_level'] ?? null,
                'has_injury' => (bool) ($validated['has_injury'] ?? false),
                'injury_details' => $validated['injury_details'] ?? null,
                'has_disease' => (bool) ($validated['has_disease'] ?? false),
                'disease_details' => $validated['disease_details'] ?? null,
                'uses_medication' => (bool) ($validated['uses_medication'] ?? false),
                'medication_details' => $validated['medication_details'] ?? null,
                'fitness_notes' => $validated['fitness_notes'] ?? null,
                'profile_completed_at' => $this->hasOnboardingPayload($validated) ? now() : null,
            ]);

            if (! empty($validated['current_weight_kg'])) {
                WeightEntry::create([
                    'user_id' => $user->id,
                    'weighed_at' => now()->toDateString(),
                    'weight_kg' => $validated['current_weight_kg'],
                ]);
            }

            UserConsent::create([
                'user_id' => $user->id,
                'consent_type' => 'privacy_policy_and_terms',
                'version' => '1.0',
                'ip_address' => $request->ip(),
                'user_agent' => $request->header('User-Agent'),
            ]);

            return $user;
        });

        if ($verificacaoAtiva) {
            try {
                app(\App\Services\EmailVerificationService::class)->sendVerificationEmail($user);
            } catch (\Throwable $e) {
                Log::warning('Cadastro mobile: falha ao enviar e-mail de verificação', [
                    'user_id' => $user->id,
                    'exception' => $e->getMessage(),
                ]);
            }

            return response()->json([
                'message' => 'Cadastro recebido. Confirme seu e-mail para acessar o app.',
                'email_sent' => true,
            ], 201);
        }

        ApiAuthGuard::assertCanAuthenticate($user);

        return response()->json(
            ApiTokenIssuer::response($user, $request->input('device_name', 'mobile-auth')),
            201
        );
    }

    /**
     * Autenticação unificada via Google (id_token).
     */
    public function google(Request $request): JsonResponse
    {
        $request->validate([
            'id_token' => 'required|string',
        ]);

        $idToken = $request->id_token;
        $client = new Google_Client();

        $payload = $client->verifyIdToken($idToken);

        if (!$payload) {
            return response()->json(['message' => 'Token do Google inválido.'], 401);
        }

        $googleId = $payload['sub'];
        $email = $payload['email'];
        $name = $payload['name'];
        $avatar = $payload['picture'] ?? null;

        $user = User::where('email', $email)->first();

        if ($user) {
            if (!$user->google_id) {
                $user->google_id = $googleId;
                $user->provider = 'google';
                if ($avatar && !$user->avatar) {
                    $user->avatar = $avatar;
                }
                $user->save();
            }
        } else {
            $freePlan = Plan::where('name', 'Free')->where('type', 'student')->first();

            DB::beginTransaction();
            try {
                $user = new User();
                $user->name = $name;
                $user->email = $email;
                $user->google_id = $googleId;
                $user->provider = 'google';
                $user->avatar = $avatar;
                $user->status = 'active';
                $user->plan_id = $freePlan?->id;
                $user->onboarding_status = 'pending';
                $user->email_verified_at = now();
                $user->save();

                $user->setPlainPassword(Str::random(24));
                $user->assignRole('aluno');

                UserConsent::create([
                    'user_id' => $user->id,
                    'consent_type' => 'privacy_policy_and_terms',
                    'version' => '1.0',
                    'ip_address' => $request->ip(),
                    'user_agent' => $request->header('User-Agent'),
                ]);

                DB::commit();
            } catch (\Exception $e) {
                DB::rollBack();
                Log::error('Erro ao criar usuário via Google: ' . $e->getMessage());
                return response()->json(['message' => 'Erro interno ao registrar usuário via Google.'], 500);
            }
        }

        ApiAuthGuard::assertCanAuthenticate($user);

        return response()->json(
            ApiTokenIssuer::response($user, 'mobile-google-auth', [
                'avatar' => $user->profile_photo_url ?? null,
            ])
        );
    }

    /**
     * Solicitar redefinição de senha (envio de link padrão Laravel ou código).
     */
    public function forgotPassword(Request $request): JsonResponse
    {
        $request->validate(['email' => 'required|email']);

        Password::broker()->sendResetLink($request->only('email'));

        return response()->json([
            'message' => 'Se o e-mail estiver cadastrado, você receberá instruções para redefinir a senha.',
        ]);
    }

    /**
     * Redefinir a senha (consumindo o token gerado pelo forgotPassword).
     */
    public function resetPassword(Request $request): JsonResponse
    {
        $request->validate([
            'token' => 'required',
            'email' => 'required|email',
            'password' => [
                'required',
                'string',
                'min:8',
                'confirmed',
                'regex:/[A-Z]/',
                'regex:/[0-9]/',
                'regex:/[!@#$%^&*(),.?":{}|<>]/',
            ],
        ], [
            'password.regex' => 'A senha deve conter pelo menos uma letra maiúscula, um número e um caractere especial.',
        ]);

        $status = Password::broker()->reset(
            $request->only('email', 'password', 'password_confirmation', 'token'),
            function ($user, $password) {
                $user->setPlainPassword($password);
            }
        );

        if ($status === Password::PASSWORD_RESET) {
            return response()->json(['message' => __($status)]);
        }

        return response()->json(['message' => __($status)], 400);
    }

    private function hasOnboardingPayload(array $validated): bool
    {
        return ! empty($validated['birth_date'])
            && ! empty($validated['cpf'])
            && ! empty($validated['height_cm'])
            && ! empty($validated['current_weight_kg']);
    }
}
