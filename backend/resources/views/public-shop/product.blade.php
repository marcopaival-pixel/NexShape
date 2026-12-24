@extends('layouts.app')

@section('title', $product->name.' — Loja')

@section('content')
@php
    $hasVariants = $product->activeVariants->isNotEmpty();
    $trackStock = $product->track_stock;
    $canBuySimple = !$hasVariants && $product->isPurchasable(null, 1);
@endphp
<div class="max-w-6xl mx-auto px-6 py-12">
    <a href="{{ route('public-shop.index') }}" class="text-xs text-zinc-500 hover:text-white uppercase tracking-widest font-bold">← Voltar à loja</a>

    <div class="grid lg:grid-cols-2 gap-12 mt-8">
        <div class="bg-zinc-900 border border-zinc-800 rounded-3xl overflow-hidden aspect-square flex items-center justify-center">
            @if($product->image_url)
                <img src="{{ $product->image_url }}" alt="{{ $product->name }}" class="w-full h-full object-cover">
            @else
                <i data-lucide="package" class="w-24 h-24 text-zinc-700"></i>
            @endif
        </div>
        <div>
            <p class="text-[10px] font-black text-emerald-500 uppercase tracking-[0.3em]">{{ \App\Models\ShopProduct::CATEGORY_LABELS[$product->category] ?? $product->category }}</p>
            <h1 class="text-4xl font-black text-white mt-2">{{ $product->name }}</h1>
            <p class="text-3xl font-black text-emerald-400 mt-6" id="productPrice">R$ {{ number_format((float) $product->price, 2, ',', '.') }}</p>
            <p id="availabilityText" class="text-sm mt-2 text-zinc-400">
                @if($hasVariants)
                    Selecione uma variação.
                @elseif($canBuySimple)
                    Disponível
                @else
                    Indisponível
                @endif
            </p>

            <p class="text-sm text-zinc-400 mt-6 leading-relaxed whitespace-pre-line">{{ $product->description }}</p>

            @if($product->is_made_to_order)
                <p class="mt-4 text-amber-400 text-sm font-semibold">Produto sob encomenda.</p>
            @endif

            @if($product->customization_hint)
                <p class="mt-4 text-xs text-zinc-500 italic">{{ $product->customization_hint }}</p>
            @endif

            @if($hasVariants || $canBuySimple)
            <form action="{{ route('public-shop.cart.add') }}" method="post" class="mt-10 space-y-4" id="addToCartForm">
                @csrf
                <input type="hidden" name="product_id" value="{{ $product->id }}">

                @if($hasVariants)
                    <label class="block text-xs font-black text-zinc-500 uppercase tracking-widest">Variação *</label>
                    <select name="variant_id" id="variantSelect" required class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white text-sm">
                        <option value="">Selecione tamanho / cor</option>
                        @foreach($product->activeVariants as $variant)
                            @php
                                $unit = $variant->resolveUnitPrice($product);
                                $avail = $variant->availableStock();
                                $ok = $variant->isPurchasable($product, 1);
                            @endphp
                            <option value="{{ $variant->id }}"
                                @disabled(!$ok)
                                data-price="{{ $unit }}"
                                data-stock="{{ $avail }}"
                                data-purchasable="{{ $ok ? '1' : '0' }}"
                                data-track="{{ $trackStock ? '1' : '0' }}">
                                {{ $variant->label }}
                                @if($variant->sku) ({{ $variant->sku }}) @endif
                                — R$ {{ number_format($unit, 2, ',', '.') }}
                                @if($trackStock && !$ok) — esgotado @elseif($trackStock) — {{ $avail }} em estoque @endif
                            </option>
                        @endforeach
                    </select>
                @endif

                @if($product->customization_hint)
                    <textarea name="customization_notes" rows="3" class="w-full bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white text-sm" maxlength="500" placeholder="Personalização"></textarea>
                @endif

                <input type="number" name="quantity" id="qtyInput" value="1" min="1" max="99" class="w-28 bg-zinc-900 border border-zinc-800 rounded-xl px-4 py-3 text-white">

                <button type="submit" id="addBtn" class="w-full sm:w-auto px-8 py-4 bg-emerald-500 hover:bg-emerald-400 text-zinc-950 font-black text-[10px] uppercase tracking-widest rounded-xl disabled:opacity-40 disabled:cursor-not-allowed" @if($hasVariants) disabled @endif>
                    Adicionar ao carrinho
                </button>
            </form>
            @else
                <p class="text-red-400 text-sm mt-10">Produto indisponível no momento.</p>
            @endif
        </div>
    </div>
</div>
@endsection

@push('scripts')
<script>
document.addEventListener('DOMContentLoaded', () => {
    const select = document.getElementById('variantSelect');
    const priceEl = document.getElementById('productPrice');
    const availEl = document.getElementById('availabilityText');
    const btn = document.getElementById('addBtn');
    const qtyInput = document.getElementById('qtyInput');
    const basePrice = {{ json_encode((float) $product->price) }};

    function formatBrl(v) {
        return 'R$ ' + v.toFixed(2).replace('.', ',');
    }

    function refresh() {
        if (!select) return;
        const opt = select.selectedOptions[0];
        if (!opt || !opt.value) {
            priceEl.textContent = formatBrl(basePrice);
            availEl.textContent = 'Selecione uma variação.';
            btn.disabled = true;
            return;
        }
        const price = parseFloat(opt.dataset.price || basePrice);
        const stock = parseInt(opt.dataset.stock || '0', 10);
        const purchasable = opt.dataset.purchasable === '1';
        const track = opt.dataset.track === '1';
        priceEl.textContent = formatBrl(price);
        if (!purchasable) {
            availEl.textContent = 'Esgotado.';
            availEl.className = 'text-sm mt-2 text-red-400';
            btn.disabled = true;
        } else if (track) {
            availEl.textContent = stock + ' unidade(s) disponível(is).';
            availEl.className = 'text-sm mt-2 text-emerald-400';
            btn.disabled = false;
            qtyInput.max = Math.min(99, stock);
        } else {
            availEl.textContent = 'Disponível';
            availEl.className = 'text-sm mt-2 text-emerald-400';
            btn.disabled = false;
        }
    }

    select?.addEventListener('change', refresh);
});
</script>
@endpush