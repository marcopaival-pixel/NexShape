<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\ShopOrder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\View\View;

class ShopOrderAdminController extends Controller
{
    public function index(Request $request): View
    {
        $query = ShopOrder::query()->latest();

        if ($request->filled('q')) {
            $term = '%'.$request->string('q').'%';
            $query->where(function ($inner) use ($term) {
                $inner->where('order_number', 'like', $term)
                    ->orWhere('guest_email', 'like', $term)
                    ->orWhere('guest_name', 'like', $term);
            });
        }

        if ($request->filled('guest_only')) {
            $query->whereNull('user_id');
        }

        $orders = $query->paginate(25)->withQueryString();

        return view('admin.shop.orders.index', compact('orders'));
    }

    public function show(ShopOrder $shopOrder): View
    {
        $shopOrder->load('items');

        return view('admin.shop.orders.show', ['order' => $shopOrder]);
    }

    public function update(Request $request, ShopOrder $shopOrder): RedirectResponse
    {
        $data = $request->validate([
            'status' => ['required', 'string'],
            'tracking_code' => ['nullable', 'string', 'max:64'],
        ]);

        $allowed = [
            ShopOrder::STATUS_PREPARING,
            ShopOrder::STATUS_SHIPPED,
            ShopOrder::STATUS_DELIVERED,
            ShopOrder::STATUS_CANCELLED,
        ];

        if (! in_array($data['status'], $allowed, true) && $data['status'] !== $shopOrder->status) {
            return back()->with('error', 'Transição de status não permitida nesta tela.');
        }

        $shopOrder->update([
            'status' => $data['status'],
            'tracking_code' => $data['tracking_code'] ?? null,
        ]);

        return back()->with('success', 'Pedido atualizado.');
    }
}