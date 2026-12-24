<?php

namespace Tests\Unit;

use App\Services\Auth\HubSsoJwtVerifier;
use InvalidArgumentException;
use Tests\TestCase;

final class HubSsoJwtVerifierTest extends TestCase
{
    private const SECRET = 'dev_suite_nexshape_fitness_secret_32ch';

    public function test_decodes_valid_hs256_token(): void
    {
        $payload = [
            'uid' => 'hub-user-1',
            'email' => 'admin@example.com',
            'name' => 'Admin',
            'role' => 'admin',
            'target' => 'system-uuid-1',
            'exp' => time() + 120,
        ];
        $token = $this->signJwt($payload, self::SECRET);

        $claims = (new HubSsoJwtVerifier())->decode($token, self::SECRET);

        $this->assertSame('hub-user-1', $claims->uid);
        $this->assertSame('admin@example.com', $claims->email);
        $this->assertSame('system-uuid-1', $claims->target);
    }

    public function test_rejects_tampered_signature(): void
    {
        $payload = [
            'uid' => '1',
            'email' => 'a@b.com',
            'name' => 'A',
            'role' => 'user',
            'target' => 't',
            'exp' => time() + 120,
        ];
        $token = $this->signJwt($payload, self::SECRET);
        $parts = explode('.', $token);
        $parts[2] = rtrim(strtr(base64_encode('bad'), '+/', '-_'), '=');
        $bad = implode('.', $parts);

        $this->expectException(InvalidArgumentException::class);
        (new HubSsoJwtVerifier())->decode($bad, self::SECRET);
    }

    public function test_rejects_expired_token(): void
    {
        $payload = [
            'uid' => '1',
            'email' => 'a@b.com',
            'name' => 'A',
            'role' => 'user',
            'target' => 't',
            'exp' => time() - 10,
        ];
        $token = $this->signJwt($payload, self::SECRET);

        $this->expectException(InvalidArgumentException::class);
        $this->expectExceptionMessage('expirado');
        (new HubSsoJwtVerifier())->decode($token, self::SECRET);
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