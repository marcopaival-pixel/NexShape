#!/usr/bin/env php
<?php
/**
 * FastCGI ping against PHP-FPM (ping.path = /ping). No external deps.
 * Usage: nexshape-php-fpm-fcgi-ping.php [host] [port]
 */
declare(strict_types=1);

$host = $argv[1] ?? '127.0.0.1';
$port = (int) ($argv[2] ?? 9000);

$socket = @fsockopen($host, $port, $errno, $errstr, 5.0);
if ($socket === false) {
    fwrite(STDERR, "connect failed: $errstr ($errno)\n");
    exit(1);
}
stream_set_timeout($socket, 5);

$params = [
    'SCRIPT_FILENAME' => '/ping',
    'SCRIPT_NAME' => '/ping',
    'REQUEST_URI' => '/ping',
    'REQUEST_METHOD' => 'GET',
    'QUERY_STRING' => '',
    'CONTENT_LENGTH' => '0',
    'CONTENT_TYPE' => '',
];

$buildPacket = static function (int $type, string $content, int $requestId = 1): string {
    $clen = strlen($content);
    $padding = (8 - ($clen % 8)) % 8;
    return pack('CCnnCC', 1, $type, $requestId, $clen, $padding, 0)
        .$content
        .str_repeat("\0", $padding);
};

$encodeParams = static function (array $params): string {
    $buf = '';
    foreach ($params as $key => $value) {
        $nk = strlen($key);
        $nv = strlen($value);
        if ($nk > 127 || $nv > 127) {
            fwrite(STDERR, "param too long for compact FCGI encode\n");
            exit(1);
        }
        $buf .= chr($nk).$key.chr($nv).$value;
    }

    return $buf;
};

$beginBody = pack('CC', 1, 0).str_repeat("\0", 6);
$paramBody = $encodeParams($params);

$packets = [
    $buildPacket(1, $beginBody),
    $buildPacket(4, $paramBody),
    $buildPacket(4, ''),
    $buildPacket(5, ''),
    $buildPacket(5, ''),
];
if (fwrite($socket, implode('', $packets)) === false) {
    fwrite(STDERR, "failed to send FastCGI request\n");
    exit(1);
}

$response = '';
while (! feof($socket)) {
    $header = fread($socket, 8);
    if ($header === false || strlen($header) < 8) {
        break;
    }
    $unpacked = unpack('Cversion/Ctype/nrequestId/ncontentLength/CpaddingLength/Creserved', $header);
    $contentLength = (int) $unpacked['contentLength'];
    $paddingLength = (int) $unpacked['paddingLength'];
    $content = $contentLength > 0 ? fread($socket, $contentLength) : '';
    if ($paddingLength > 0) {
        fread($socket, $paddingLength);
    }
    $type = (int) $unpacked['type'];
    if ($type === 6 && is_string($content) && $content !== '') {
        $response .= $content;
    }
    if ($type === 3) {
        break;
    }
}

fclose($socket);

if ($response === '' || stripos($response, 'pong') === false) {
    fwrite(STDERR, 'unexpected FCGI response: '.substr($response, 0, 200)."\n");
    exit(1);
}

fwrite(STDOUT, "pong\n");
exit(0);