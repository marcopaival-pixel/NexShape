<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Autenticação M2M somente leitura para o Paiva Finance Hub (pull).
 */
class VerifyFinanceHubReadToken
{
    public function handle(Request $request, Closure $next): Response
    {
        $expected = config('services.finance_hub.read_token');

        if (! is_string($expected) || $expected === '') {
            return response()->json([
                'error' => 'finance_hub_not_configured',
                'message' => 'FINANCE_HUB_READ_TOKEN não configurado.',
            ], 503);
        }

        $provided = $request->bearerToken();
        if (! is_string($provided) || ! hash_equals($expected, $provided)) {
            return response()->json(['error' => 'unauthorized'], 401);
        }

        return $next($request);
    }
}