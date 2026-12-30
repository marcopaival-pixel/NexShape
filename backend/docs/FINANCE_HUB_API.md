# API finance read-only (Paiva Finance Hub)

Endpoints M2M para pull gerencial. **Não** usar login Sanctum de usuário.

## Autenticação

- Header: `Authorization: Bearer <FINANCE_HUB_READ_TOKEN>`
- Variável: `FINANCE_HUB_READ_TOKEN` em `.env` (não commitar; não registrar em logs da aplicação)
- Sem token configurado no servidor: HTTP **503** `finance_hub_not_configured`
- Token inválido: HTTP **401**

## Rotas

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/finance/capabilities` | Metadados de recursos e paginação |
| GET | `/api/v1/finance/payments` | Pagamentos da tabela `payments` (assinaturas/créditos SaaS) |

### Query `GET /payments`

| Parâmetro | Tipo | Descrição |
|-----------|------|-----------|
| `cursor` | string | Paginação (base64 `updated_at\|id`) |
| `updated_since` | datetime | Filtro incremental |
| `updated_until` | datetime | Limite superior |
| `limit` | int | Máx. 100 (default 100) |

Resposta: `{ schema_version, data[], pagination: { next_cursor, has_more, as_of } }`.

Cada item inclui `external_key` no namespace `company:{academy_company_id}:payment:{gateway}:{gateway_id}`, `amount_minor` em centavos, `scope: own_revenue`.

Somente pagamentos com `finance_hub_eligible = 1` e `data_origin` diferente de `synthetic` / `qa_seed` entram no pull. A classificação é feita pelo `FinanceHubEligibilityService` ao persistir (`payments`, `payment_webhook_logs`) — não confiar só em headers de webhooks de terceiros.

Marcadores internos de exclusão: `external_id` com prefixo `synthetic_test_`, `gateway_id` de teste (`cs_test_*`, `pay_test_*`), `payload.synthetic`, `payload.finance_hub_eligible: false`, `live_mode: false` (sandbox) salvo `FINANCE_HUB_EXPORT_SANDBOX=true`.

## Escopo excluído

Pedidos da **PublicShop** (`shop_orders`) não são expostos nesta API — GMV de terceiros, conforme política Hub §1.2.

## Referência Hub

Contrato canônico: repositório `PaivaFinance` (`contracts/schemas/canonical-finance-event-v1.json`).