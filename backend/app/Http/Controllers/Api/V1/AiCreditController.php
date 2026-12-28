<?php

namespace App\Http\Controllers\Api\V1;

use App\Contracts\PaymentGatewayInterface;
use App\Http\Controllers\Controller;
use App\Models\AiCreditPackage;
use App\Models\AiCreditWallet;
use App\Models\SystemSetting;
use App\Services\AiCreditService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class AiCreditController extends Controller
{
    public function __construct(
        private AiCreditService $aiCreditService,
        private PaymentGatewayInterface $gateway,
    ) {}

    public function show(Request $request): JsonResponse
    {
        $wallet = AiCreditWallet::firstOrCreate(
            ['user_id' => $request->user()->id],
            ['balance' => 0, 'monthly_allowance' => 0, 'extra_credits' => 0]
        );

        return response()->json([
            'data' => [
                'balance' => (int) $wallet->balance,
                'monthly_allowance' => (int) $wallet->monthly_allowance,
                'extra_credits' => (int) $wallet->extra_credits,
                'renewal_date' => optional($wallet->renewal_date)->toDateString(),
                'expires_at' => optional($wallet->expires_at)->toDateString(),
            ],
        ]);
    }

    public function packages(): JsonResponse
    {
        $packages = AiCreditPackage::query()
            ->where('is_active', true)
            ->orderBy('credits')
            ->get();

        return response()->json([
            'data' => $packages->map(fn (AiCreditPackage $package) => [
                'id' => $package->id,
                'name' => $package->name,
                'credits' => (int) $package->credits,
                'price' => (float) $package->price,
            ])->values(),
        ]);
    }

    public function checkout(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'package_id' => ['required', 'integer', 'exists:ai_credits_packages,id'],
        ]);

        $package = AiCreditPackage::findOrFail($validated['package_id']);
        $user = $request->user();

        $pagamentoAtivo = SystemSetting::isTrue('pagamento_ativo', false);
        if (! $pagamentoAtivo) {
            $this->aiCreditService->addCredits(
                $user,
                $package->credits,
                'purchase',
                "Compra de créditos (modo teste): {$package->name}"
            );

            return response()->json([
                'data' => [
                    'status' => 'activated',
                    'package' => $package->name,
                    'credits_added' => (int) $package->credits,
                    'checkout_url' => null,
                ],
            ]);
        }

        $checkout = $this->gateway->createCheckout($user, (float) $package->price, [
            'title' => "Créditos IA — {$package->name}",
            'description' => "Compra de {$package->credits} créditos de IA.",
            'external_reference' => "ai_credits:{$package->id}",
            'success_url' => url('/ai-credits'),
            'pending_url' => url('/ai-credits'),
            'failure_url' => url('/ai-credits/buy'),
        ]);

        if (! ($checkout['ok'] ?? false)) {
            return response()->json([
                'message' => 'Erro ao iniciar checkout: ' . ($checkout['error'] ?? 'gateway indisponível'),
            ], 502);
        }

        return response()->json([
            'data' => [
                'status' => 'pending_payment',
                'package' => $package->name,
                'checkout_url' => $checkout['init_point'] ?? null,
            ],
        ]);
    }
}
