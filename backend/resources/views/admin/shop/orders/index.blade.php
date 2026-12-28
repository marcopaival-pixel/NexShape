@extends('layouts.admin')

@section('content')
<div class="p-8">
    <h1 class="text-2xl font-black text-white mb-6">Pedidos da loja</h1>
    <form class="mb-4 flex gap-2">
        <input name="q" value="{{ request('q') }}" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-2 text-white" placeholder="Nº, e-mail ou nome">
        <label class="text-zinc-400 text-sm flex items-center gap-2"><input type="checkbox" name="guest_only" value="1" @checked(request('guest_only'))> Só visitantes</label>
        <button class="px-4 py-2 bg-blue-600 rounded-xl text-white text-xs">Filtrar</button>
    </form>
    <table class="w-full text-sm text-zinc-300">
        <thead><tr class="text-zinc-500 text-[10px] uppercase"><th class="text-left py-2">Pedido</th><th>Cliente</th><th>Total</th><th>Status</th><th></th></tr></thead>
        <tbody>
        @foreach($orders as $order)
            <tr class="border-t border-zinc-800">
                <td class="py-2">{{ $order->order_number }}</td>
                <td>{{ $order->guest_name }}@if($order->isGuest()) <span class="text-emerald-500 text-[10px]">visitante</span>@endif</td>
                <td>R$ {{ number_format((float)$order->total, 2, ',', '.') }}</td>
                <td>{{ $order->statusLabel() }}</td>
                <td><a href="{{ route('admin.shop.orders.show', $order) }}" class="text-blue-400">Abrir</a></td>
            </tr>
        @endforeach
        </tbody>
    </table>
    {{ $orders->links() }}
</div>
@endsection