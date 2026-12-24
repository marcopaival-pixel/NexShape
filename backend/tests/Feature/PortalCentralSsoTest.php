<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

final class PortalCentralSsoTest extends TestCase
{
    private const SECRET = 'dev_suite_nexshape_fitness_secret_32ch';

    protected function setUp(): void
    {
        parent::setUp();

        Schema::dropIfExists('users');
        Schema::create('users', function (Blueprint $table) {
            $table->increments('id');
            $table->string('email')->unique();
            $table->string('password_hash')->nullable();
            $table->string('name')->nullable();
            $table->boolean('is_admin')->default(false);
            $table->string('status')->default('active');
            $table->timestamp('last_activity_at')->nullable();
            $table->timestamps();
        });

        Config::set('services.portal_central.enabled', true);
        Config::set('services.portal_central.sso_secret_key', self::SECRET);
        Config::set('services.portal_central.system_id', '');
    }

    public function test_sso_logs_in_existing_admin_by_email(): void
    {
        User::withoutEvents(function () {
            $user = new User([
                'email' => 'admin@paivatech.com',
                'name' => 'Admin',
                'status' => 'active',
                'is_admin' => true,
            ]);
            $user->password_hash = 'x';
            $user->save();
        });

        $token = $this->signJwt([
            'uid' => 'hub-1',
            'email' => 'admin@paivatech.com',
            'name' => 'Admin',
            'role' => 'admin',
            'target' => 'system-uuid',
            'exp' => time() + 120,
        ], self::SECRET);

        $response = $this->get('/auth/sso?token='.urlencode($token));

        $response->assertRedirect(route('admin.dashboard'));
        $this->assertAuthenticatedAs(User::first());
    }

    public function test_sso_rejects_when_disabled(): void
    {
        Config::set('services.portal_central.enabled', false);

        $response = $this->get('/auth/sso?token=abc');

        $response->assertRedirect(route('login'));
        $this->assertGuest();
    }

    public function test_sso_rejects_unknown_email(): void
    {
        $token = $this->signJwt([
            'uid' => 'hub-1',
            'email' => 'missing@example.com',
            'name' => 'X',
            'role' => 'user',
            'target' => 'system-uuid',
            'exp' => time() + 120,
        ], self::SECRET);

        $response = $this->get('/auth/sso?token='.urlencode($token));

        $response->assertRedirect(route('login'));
        $this->assertGuest();
    }

    /** @param array<string, mixed> $payload */
    private function signJwt(array $payload, string $secret): string
    {
        $header = $this->b64Url(json_encode(['alg' => 'HS256', 'typ' => 'JWT'], JSON_THROW_ON_ERROR));
        $body = $this->b64Url(json_encode($payload, JSON_THROW_ON_ERROR));
        $signed = $header.'.'.$body;
        $sig = $this->b64Url(hash_hmac('sha256', $signed, $secret, true));

        return $signed.'.'.$sig;
    }

    private function b64Url(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }
}