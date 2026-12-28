@extends('layouts.admin')

@section('content')
<div class="p-8">
    <div class="flex flex-wrap items-center justify-between gap-4 mb-6">
        <h1 class="text-2xl font-black text-white">Loja pública — catálogo</h1>
        <a href="{{ route('admin.shop.products.create') }}" class="px-4 py-2 bg-emerald-500 text-zinc-950 text-xs font-black uppercase rounded-xl">Novo produto</a>
    </div>
    <form class="mb-6 flex flex-wrap gap-2">
        <input name="q" value="{{ request('q') }}" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-2 text-white" placeholder="Buscar">
        <select name="public" class="bg-zinc-900 border border-zinc-800 rounded-xl px-3 py-2 text-white text-sm">
            <option value="">Todos</option>
            <option value="1" @selected(request('public') === '1')>Publicados</option>
            <option value="0" @selected(request('public') === '0')>Não publicados</option>
        </select>
        <button class="px-4 py-2 bg-blue-600 rounded-xl text-white text-xs font-bold">Filtrar</button>
    </form>
    <table class="w-full text-sm text-zinc-300">
        <thead>
            <tr class="text-left text-zinc-500 uppercase text-[10px]">
                <th class="py-2">Produto</th>
                <th>Vitrine</th>
                <th>Variações</th>
                <th>Estoque</th>
                <th></th>
            </tr>
        </thead>
        <tbody>
        @foreach($products as $product)
            <tr class="border-t border-zinc-800">
                <td class="py-3">
                    <span class="text-white font-semibold">{{ $product->name }}</span>
                    <span class="block text-[10px] text-zinc-600">{{ $product->slug }}</span>
                </td>
                <td>
                    @if($product->is_public)
                        <span class="text-emerald-400 text-xs font-bold">Publicado</span>
                    @else
                        <span class="text-zinc-600 text-xs">Oculto</span>
                    @endif
                </td>
                <td>{{ $product->variants_count }}</td>
                <td>
                    @if($product->variants_count > 0)
                        <span class="text-zinc-500 text-xs">Por variação</span>
                    @else
                        {{ $product->track_stock ? $product->availableStock() : '—' }}
                    @endif
                </td>
                <td><a href="{{ route('admin.shop.products.edit', ['shopProduct' => $product->id]) }}" class="text-blue-400">Editar</a></td>
            </tr>
        @endforeach
        </tbody>
    </table>
    <div class="mt-6">{{ $products->links() }}</div>
</div>
@endsection