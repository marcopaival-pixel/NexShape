<?php

namespace App\Mail;

use App\Models\ShopOrder;
use App\Services\MercadoPagoService;
use Illuminate\Bus\Queueable;
use Illuminate\Mail\Mailable;
use Illuminate\Mail\Mailables\Content;
use Illuminate\Mail\Mailables\Envelope;
use Illuminate\Queue\SerializesModels;

class ShopOrderConfirmationMail extends Mailable
{
    use Queueable, SerializesModels;

    public string $trackingUrl;

    public function __construct(public ShopOrder $order)
    {
        $mp = app(MercadoPagoService::class);
        $this->trackingUrl = $mp->absoluteUrl('loja/pedido/'.$order->tracking_token);
    }

    public function envelope(): Envelope
    {
        return new Envelope(
            subject: 'Pedido '.$this->order->order_number.' — NexShape Loja',
        );
    }

    public function content(): Content
    {
        return new Content(
            markdown: 'emails.shop-order-confirmation',
            with: [
                'order' => $this->order,
                'trackingUrl' => $this->trackingUrl,
            ],
        );
    }
}