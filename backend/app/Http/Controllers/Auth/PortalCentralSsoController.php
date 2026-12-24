<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\Auth\HubSsoJwtVerifier;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Log;
use InvalidArgumentException;

class PortalCentralSsoController extends Controller
{
    public function __construct(
        private readonly HubSsoJwtVerifier $verifier,
    ) {}

    public function handle(Request $request): RedirectResponse
    {
        if (!config('services.portal_central.enabled')) {
            return redirect()->route('login')->with('error', 'SSO do Portal Central desativado neste ambiente.');
        }

        $token = $request->query('token');
        if (!is_string($token) || trim($token) === '') {
            return redirect()->route('login')->with('error', 'Token SSO em falta.');
        }

        $secret = (string) config('services.portal_central.sso_secret_key');
        try {
            $claims = $this->verifier->decode($token, $secret);
        } catch (InvalidArgumentException $e) {
            Log::warning('Portal Central SSO rejeitado', ['reason' => $e->getMessage()]);
            return redirect()->route('login')->with('error', 'Falha na autenticação SSO. Tente login normal.');
        }

        $email = strtolower(trim($claims->email));
        $user = User::withoutGlobalScopes()->whereRaw('LOWER(email) = ?', [$email])->first();

        if (!$user) {
            Log::warning('Portal Central SSO: utilizador não encontrado', ['email' => $email]);
            return redirect()->route('login')->with('error', 'Conta não encontrada no NexShape. Contacte o administrador.');
        }

        if ($user->isBlocked() && ! $user->isAdministrator()) {
            return redirect()->route('login')->with('error', 'Conta bloqueada.');
        }

        if (! $user->isActive() && ! $user->isAdministrator() && ! $user->isPending()) {
            return redirect()->route('login')->with('error', 'Conta inativa ou pendente de aprovação.');
        }

        Auth::login($user, false);
        $request->session()->regenerate();
        $request->session()->forget(['active_clinic_id', 'impersonated_clinic_id', 'active_professional_id']);

        $user->last_activity_at = now();
        $user->saveQuietly();

        if ($user->isAdministrator()) {
            session(['active_role' => 'admin']);
            return redirect()->route('admin.dashboard');
        }

        return redirect()->route('dashboard');
    }
}