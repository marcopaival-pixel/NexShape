<?php

namespace App\Http\Controllers\PublicShop;

use App\Http\Controllers\Controller;
use App\Services\PublicShop\PublicShopCartService;
use App\Services\PublicShop\PublicShopCatalogService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\View\View;

class CartController extends Controller
{
    public function show(PublicShopCartService $cart, PublicShopCatalogService $catalog): View
    {
        $resolved = $cart->resolvedCart($catalog);

        return view('public-shop.cart', [
            'lines' => $resolved['lines'],
            'subtotal' => $resolved['subtotal'],
            'errors' => $resolved['errors'],
            'itemCount' => $cart->countItems(),
        ]);
    }

    public function add(Request $request, PublicShopCartService $cart): RedirectResponse
    {
        $data = $request->validate([
            'product_id' => ['required', 'integer'],
            'variant_id' => ['nullable', 'integer'],
            'quantity' => ['nullable', 'integer', 'min:1', 'max:99'],
            'customization_notes' => ['nullable', 'string', 'max:500'],
        ]);

        $result = $cart->add(
            (int) $data['product_id'],
            isset($data['variant_id']) ? (int) $data['variant_id'] : null,
            (int) ($data['quantity'] ?? 1),
            $data['customization_notes'] ?? null,
        );

        if (! $result['ok']) {
            return back()->with('error', $result['message']);
        }

        return redirect()->route('public-shop.cart.show')->with('success', $result['message']);
    }

    public function update(Request $request, string $lineKey, PublicShopCartService $cart): RedirectResponse
    {
        $data = $request->validate([
            'quantity' => ['required', 'integer', 'min:1', 'max:99'],
        ]);

        $cart->updateQuantity($lineKey, (int) $data['quantity']);

        return back()->with('success', 'Quantidade atualizada.');
    }

    public function remove(string $lineKey, PublicShopCartService $cart): RedirectResponse
    {
        $cart->remove($lineKey);

        return back()->with('success', 'Item removido.');
    }
}