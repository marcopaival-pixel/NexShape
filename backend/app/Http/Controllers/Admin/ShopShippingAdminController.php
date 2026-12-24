<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\ShopShippingMethod;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\View\View;

class ShopShippingAdminController extends Controller
{
    public function index(): View
    {
        $methods = ShopShippingMethod::query()->orderBy('sort_order')->orderBy('name')->get();

        return view('admin.shop.shipping.index', compact('methods'));
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $this->validated($request);
        ShopShippingMethod::query()->create($data);

        return back()->with('success', 'Modalidade de frete criada.');
    }

    public function update(Request $request, ShopShippingMethod $shopShippingMethod): RedirectResponse
    {
        $shopShippingMethod->update($this->validated($request));

        return back()->with('success', 'Modalidade atualizada.');
    }

    /**
     * @return array<string, mixed>
     */
    private function validated(Request $request): array
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'max:120'],
            'price' => ['required', 'numeric', 'min:0'],
            'estimated_days_min' => ['required', 'integer', 'min:1'],
            'estimated_days_max' => ['required', 'integer', 'min:1'],
            'cep_prefixes' => ['nullable', 'string'],
            'is_active' => ['sometimes', 'boolean'],
            'sort_order' => ['nullable', 'integer', 'min:0'],
        ]);

        $prefixes = [];
        if (! empty($data['cep_prefixes'])) {
            foreach (preg_split('/[\s,;]+/', (string) $data['cep_prefixes']) as $part) {
                $digits = preg_replace('/\D/', '', $part);
                if ($digits !== null && strlen($digits) === 5) {
                    $prefixes[] = $digits;
                }
            }
        }

        return [
            'name' => $data['name'],
            'price' => $data['price'],
            'estimated_days_min' => $data['estimated_days_min'],
            'estimated_days_max' => $data['estimated_days_max'],
            'cep_prefixes' => $prefixes === [] ? null : array_values(array_unique($prefixes)),
            'is_active' => $request->boolean('is_active', true),
            'sort_order' => (int) ($data['sort_order'] ?? 0),
            'academy_company_id' => config('projeto.shop_public_company_id'),
        ];
    }
}