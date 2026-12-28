@extends('layouts.admin')

@section('content')
<div class="p-8 max-w-3xl">
    <h1 class="text-2xl font-black text-white mb-6">Frete — loja pública</h1>
    @foreach($methods as $method)
        <form method="post" action="{{ route('admin.shop.shipping.update', $method) }}" class="mb-6 p-4 border border-zinc-800 rounded-xl space-y-2">
            @csrf
            @method('PUT')
            <input name="name" value="{{ $method->name }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
            <input name="price" type="number" step="0.01" value="{{ $method->price }}" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
            <input name="cep_prefixes" value="{{ $method->cep_prefixes ? implode(', ', $method->cep_prefixes) : '' }}" placeholder="Prefixos CEP (vazio = Brasil)" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white text-sm">
            <label class="text-white text-sm flex gap-2"><input type="checkbox" name="is_active" value="1" @checked($method->is_active)> Ativo</label>
            <button class="text-blue-400 text-xs font-bold">Salvar</button>
        </form>
    @endforeach
    <h2 class="text-white font-bold mt-10 mb-4">Nova modalidade</h2>
    <form method="post" action="{{ route('admin.shop.shipping.store') }}" class="space-y-2">
        @csrf
        <input name="name" required placeholder="Nome" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
        <input name="price" required type="number" step="0.01" placeholder="Preço" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
        <input name="estimated_days_min" type="number" value="3" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
        <input name="estimated_days_max" type="number" value="10" class="w-full bg-zinc-900 border border-zinc-800 rounded-lg px-3 py-2 text-white">
        <button class="px-4 py-2 bg-emerald-500 text-zinc-950 rounded-xl text-xs font-black uppercase">Criar</button>
    </form>
</div>
@endsection