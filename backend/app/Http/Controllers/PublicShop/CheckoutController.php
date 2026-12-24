<?php

namespace App\Http\Controllers\PublicShop;

use App\Http\Controllers\Controller;
use App\Models\ShopShippingMethod;
use App\Services\PublicShop\PublicShopCartService;
use App\Services\PublicShop\PublicShopCatalogService;
use App\Services\PublicShop\ShopCheckoutService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\View\View;

class CheckoutController extends Controller
{
    public function show(PublicShopCartService $cart, PublicShopCatalogService $catalog): View|RedirectResponse
    {
        $resolved = $cart->resolvedCart($catalog);
        if ($resolved['lines'] === []) {
            return redirect()->route('public-shop.index')->with('error', 'Adicione itens antes do checkout.');
        }

        return view('public-shop.checkout', [
            'lines' => $resolved['lines'],
            'subtotal' => $resolved['subtotal'],
            'errors' => $resolved['errors'],
            'requireCpf' => (bool) config('projeto.shop_checkout_require_cpf'),
            'requirePhone' => (bool) config('projeto.shop_checkout_require_phone'),
        ]);
    }

    public function quoteShipping(Request $request, ShopCheckoutService $checkout, PublicShopCatalogService $catalog): JsonResponse
    {
        $cep = $checkout->normalizeCep((string) $request->input('cep', ''));
        if ($cep === null) {
            return response()->json(['ok' => false, 'message' => 'CEP inválido.'], 422);
        }

        $methods = ShopShippingMethod::activeForCep($cep, $catalog->publicCompanyId())
            ->map(fn (ShopShippingMethod $m) => [
                'id' => $m->id,
                'name' => $m->name,
                'price' => (float) $m->price,
                'estimated_days_min' => $m->estimated_days_min,
                'estimated_days_max' => $m->estimated_days_max,
            ]);

        if ($methods->isEmpty()) {
            return response()->json(['ok' => false, 'message' => 'Nenhuma modalidade de entrega para este CEP.'], 422);
        }

        return response()->json(['ok' => true, 'methods' => $methods]);
    }

    public function process(Request $request, ShopCheckoutService $checkout): RedirectResponse
    {
        $rules = [
            'name' => ['required', 'string', 'max:120'],
            'email' => ['required', 'email', 'max:190'],
            'cep' => ['required', 'string', 'max:12'],
            'street' => ['required', 'string', 'max:190'],
            'number' => ['required', 'string', 'max:20'],
            'district' => ['required', 'string', 'max:120'],
            'city' => ['required', 'string', 'max:120'],
            'state' => ['required', 'string', 'size:2'],
            'complement' => ['nullable', 'string', 'max:120'],
            'shipping_method_id' => ['required', 'integer'],
            'idempotency_key' => ['nullable', 'string', 'max:64'],
        ];

        if (config('projeto.shop_checkout_require_phone')) {
            $rules['phone'] = ['required', 'string', 'max:20'];
        } else {
            $rules['phone'] = ['nullable', 'string', 'max:20'];
        }

        if (config('projeto.shop_checkout_require_cpf')) {
            $rules['document'] = ['required', 'string', 'max:20'];
        } else {
            $rules['document'] = ['nullable', 'string', 'max:20'];
        }

        $data = $request->validate($rules);
        $userId = auth()->id();

        $result = $checkout->checkout($data, $userId ? (int) $userId : null);
        if (! $result['ok']) {
            return back()->withInput()->with('error', $result['message'] ?? 'Não foi possível concluir o pedido.');
        }

        /** @var string $initPoint */
        $initPoint = $result['init_point'];

        return redirect()->away($initPoint);
    }
}