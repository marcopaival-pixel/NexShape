<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

class SessionTimeoutMiddleware
{
    /**
     * @param  \Closure(\Illuminate\Http\Request): (\Symfony\Component\HttpFoundation\Response)  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        // API com Bearer (sem cookie de sessão) não usa timeout de sessão web.
        if ($request->is('api/*') && ! $request->hasSession()) {
            return $next($request);
        }

        $user = Auth::user();

        if ($user && $user->last_activity_at) {
            $timeoutMinutes = $this->getTimeoutMinutes($user);
            $lastActivity = \Carbon\Carbon::parse($user->last_activity_at);

            if ($lastActivity->diffInMinutes(now()) >= $timeoutMinutes) {
                if ($request->hasSession()) {
                    Auth::guard('web')->logout();
                    $request->session()->invalidate();
                    $request->session()->regenerateToken();
                }

                if ($request->expectsJson() || $request->is('api/*')) {
                    return response()->json([
                        'message' => 'Sua sessão expirou por segurança. Entre novamente para continuar.',
                        'expired' => true,
                    ], 401);
                }

                return redirect()->route('login')->with('error', 'Sua sessão expirou por segurança. Entre novamente para continuar.');
            }
        }

        if ($user) {
            $isAjax = $request->ajax() || $request->wantsJson() || $request->is('api/*');
            $hasActivityHeader = $request->hasHeader('X-User-Activity') && $request->header('X-User-Activity') === 'true';

            if (! $isAjax || $hasActivityHeader) {
                $user->last_activity_at = now();
                $user->saveQuietly();
            }
        }

        return $next($request);
    }

    private function getTimeoutMinutes($user): int
    {
        if ($user->isSuperAdmin()) {
            return 15;
        }

        if ($user->hasRole(['paciente', 'aluno'])) {
            return 60;
        }

        return 30;
    }
}