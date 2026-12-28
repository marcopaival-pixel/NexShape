@component('mail::message')
# Pedido {{ $order->order_number }}

Recebemos seu pedido na **NexShape Loja**.

**Total:** R$ {{ number_format((float) $order->total, 2, ',', '.') }}

Acompanhe pagamento e entrega pelo link abaixo (não exige login):

@component('mail::button', ['url' => $trackingUrl])
Acompanhar pedido
@endcomponent

Obrigado,<br>
{{ config('app.name') }}
@endcomponent
