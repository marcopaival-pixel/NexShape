@extends('layouts.app')

@section('title', 'Pedido '.$order->order_number)

@section('content')
<div class="max-w-3xl mx-auto px-6 py-12">
    <p class="text-[10px] font-black text-emerald-500 uppercase tracking-[0.3em]">Acompanhamento</p>
    <h1 class="text-3xl font-black text-white mt-2">Pedido {{ $order->order_number }}</h1>
    <p class="text-zinc-400 mt-2">{{ $order->statusLabel() }}</p>
    @if($order->payment_status)
        <p class="text-zinc-500 text-sm">Pagamento: {{ $order->payment_status }}</p>
    @endif

    @if(request('mp') === 'success')
        <div class="mt-6 p-4 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-emerald-300 text-sm">Obrigado! Assim que o Mercado Pago confirmar, atualizaremos o status aqui.</div>
    @endif

    <div class="mt-10 space-y-3 text-sm text-zinc-300">
        @foreach($order->items as $item)
            <p>{{ $item->quantity }}× {{ $item->product_name }} @if($item->variant_label)({{ $item->variant_label }})@endif — R$ {{ number_format((float)$item->line_total, 2, ',', '.') }}</p>
        @endforeach
        <p class="pt-4 border-t border-zinc-800">Frete: R$ {{ number_format((float)$order->shipping_price, 2, ',', '.') }}</p>
        <p class="font-black text-white text-lg">Total: R$ {{ number_format((float)$order->total, 2, ',', '.') }}</p>
    </div>

    @if($order->tracking_code)
        <p class="mt-8 text-emerald-400 font-semibold">Rastreio: {{ $order->tracking_code }}</p>
    @endif

    <p class="mt-12 text-xs text-zinc-600">Guarde este link para acompanhar sem fazer login.</p>
</div>
@endsection