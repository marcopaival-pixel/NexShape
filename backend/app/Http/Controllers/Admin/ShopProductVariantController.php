<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\ShopOrderItem;
use App\Models\ShopProduct;
use App\Models\ShopProductVariant;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class ShopProductVariantController extends Controller
{
    public function store(Request $request, ShopProduct $shopProduct): RedirectResponse
    {
        $data = $this->validateVariant($request, $shopProduct);
        $label = $data['label'] ?: $this->buildLabel($data['size'], $data['color']);
        if ($label === '') {
            return back()->with('error', 'Informe um nome da variação ou tamanho/cor.');
        }

        $shopProduct->variants()->create([...$data, 'label' => $label]);

        return back()->with('success', 'Variação adicionada.');
    }

    public function update(Request $request, ShopProductVariant $shopProductVariant): RedirectResponse
    {
        $product = $shopProductVariant->product;
        if (! $product) {
            return back()->with('error', 'Produto não encontrado.');
        }

        $data = $this->validateVariant($request, $product, $shopProductVariant->id);
        $label = $data['label'] ?: $this->buildLabel($data['size'], $data['color']);
        if ($label === '') {
            return back()->with('error', 'Informe um nome da variação ou tamanho/cor.');
        }

        $shopProductVariant->update([...$data, 'label' => $label]);

        return back()->with('success', 'Variação atualizada.');
    }

    public function toggle(ShopProductVariant $shopProductVariant): RedirectResponse
    {
        $hasSales = ShopOrderItem::query()
            ->where('shop_product_variant_id', $shopProductVariant->id)
            ->exists();

        if ($shopProductVariant->is_active && $hasSales) {
            $shopProductVariant->update(['is_active' => false]);

            return back()->with('success', 'Variação desativada (histórico de vendas preservado).');
        }

        $shopProductVariant->update(['is_active' => ! $shopProductVariant->is_active]);

        return back()->with(
            'success',
            $shopProductVariant->fresh()->is_active ? 'Variação reativada.' : 'Variação desativada.'
        );
    }

    /**
     * @return array{sku: ?string, label: ?string, size: ?string, color: ?string, unit_price: ?float, price_delta: float, stock_quantity: int, sort_order: int, is_active: bool}
     */
    private function validateVariant(Request $request, ShopProduct $shopProduct, ?int $ignoreId = null): array
    {
        $validated = $request->validate([
            'sku' => ['nullable', 'string', 'max:64', Rule::unique('shop_product_variants', 'sku')->ignore($ignoreId)],
            'label' => ['nullable', 'string', 'max:120'],
            'size' => ['nullable', 'string', 'max:32'],
            'color' => ['nullable', 'string', 'max:64'],
            'unit_price' => ['nullable', 'numeric', 'min:0'],
            'price_delta' => ['nullable', 'numeric'],
            'stock_quantity' => ['required', 'integer', 'min:0'],
            'sort_order' => ['nullable', 'integer', 'min:0'],
            'is_active' => ['sometimes', 'boolean'],
        ]);

        return [
            'sku' => $validated['sku'] ?? null,
            'label' => $validated['label'] ?? null,
            'size' => $validated['size'] ?? null,
            'color' => $validated['color'] ?? null,
            'unit_price' => isset($validated['unit_price']) ? round((float) $validated['unit_price'], 2) : null,
            'price_delta' => round((float) ($validated['price_delta'] ?? 0), 2),
            'stock_quantity' => (int) $validated['stock_quantity'],
            'sort_order' => (int) ($validated['sort_order'] ?? 0),
            'is_active' => $request->boolean('is_active', true),
        ];
    }

    private function buildLabel(?string $size, ?string $color): string
    {
        return implode(' / ', array_filter([$size, $color], fn ($v) => $v !== null && $v !== ''));
    }
}