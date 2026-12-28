# Gateway Asaas — auditoria (configuração em BD)

## Modelo de dados

- Tabela **`payment_settings`** — **global** (não há `academy_company_id`); um gateway ativo por vez via `status` + `priority`.
- Modelo `PaymentSetting`: campos sensíveis com cast **`encrypted`** (`access_token`, `webhook_secret`, `client_id`, `client_secret`, `public_key`) — criptografia Laravel via `APP_KEY`.

## Configuração runtime

- `PaymentGatewayManager::getGatewayConfig()` lê linha por `gateway` (`asaas`, `mercadopago`).
- `AsaasService` usa:
  - `access_token` → API Asaas
  - `environment` → `sandbox` | `production` (URLs `sandbox.asaas.com` vs `www.asaas.com`)
  - `webhook_secret` → header `asaas-access-token` em webhooks

**Não há variáveis `ASAAS_*` em `env()`** — credenciais ficam no admin (BD). Remover do `.env.example` evita falsa expectativa.

## Webhooks

- Rota: prefixo `payment/webhook/*` (CSRF except).
- `validateSignature`: em **production**, secret vazio → **rejeita** (401).
- `PaymentProcessor::processApproved` usa `updateOrCreate` por `(gateway, gateway_id)` → **idempotência** em reenvios.
- Refunds: `processRefund` com `lockForUpdate` e status `refunded` idempotente.

## Multi-empresa (tenant)

- Pagamentos processam `user_id` do payload/webhook — isolamento de negócio via utilizador/vínculo, **não** via linha de `payment_settings` por empresa.
- **Risco residual:** academias diferentes partilham o mesmo token Asaas global; se o produto exigir contas Asaas por empresa, seria evolução de schema (fora do escopo atual).

## Finance Hub

- Integração financeira read-only usa `FINANCE_HUB_READ_TOKEN` (env), não Asaas diretamente.

## Operação

1. Admin → configurações de pagamento: definir `environment` correto antes de go-live.
2. Configurar `webhook_secret` no painel Asaas = valor gravado em `webhook_secret`.
3. Testar webhook em sandbox antes de `production`.