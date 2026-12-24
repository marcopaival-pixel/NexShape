@extends('layouts.admin')

@section('content')
<div class="p-8 max-w-3xl">
    <h1 class="text-2xl font-black text-white mb-6">Novo produto — loja</h1>
    <form method="post" action="{{ route('admin.shop.products.store') }}" class="space-y-4">
        @csrf
        <label class="block text-xs text-zinc-500 uppercase font-black">Categoria</label>
        <select name="category" required class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @foreach($categories as $slug)
                <option value="{{ $slug }}">{{ $categoryLabels[$slug] ?? $slug }}</option>
            @endforeach
        </select>
        <input name="name" required placeholder="Nome" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" value="{{ old('name') }}">
        <input name="slug" placeholder="Slug (opcional)" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" value="{{ old('slug') }}">
        <textarea name="description" rows="4" placeholder="Descrição" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">{{ old('description') }}</textarea>
        <input name="price" type="number" step="0.01" required placeholder="Preço base (R$)" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" value="{{ old('price') }}">
        <input name="image_url" placeholder="URL da imagem" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" value="{{ old('image_url') }}">
        <input name="stock_quantity" type="number" min="0" value="{{ old('stock_quantity', 0) }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white" placeholder="Estoque (produto sem variações)">
        <label class="flex items-center gap-2 text-white text-sm"><input type="checkbox" name="is_public" value="1"> Publicar na vitrine /loja</label>
        <label class="flex items-center gap-2 text-white text-sm"><input type="checkbox" name="is_active" value="1" checked> Ativo no catálogo</label>
        <label class="flex items-center gap-2 text-white text-sm"><input type="checkbox" name="track_stock" value="1" checked> Controlar estoque</label>
        <button type="submit" class="px-6 py-3 bg-emerald-500 text-zinc-950 font-black text-xs uppercase rounded-xl">Criar produto</button>
    </form>
</div>
@endsection