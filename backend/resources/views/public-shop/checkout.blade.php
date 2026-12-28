@extends('layouts.app')

@section('title', 'Checkout — Loja')

@section('content')
<div class="max-w-5xl mx-auto px-6 py-12">
    <h1 class="text-3xl font-black text-white mb-2">Checkout</h1>
    <p class="text-zinc-500 text-sm mb-8">Frete e total antes do pagamento. Não é necessário login.</p>

    @if(session('error'))
        <div class="mb-6 p-4 rounded-xl bg-red-500/10 border border-red-500/30 text-red-300 text-sm">{{ session('error') }}</div>
    @endif

    <form method="post" action="{{ route('public-shop.checkout.process') }}" class="grid lg:grid-cols-5 gap-10" id="checkoutForm">
        @csrf
        <input type="hidden" name="idempotency_key" value="{{ old('idempotency_key', (string) \Illuminate\Support\Str::uuid()) }}">

        <div class="lg:col-span-3 space-y-4">
            <input name="name" value="{{ old('name', auth()->user()?->name) }}" required placeholder="Nome completo" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            <input type="email" name="email" value="{{ old('email', auth()->user()?->email) }}" required placeholder="E-mail" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @if($requirePhone)
                <input name="phone" value="{{ old('phone') }}" required placeholder="Telefone" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @else
                <input name="phone" value="{{ old('phone') }}" placeholder="Telefone (opcional)" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @endif
            @if($requireCpf)
                <input name="document" value="{{ old('document') }}" required placeholder="CPF" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            @endif
            <input name="cep" id="cep" value="{{ old('cep') }}" required placeholder="CEP" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            <input name="street" value="{{ old('street') }}" required placeholder="Endereço" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            <div class="grid grid-cols-2 gap-4">
                <input name="number" value="{{ old('number') }}" required placeholder="Número" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
                <input name="complement" value="{{ old('complement') }}" placeholder="Complemento" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            </div>
            <input name="district" value="{{ old('district') }}" required placeholder="Bairro" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
            <div class="grid grid-cols-3 gap-4">
                <input name="city" value="{{ old('city') }}" required placeholder="Cidade" class="col-span-2 bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">
                <input name="state" value="{{ old('state') }}" required maxlength="2" placeholder="UF" class="bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white uppercase">
            </div>
        </div>

        <div class="lg:col-span-2 bg-zinc-900/50 border border-zinc-800 rounded-2xl p-6 space-y-4 h-fit">
            <h2 class="text-white font-bold">Resumo</h2>
            @foreach($lines as $line)
                <p class="text-sm text-zinc-400">{{ $line['quantity'] }}× {{ $line['product']->name }}</p>
            @endforeach
            <p class="text-white">Subtotal: R$ {{ number_format($subtotal, 2, ',', '.') }}</p>

            <label class="text-xs font-black text-zinc-500 uppercase tracking-widest">Frete</label>
            <select name="shipping_method_id" id="shippingMethod" required class="w-full bg-zinc-950 border border-zinc-800 rounded-xl px-3 py-2 text-white text-sm">
                <option value="">Informe o CEP para calcular</option>
            </select>
            <p id="shippingError" class="text-red-400 text-xs hidden"></p>
            <p class="text-lg font-black text-white">Total: <span id="orderTotal">R$ {{ number_format($subtotal, 2, ',', '.') }}</span></p>
            <button type="submit" class="w-full py-4 bg-emerald-500 text-zinc-950 font-black text-[10px] uppercase tracking-widest rounded-xl">Pagar com Mercado Pago</button>
        </div>
    </form>
</div>
@endsection

@push('scripts')
<script>
document.addEventListener('DOMContentLoaded', () => {
    const cep = document.getElementById('cep');
    const select = document.getElementById('shippingMethod');
    const totalEl = document.getElementById('orderTotal');
    const errEl = document.getElementById('shippingError');
    const subtotal = {{ json_encode($subtotal) }};
    const quoteUrl = @json(route('public-shop.checkout.shipping'));
    const token = @json(csrf_token());

    async function quote() {
        errEl.classList.add('hidden');
        select.innerHTML = '<option value="">Carregando...</option>';
        const res = await fetch(quoteUrl, {
            method: 'POST',
            headers: { 'X-CSRF-TOKEN': token, 'Accept': 'application/json', 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams({ cep: cep.value, _token: token })
        });
        const data = await res.json();
        select.innerHTML = '';
        if (!data.ok) {
            errEl.textContent = data.message || 'Frete indisponível';
            errEl.classList.remove('hidden');
            select.innerHTML = '<option value="">Sem modalidade</option>';
            updateTotal(0);
            return;
        }
        data.methods.forEach(m => {
            const opt = document.createElement('option');
            opt.value = m.id;
            opt.textContent = `${m.name} — R$ ${m.price.toFixed(2).replace('.', ',')} (${m.estimated_days_min}-${m.estimated_days_max} dias)`;
            opt.dataset.price = m.price;
            select.appendChild(opt);
        });
        updateTotal(parseFloat(select.options[0]?.dataset.price || 0));
    }

    function updateTotal(shipping) {
        const t = subtotal + shipping;
        totalEl.textContent = 'R$ ' + t.toFixed(2).replace('.', ',');
    }

    cep?.addEventListener('blur', quote);
    select?.addEventListener('change', () => updateTotal(parseFloat(select.selectedOptions[0]?.dataset.price || 0)));
});
</script>
@endpush