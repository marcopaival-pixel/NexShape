<?php

namespace Database\Seeders;

use App\Models\AdminSetting;
use App\Models\PaymentWebhookLog;
use App\Models\User;
use App\Support\Seeding\SeederEnvironment;
use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;

/**
 * Dados fictícios para inspeção de webhooks e painel — apenas local/staging.
 */
class TestEnvironmentSeeder extends Seeder
{
    use GuardsSeederEnvironment;

    private const SYNTHETIC_PREFIX = 'synthetic_test_';

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $password = SeederEnvironment::syntheticUserPassword('TEST_SEED_USER_PASSWORD');

        $user = User::query()->where('email', 'teste@nexshape.com.br')->first();
        if ($user) {
            $user->fill([
                'name' => 'Usuário Beta Tester',
                'is_admin' => true,
                'status' => 'active',
            ]);
            $user->save();
        } else {
            $user = User::create([
                'name' => 'Usuário Beta Tester',
                'email' => 'teste@nexshape.com.br',
                'is_admin' => true,
                'status' => 'active',
                'email_verified_at' => now(),
                'registration_approval_status' => 'approved',
            ]);
            $user->setPlainPassword($password, SeederEnvironment::appEnv() !== 'local');
        }

        $this->seedSyntheticWebhookLog('mercadopago', 'payment.created', 'mp_778899', [
            'action' => 'payment.created',
            'synthetic' => true,
            'finance_hub_eligible' => false,
            'data' => ['id' => '778899'],
        ]);

        $this->seedSyntheticWebhookLog('asaas', 'PAYMENT_RECEIVED', 'pay_554433', [
            'event' => 'PAYMENT_RECEIVED',
            'synthetic' => true,
            'finance_hub_eligible' => false,
            'payment' => [
                'id' => 'pay_554433',
                'customer' => 'cus_001',
                'value' => 149.90,
            ],
        ]);

        $this->seedSyntheticWebhookLog('stripe', 'checkout.session.completed', 'cs_test_9988', [
            'error' => 'Malformed JSON simulation',
            'synthetic' => true,
            'finance_hub_eligible' => false,
        ], statusCode: 500, statusMessage: 'Internal Server Error', errorMessage: 'Syntax error: unexpected token { in JSON at position 45');

        AdminSetting::set('password_min_length', '8');
        AdminSetting::set('password_require_uppercase', 'true');
        AdminSetting::set('password_require_numeric', 'true');
        AdminSetting::set('password_require_special', 'true');
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    private function seedSyntheticWebhookLog(
        string $gateway,
        string $eventType,
        string $externalSuffix,
        array $payload,
        int $statusCode = 200,
        string $statusMessage = 'OK',
        ?string $errorMessage = null,
    ): void {
        $externalId = self::SYNTHETIC_PREFIX.$externalSuffix;

        PaymentWebhookLog::query()->updateOrCreate(
            [
                'gateway' => $gateway,
                'external_id' => $externalId,
            ],
            [
                'event_type' => $eventType,
                'is_synthetic' => true,
                'finance_hub_eligible' => false,
                'payload' => $payload,
                'headers' => [
                    'x-nexshape-synthetic' => '1',
                    'x-finance-hub-skip' => '1',
                ],
                'status_code' => $statusCode,
                'status_message' => $statusMessage,
                'processing_time' => 0.05,
                'error' => $errorMessage,
                'ip_address' => '127.0.0.1',
            ]
        );
    }
}