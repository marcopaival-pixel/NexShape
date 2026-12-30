<?php

namespace Tests\Unit\Http;

use Illuminate\Http\Request;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

class TrustedProxyHeadersTest extends TestCase
{
    protected function tearDown(): void
    {
        config(['trustedproxy.proxies' => null]);
        parent::tearDown();
    }

    #[Test]
    public function spoofed_forwarded_headers_are_ignored_without_trusted_proxies(): void
    {
        $request = Request::create(
            'http://evil.example/up',
            'GET',
            [],
            [],
            [],
            [
                'REMOTE_ADDR' => '203.0.113.50',
                'HTTP_X_FORWARDED_PROTO' => 'https',
                'HTTP_X_FORWARDED_HOST' => 'evil.example',
                'HTTP_X_FORWARDED_FOR' => '1.2.3.4',
            ]
        );

        $this->assertFalse($request->secure());
        $this->assertSame('203.0.113.50', $request->ip());
        $this->assertSame('evil.example', $request->getHost());
    }

    #[Test]
    public function forwarded_headers_from_untrusted_ip_are_not_applied_even_when_env_set_elsewhere(): void
    {
        $request = Request::create(
            'http://homolog-nexshape.paivatech.com.br/up',
            'GET',
            [],
            [],
            [],
            [
                'REMOTE_ADDR' => '198.51.100.99',
                'HTTP_X_FORWARDED_PROTO' => 'https',
                'HTTP_X_FORWARDED_HOST' => 'attacker.test',
            ]
        );

        $this->assertFalse($request->secure());
        $this->assertSame('198.51.100.99', $request->ip());
    }
}