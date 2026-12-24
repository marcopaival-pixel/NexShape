<?php

namespace App\Services\Auth;

use InvalidArgumentException;
use stdClass;

final class HubSsoJwtVerifier
{
    public function decode(string $token, string $secret): stdClass
    {
        $token = trim($token);
        if ($token === '' || $secret === '') {
            throw new InvalidArgumentException('Token ou segredo em falta.');
        }

        $parts = explode('.', $token);
        if (count($parts) !== 3) {
            throw new InvalidArgumentException('Formato JWT inválido.');
        }

        [$headerB64, $payloadB64, $signatureB64] = $parts;
        $signed = $headerB64.'.'.$payloadB64;
        $signature = self::base64UrlDecode($signatureB64);
        $expected = hash_hmac('sha256', $signed, $secret, true);

        if (! hash_equals($expected, $signature)) {
            throw new InvalidArgumentException('Assinatura JWT inválida.');
        }

        $header = json_decode(self::base64UrlDecode($headerB64), false);
        if (! is_object($header) || ($header->alg ?? null) !== 'HS256') {
            throw new InvalidArgumentException('Algoritmo JWT não suportado.');
        }

        $payload = json_decode(self::base64UrlDecode($payloadB64), false);
        if (! is_object($payload)) {
            throw new InvalidArgumentException('Payload JWT inválido.');
        }

        if (isset($payload->exp) && is_numeric($payload->exp) && time() >= (int) $payload->exp) {
            throw new InvalidArgumentException('Token SSO expirado.');
        }

        foreach (['uid', 'email', 'name', 'role', 'target'] as $field) {
            if (! isset($payload->{$field}) || ! is_string($payload->{$field})) {
                throw new InvalidArgumentException('Claims SSO em falta.');
            }
        }

        $systemId = config('services.portal_central.system_id');
        if (is_string($systemId) && $systemId !== '' && $payload->target !== $systemId) {
            throw new InvalidArgumentException('Token não destinado a este sistema.');
        }

        return $payload;
    }

    private static function base64UrlDecode(string $data): string
    {
        $remainder = strlen($data) % 4;
        if ($remainder > 0) {
            $data .= str_repeat('=', 4 - $remainder);
        }

        $decoded = base64_decode(strtr($data, '-_', '+/'), true);
        if ($decoded === false) {
            throw new InvalidArgumentException('Base64 inválido.');
        }

        return $decoded;
    }
}