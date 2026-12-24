<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Garante que rotas /finance/* aceitam apenas métodos de leitura.
 */
class EnsureFinanceHubReadOnly
{
    /** @var list<string> */
    private const ALLOWED = ['GET', 'HEAD', 'OPTIONS'];

    public function handle(Request $request, Closure $next): Response
    {
        if (! in_array($request->method(), self::ALLOWED, true)) {
            return response()->json(['error' => 'method_not_allowed'], 405);
        }

        return $next($request);
    }
}