@extends('layouts.admin')

@section('content')
<div class="p-8 max-w-3xl">
    <h1 class="text-2xl font-black text-white">{{ $order->order_number }}</h1>
    <p class="text-zinc-500">{{ $order->guest_name }} — {{ $order->guest_email }}</p>
    <ul class="mt-6 text-sm text-zinc-300 space-y-1">
        @foreach($order->items as $item)
            <li>{{ $item->quantity }}× {{ $item->product_name }}</li>
        @endforeach
    </ul>
    <form method="post" action="{{ route('admin.shop.orders.update', $order) }}" class="mt-8 space-y-4">
        @csrf
        @method('PUT')
        <select name="status" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @foreach(['paid','preparing','shipped','delivered','cancelled'] as $st)
                <option value="{{ $st }}" @selected($order->status === $st)>{{ $st }}</option>
            @endforeach
        </select>
        <input name="tracking_code" value="{{ $order->tracking_code }}" placeholder="Código de rastreio" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
        <button class="px-6 py-3 bg-blue-600 text-white rounded-xl text-xs font-black uppercase">Atualizar entrega</button>
    </form>
</div>
@endsection