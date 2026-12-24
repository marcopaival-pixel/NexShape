<?php

namespace Tests\Feature;

use Illuminate\Support\Facades\Config;
use Tests\TestCase;

class FinanceHubApiTest extends TestCase
{
    private const TOKEN = 'finance-hub-test-token';

    protected function setUp(): void
    {
        parent::setUp();
        Config::set('services.finance_hub.read_token', self::TOKEN);
    }

    public function test_capabilities_requires_bearer_token(): void
    {
        $this->getJson('/api/v1/finance/capabilities')
            ->assertUnauthorized()
            ->assertJson(['error' => 'unauthorized']);
    }

    public function test_capabilities_returns_metadata(): void
    {
        $this->withToken(self::TOKEN)
            ->getJson('/api/v1/finance/capabilities')
            ->assertOk()
            ->assertJsonPath('schema_version', '1.0')
            ->assertJsonPath('resources.0.name', 'payments');
    }

    public function test_payments_requires_bearer_token(): void
    {
        $this->getJson('/api/v1/finance/payments')->assertUnauthorized();
    }

    public function test_finance_routes_reject_mutating_methods(): void
    {
        // Rotas registradas apenas como GET; Laravel retorna 405 (read-only por contrato de rota).
        $this->withToken(self::TOKEN)
            ->postJson('/api/v1/finance/payments', [])
            ->assertStatus(405);
    }
}