<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class PaymentWebhookLog extends Model
{
    use HasFactory;

    protected $fillable = [
        'gateway',
        'event_type',
        'external_id',
        'is_synthetic',
        'finance_hub_eligible',
        'payload',
        'headers',
        'status_code',
        'status_message',
        'processing_time',
        'error',
        'ip_address',
    ];

    protected $casts = [
        'is_synthetic' => 'boolean',
        'finance_hub_eligible' => 'boolean',
        'payload' => 'array',
        'headers' => 'array',
        'processing_time' => 'float',
    ];
}
