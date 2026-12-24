@extends('layouts.app')

@section('title', 'Carrinho — Loja')

@section('content')
<div class="max-w-5xl mx-auto px-6 py-12">
    <h1 class="text-3xl font-black text-white mb-8">Seu carrinho</h1>

    @foreach($errors as $err)
        <p class="text-red-400 text-sm mb-2">{{ $err }}</p>
    @endforeach

    @if(empty($lines))
        <div class="border border-dashed border-zinc-800 rounded-2xl p-12 text-center text-zinc-500">
            Carrinho vazio. <a href="{{ route('public-shop.index') }}" class="text-emerald-400">Explorar produtos</a>
        </div>
    @else
        <div class="space-y-4">
            @foreach($lines as $line)
                <div class="flex flex-col sm:flex-row sm:items-center gap-4 p-5 bg-zinc-900/50 border border-zinc-800 rounded-2xl">
                    <div class="flex-1">
                        <p class="text-white font-bold">{{ $line['product']->name }}</p>
                        @if($line['variant'])
                            <p class="text-xs text-zinc-500">{{ $line['variant']->label }}</p>
                        @endif
                        <p class="text-emerald-400 text-sm mt-1">R$ {{ number_format($line['unit_price'], 2, ',', '.') }} × {{ $line['quantity'] }}</p>
                    </div>
                    <form method="post" action="{{ route('public-shop.cart.update', $line['line_key']) }}" class="flex items-center gap-2">
                        @csrf
                        @method('PATCH')
                        <input type="number" name="quantity" value="{{ $line['quantity'] }}" min="1" max="99" class="w-20 bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-1 text-white text-sm">
                        <button type="submit" class="text-[10px] font-black uppercase text-zinc-400">Atualizar</button>
                    </form>
                    <form method="post" action="{{ route('public-shop.cart.remove', $line['line_key']) }}">
                        @csrf
                        @method('DELETE')
                        <button type="submit" class="text-[10px] font-black uppercase text-red-400">Remover</button>
                    </form>
                </div>
            @endforeach
        </div>

        <div class="mt-10 flex flex-col sm:flex-row sm:items-center justify-between gap-6 border-t border-zinc-800 pt-8">
            <p class="text-xl text-white font-black">Subtotal: <span class="text-emerald-400">R$ {{ number_format($subtotal, 2, ',', '.') }}</span></p>
            @if(empty($errors))
                <a href="{{ route('public-shop.checkout.show') }}" class="px-8 py-4 bg-emerald-500 text-zinc-950 font-black text-[10px] uppercase tracking-widest rounded-xl text-center">Ir para checkout</a>
            @endif
        </div>
    @endif
</div>
@endsection