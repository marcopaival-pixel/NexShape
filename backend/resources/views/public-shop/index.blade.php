@extends('layouts.app')

@section('title', 'Loja NexShape')

@section('content')
<div class="max-w-7xl mx-auto px-6 py-12">
    <div class="flex flex-col lg:flex-row lg:items-end justify-between gap-8 mb-12">
        <div>
            <p class="text-[10px] font-black text-emerald-500 uppercase tracking-[0.3em] mb-3">Produtos físicos</p>
            <h1 class="text-4xl font-black text-white tracking-tight">Loja NexShape</h1>
            <p class="text-zinc-500 mt-3 max-w-xl text-sm">Compre sem criar conta. Pagamento seguro via Mercado Pago.</p>
        </div>
        <form method="get" action="{{ route('public-shop.index') }}" class="flex flex-col sm:flex-row gap-3 w-full lg:w-auto">
            <input type="search" name="q" value="{{ $search }}" placeholder="Buscar produto..." class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-sm text-white min-w-[220px]">
            <select name="category" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-sm text-white">
                <option value="">Todas categorias</option>
                @foreach($categories as $slug)
                    <option value="{{ $slug }}" @selected($category === $slug)>{{ $categoryLabels[$slug] ?? $slug }}</option>
                @endforeach
            </select>
            <button type="submit" class="px-6 py-3 bg-emerald-500 text-zinc-950 text-[10px] font-black uppercase tracking-widest rounded-xl">Filtrar</button>
        </form>
    </div>

    @if(session('success'))
        <div class="mb-6 p-4 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-emerald-400 text-sm">{{ session('success') }}</div>
    @endif
    @if(session('error'))
        <div class="mb-6 p-4 rounded-xl bg-red-500/10 border border-red-500/30 text-red-300 text-sm">{{ session('error') }}</div>
    @endif

    @if($products->isEmpty())
        <div class="text-center py-24 border border-dashed border-zinc-800 rounded-3xl">
            <p class="text-zinc-400 font-semibold">Nenhum produto publicado na vitrine.</p>
            <p class="text-zinc-600 text-sm mt-2">Tente outra busca ou volte em breve.</p>
        </div>
    @else
        <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-8">
            @foreach($products as $product)
                <article class="group bg-zinc-900/40 border border-zinc-800 rounded-2xl overflow-hidden flex flex-col">
                    <a href="{{ route('public-shop.product.show', $product) }}" class="aspect-square bg-zinc-950 flex items-center justify-center overflow-hidden">
                        @if($product->image_url)
                            <img src="{{ $product->image_url }}" alt="{{ $product->name }}" class="w-full h-full object-cover group-hover:scale-105 transition-transform duration-500">
                        @else
                            <i data-lucide="package" class="w-16 h-16 text-zinc-700"></i>
                        @endif
                    </a>
                    <div class="p-5 flex flex-col flex-1 gap-3">
                        <p class="text-[9px] font-black text-zinc-500 uppercase tracking-widest">{{ $categoryLabels[$product->category] ?? $product->category }}</p>
                        <h2 class="text-white font-bold leading-tight"><a href="{{ route('public-shop.product.show', $product) }}">{{ $product->name }}</a></h2>
                        <p class="text-emerald-400 font-black text-lg">R$ {{ number_format((float) $product->price, 2, ',', '.') }}</p>
                        <p class="text-xs text-zinc-500">
                            @if($product->is_made_to_order)
                                Sob encomenda
                            @elseif($product->track_stock && $product->availableStock() < 1)
                                Indisponível
                            @else
                                Disponível
                            @endif
                        </p>
                        <a href="{{ route('public-shop.product.show', $product) }}" class="mt-auto text-center py-3 rounded-xl border border-zinc-700 text-[10px] font-black uppercase tracking-widest text-zinc-300 hover:border-emerald-500 hover:text-emerald-400 transition-colors">Ver detalhes</a>
                    </div>
                </article>
            @endforeach
        </div>
        <div class="mt-12">{{ $products->links() }}</div>
    @endif
</div>
@endsection