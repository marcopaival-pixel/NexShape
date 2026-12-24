@extends('layouts.admin')

@section('content')
<div class="p-8 max-w-4xl space-y-10">
    <div>
        <h1 class="text-2xl font-black text-white">{{ $product->name }}</h1>
        <p class="text-zinc-500 text-sm">Slug: {{ $product->slug }} · ID #{{ $product->id }}</p>
    </div>

    @if(session('success'))<p class="text-emerald-400">{{ session('success') }}</p>@endif
    @if(session('error'))<p class="text-red-400">{{ session('error') }}</p>@endif

    <form method="post" action="{{ route('admin.shop.products.update', ['shopProduct' => $product->id]) }}" class="space-y-4 border border-zinc-800 rounded-2xl p-6">
        @csrf
        @method('PUT')
        <h2 class="text-white font-bold">Dados do produto</h2>
        <select name="category" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @foreach($categories as $slug)
                <option value="{{ $slug }}" @selected($product->category === $slug)>{{ $categoryLabels[$slug] ?? $slug }}</option>
            @endforeach
        </select>
        <input name="name" value="{{ old('name', $product->name) }}" required class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
        <input name="slug" value="{{ old('slug', $product->slug) }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
        <textarea name="description" rows="4" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">{{ old('description', $product->description) }}</textarea>
        <input name="price" type="number" step="0.01" value="{{ old('price', $product->price) }}" required class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
        <input name="image_url" value="{{ old('image_url', $product->image_url) }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" placeholder="URL imagem">
        <input name="stock_quantity" type="number" min="0" value="{{ old('stock_quantity', $product->stock_quantity) }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" placeholder="Estoque produto (sem variações)">
        <textarea name="customization_hint" rows="2" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">{{ old('customization_hint', $product->customization_hint) }}</textarea>
        <div class="flex flex-wrap gap-6 text-white text-sm">
            <label class="flex items-center gap-2"><input type="checkbox" name="is_public" value="1" @checked($product->is_public)> Vitrine /loja</label>
            <label class="flex items-center gap-2"><input type="checkbox" name="is_active" value="1" @checked($product->is_active)> Ativo</label>
            <label class="flex items-center gap-2"><input type="checkbox" name="track_stock" value="1" @checked($product->track_stock)> Controlar estoque</label>
            <label class="flex items-center gap-2"><input type="checkbox" name="is_made_to_order" value="1" @checked($product->is_made_to_order)> Sob encomenda</label>
        </div>
        <div class="grid grid-cols-2 gap-4">
            <input name="production_days_min" type="number" value="{{ $product->production_days_min }}" placeholder="Prazo min" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            <input name="production_days_max" type="number" value="{{ $product->production_days_max }}" placeholder="Prazo max" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
        </div>
        <button class="px-6 py-3 bg-emerald-500 text-zinc-950 font-black text-xs uppercase rounded-xl">Salvar produto</button>
    </form>

    <section class="border border-zinc-800 rounded-2xl p-6">
        <h2 class="text-white font-bold mb-4">Variações (tamanho / cor)</h2>
        @if($product->variants->isEmpty())
            <p class="text-zinc-500 text-sm mb-4">Nenhuma variação — estoque e preço usam o produto base.</p>
        @else
            <div class="space-y-4 mb-8">
                @foreach($product->variants as $variant)
                    <form method="post" action="{{ route('admin.shop.variants.update', $variant) }}" class="grid md:grid-cols-6 gap-2 items-end border border-zinc-900 rounded-xl p-4">
                        @csrf
                        @method('PUT')
                        <input name="sku" value="{{ $variant->sku }}" placeholder="SKU" class="bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
                        <input name="size" value="{{ $variant->size }}" placeholder="Tam." class="bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
                        <input name="color" value="{{ $variant->color }}" placeholder="Cor" class="bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
                        <input name="unit_price" type="number" step="0.01" value="{{ $variant->unit_price }}" placeholder="Preço (opc.)" class="bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
                        <input name="stock_quantity" type="number" min="0" value="{{ $variant->stock_quantity }}" required class="bg-zinc-950 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
                        <div class="flex gap-2">
                            <label class="text-xs text-zinc-400 flex items-center gap-1"><input type="checkbox" name="is_active" value="1" @checked($variant->is_active)> Ativa</label>
                            <button class="text-blue-400 text-xs font-bold">Salvar</button>
                        </div>
                        <p class="md:col-span-6 text-[10px] text-zinc-600">
                            {{ $variant->label }} · disponível: {{ $variant->availableStock() }} · reservado: {{ $variant->stock_reserved }}
                        </p>
                    </form>
                    <form method="post" action="{{ route('admin.shop.variants.toggle', $variant) }}" class="inline">
                        @csrf
                        <button type="submit" class="text-xs text-amber-400 mb-4">{{ $variant->is_active ? 'Desativar' : 'Reativar' }} variação</button>
                    </form>
                @endforeach
            </div>
        @endif

        <h3 class="text-zinc-400 text-sm font-bold mb-2">Nova variação</h3>
        <form method="post" action="{{ route('admin.shop.variants.store', ['shopProduct' => $product->id]) }}" class="grid md:grid-cols-6 gap-2">
            @csrf
            <input name="sku" placeholder="SKU" class="bg-zinc-900 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
            <input name="size" placeholder="Tamanho" class="bg-zinc-900 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
            <input name="color" placeholder="Cor" class="bg-zinc-900 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
            <input name="unit_price" type="number" step="0.01" placeholder="Preço fixo" class="bg-zinc-900 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
            <input name="stock_quantity" type="number" min="0" value="0" required class="bg-zinc-900 border border-zinc-800 rounded-lg px-2 py-2 text-white text-sm">
            <button class="bg-blue-600 text-white rounded-lg text-xs font-bold py-2">Adicionar</button>
        </form>
    </section>
</div>
@endsection