# Broadcasting — NexShape em produção

## Mapeamento no código

| Área | Uso | Driver necessário |
|------|-----|-------------------|
| `App\Events\MessageSent` | Chat paciente ↔ profissional (`ShouldBroadcastNow`, canal privado `conversation.{id}`) | **reverb** (ou pusher/ably) |
| `MessageController::store` | Dispara `broadcast(new MessageSent(...))` | Idem |
| `routes/channels.php` | Autorização `conversation.{id}` e `App.Models.User.{id}` | Auth `/broadcasting/auth` (Sanctum/cookies) |
| `resources/js/bootstrap.js` | Echo/Reverb **só** se `VITE_BROADCAST_CONNECTION=reverb` | Build-time Vite |
| **Android** `PacienteMensagensViewModel` | Cliente **Pusher** apontando para host da API, porta **8080**, canal `private-conversation.{id}` | **Reverb** (protocolo Pusher) |

Não há outros eventos `ShouldBroadcast` no backend além de `MessageSent`.

## Impacto de `BROADCAST_CONNECTION=log` (padrão atual)

| Superfície | Comportamento |
|------------|----------------|
| API REST mensagens | **Funciona** (listar/enviar via HTTP) |
| Painel web Blade | Sem Echo carregado (Vite não ativa Reverb) — sem tempo real |
| Android mensagens | **Sem push em tempo real**; lista inicial + envio próprio OK; mensagens do outro lado só ao recarregar |
| Filas | `ShouldBroadcastNow` executa de forma síncrona; com `log` o evento vai para log, não para clientes |

## Stack Docker

O serviço **`reverb`** em `docker/compose.production.yaml` executa `php artisan reverb:start` na porta **8080** (rede interna; publicar via Coolify/Traefik).

Para ativar:

1. Definir `BROADCAST_CONNECTION=reverb`
2. Preencher `REVERB_APP_ID`, `REVERB_APP_KEY`, `REVERB_APP_SECRET` (gerar com `php artisan reverb:install` ou painel; **não** commitar)
3. Alinhar `REVERB_APP_KEY` com a chave hardcoded no app Android **ou** atualizar o cliente mobile para ler config da API (pendência — ver matriz)
4. No Coolify: rota pública WSS até a porta 8080 do serviço `reverb` (subdomínio recomendado, ex. `ws.nexshape.paivatech.com.br`)

## Bloqueador mobile (GO condicional)

O Android usa hoje:

- `isUseTLS = false`, `setWsPort(8080)` — adequado a dev local, **inadequado** a HTTPS produção na porta 443/WSS sem alteração do app.
- Chave Reverb **fixa** em código (`j2ydkwigbkoijgxmpjwd`) — deve coincidir com `REVERB_APP_KEY` do ambiente ou ser externalizada.

**Conclusão:** Reverb na infraestrutura é **necessário** para chat em tempo real no mobile; o **cliente Android** ainda precisa de ajuste para TLS/WSS em produção (fora deste escopo de infra, mas bloqueador de GO pleno para essa feature).

## Segurança

- Canais privados exigem `POST /broadcasting/auth` com token Sanctum (mobile) ou sessão web.
- Não expor Redis/Reverb sem proxy; TLS no Traefik/Coolify.
- Manter `BROADCAST_CONNECTION=log` se a feature tempo real não for ligada (Reverb pode ficar parado — para economia, escale `reverb` a 0 réplicas ou remova do compose até ativação; hoje o serviço sobe sempre — **custo baixo**, heartbeat monitorado).