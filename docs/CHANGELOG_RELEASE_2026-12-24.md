# Changelog — Release go-live 2026-12-24

Branch sugerida: `release/v1.0.0-go-live-2026-12-24`  
Commit base: `5c99147` (main)  
**Sem merge em produção** nesta entrega.

---

## Loja (Public Shop + Admin + API catálogo)

- Loja pública Blade em `/loja` (carrinho, checkout, frete, rastreio).
- Admin: produtos, variantes, pedidos, métodos de envio.
- API mobile: `GET /shop/categories`, `/shop/products`.
- Migrações `shop_catalog_products`, pedidos, estoque, SKU variantes.
- Testes: `PublicShopStoreTest`, `ShopApiTest`.

## Finance Hub (M2M read-only)

- `GET /api/v1/finance/capabilities` e `/payments` com `FINANCE_HUB_READ_TOKEN`.
- Middleware read-only + `FinancePaymentExporter`.
- Documentação: `backend/docs/FINANCE_HUB_API.md`.
- Testes: `FinanceHubApiTest`, `FinancePaymentExporterTest`.

## SSO Portal Central

- `PortalCentralSsoController` + `HubSsoJwtVerifier`.
- Scripts `sso-smoke.php`, `sso-url.php`.
- Doc: `docs/SSO_PORTAL_CENTRAL_HOMOLOGACAO.md`.
- Testes: `PortalCentralSsoTest`, `HubSsoJwtVerifierTest`.

## Segurança

- Rate limits API: register, Google, forgot/reset password, token refresh.
- `SystemError` com `BugLogMaskingService` (LGPD em payloads).
- Forgot-password: resposta genérica (anti-enumeração).
- API profissional: `PatientAccessGuard` para admins (sem IDOR cross-tenant).
- CI: `composer audit --no-dev`.

## Android (1.8.1)

- Telas: suplementos, grupos comunicação, créditos IA, deep link reset senha.
- `API_BASE_URL` debug: emulador `10.0.2.2:8000`.

## Backend (aluno / produção)

- Ajustes comunidade, hidratação, premium, Mercado Pago webhook, sessão, planos.

## Documentação

- `docs/API_REFERENCE_GO_LIVE.md`, `DESENVOLVIMENTO_LOCAL.md`, parecer go-live.

---

## Breaking / configuração obrigatória

- Novas migrations — executar `php artisan migrate` em homolog antes de prod.
- `.env`: `FINANCE_HUB_READ_TOKEN`, `MP_WEBHOOK_SECRET` (prod), `SHOP_PUBLIC_COMPANY_ID` se vitrine por empresa.
- SSO: secret de produção distinto do `dev_suite_*` de homologação local.