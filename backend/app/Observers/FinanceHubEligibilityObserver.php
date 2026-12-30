<?php

namespace App\Observers;

use App\Models\Payment;
use App\Models\PaymentWebhookLog;
use App\Services\FinanceHub\FinanceHubEligibilityService;

class FinanceHubEligibilityObserver
{
    public function __construct(
        private readonly FinanceHubEligibilityService $eligibility,
    ) {}

    public function saving(Payment|PaymentWebhookLog $model): void
    {
        if ($model instanceof Payment) {
            $this->eligibility->refreshPayment($model);

            return;
        }

        $this->eligibility->refreshWebhookLog($model);
    }
}