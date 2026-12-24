# Referência de API — Go-live NexShape (v1)

**Base URL REST:** `{APP_URL}/api/v1`  
**Painel web admin:** `{APP_URL}/admin` (sessão cookie + CSRF, não é Sanctum)  
**Loja pública:** `{APP_URL}/loja` (sessão + CSRF)  
**OpenAPI (parcial):** [openapi-v1.yaml](./openapi-v1.yaml)  
**Finance Hub (M2M):** [backend/docs/FINANCE_HUB_API.md](../backend/docs/FINANCE_HUB_API.md)  
**Última revisão:** 2026-12-24

---

## 1. Autenticação (Sanctum — mobile / API)

### 1.1 Emissão de token

```http
POST /api/v1/auth/token
Content-Type: application/json

{
  "email": "aluno@example.com",
  "password": "SenhaForte1!",
  "device_name": "pixel-8"
}
```

**Resposta 200:**

```json
{
  "token_type": "Bearer",
  "access_token": "1|…",
  "expires_at": "2026-01-23T12:00:00+00:00",
  "user": { "id": 1, "name": "…", "email": "…" }
}
```

**Erros:** `422` credenciais inválidas ou conta bloqueada/não verificada (`ApiAuthGuard`).

### 1.2 Uso do token

```http
Authorization: Bearer {access_token}
Accept: application/json
```

### 1.3 Renovação e revogação

| Método | Path | Auth | Descrição |
|--------|------|------|-----------|
| POST | `/auth/token/refresh` | Bearer | Revoga token atual e emite novo |
| DELETE | `/auth/token` | Bearer | Revoga token atual |

TTL padrão: **30 dias** (`SANCTUM_TOKEN_EXPIRATION_DAYS` / `expires_at` explícito via `ApiTokenIssuer`).

### 1.4 Cadastro e OAuth (mobile)

| Método | Path | Body principal |
|--------|------|----------------|
| POST | `/auth/register` | `name`, `email`, `password`, `password_confirmation`, `accepted_terms`, dados opcionais de onboarding |
| POST | `/auth/google` | `id_token` (Google Sign-In) |

### 1.5 Recuperação de senha

| Método | Path | Comportamento |
|--------|------|----------------|
| POST | `/auth/forgot-password` | `{ "email": "…" }` — **sempre HTTP 200** com mensagem genérica (anti-enumeração) |
| POST | `/auth/reset-password` | `token`, `email`, `password`, `password_confirmation` — regras de senha fortes |

---

## 2. Rate limiting

| Limiter | Escopo | Limite |
|---------|--------|--------|
| `throttle:10,1` | `POST /auth/token`, `POST /auth/token/refresh` | 10/min por IP |
| `api-auth-register` | `POST /auth/register` | 5/min por IP |
| `api-auth-google` | `POST /auth/google` | 20/min por IP |
| `api-auth-password` | forgot / reset password | 10/h por IP |
| `throttle:ai` | chat, nutrição IA, import treino, evolução IA | 30/h por usuário (ou IP) |
| `throttle:ai` + `premium` | `POST /body-analysis` | idem + exige premium |
| `throttle:openfoodfacts` | `GET /food/*` | configurável (`OPENFOODFACTS_MAX_REQUESTS_PER_MINUTE`, default 30/min) |
| Web `auth.php` | login web, registro | 20/min, 10/h conforme rota |
| Loja `/loja` | carrinho, checkout | 60/min carrinho; 10/min checkout |

**HTTP 429:** `Too Many Requests` — aguardar e repetir com backoff.

---

## 3. Códigos HTTP (padrão API v1)

| Código | Uso |
|--------|-----|
| 200 | Sucesso (GET/PATCH/DELETE) |
| 201 | Criado (`register` sem verificação e-mail, recursos novos) |
| 401 | Sem token, token expirado ou inválido |
| 403 | Sem permissão (premium, vínculo profissional, paciente, plano) |
| 404 | Recurso inexistente ou fora do escopo do usuário |
| 422 | Validação (`message` + `errors`) |
| 429 | Rate limit |
| 503 | Serviço indisponível (ex.: health, finance hub não configurado) |

Corpo típico de erro JSON:

```json
{ "message": "…", "errors": { "email": ["…"] } }
```

Recursos premium podem incluir `error`, `redirect` (403).

---

## 4. Impersonação e app mobile (comportamento esperado)

- **Impersonação de clínica** (`impersonated_clinic_id` na **sessão web**) existe apenas no **painel browser** (`HandleClinicImpersonation`).
- O **app Android/iOS** usa **Sanctum Bearer** sem cookie de impersonação.
- **Administradores** no app **não** acessam dados de pacientes de tenants arbitrários via API profissional; `PatientAccessGuard` exige impersonação web auditada para equivalência no painel.
- **Profissionais** só acessam pacientes com vínculo ativo (`pacientes.status = Sim`) e mesma organização quando aplicável.

Isso é **restrito por design** para go-live; impersonação mobile **não** está no escopo desta release.

---

## 5. API v1 — endpoints por domínio

### 5.1 Públicos / M2M

| Método | Path | Auth |
|--------|------|------|
| GET | `/health` | Não |
| GET | `/finance/capabilities` | Bearer `FINANCE_HUB_READ_TOKEN` |
| GET | `/finance/payments` | idem (somente leitura) |

### 5.2 Perfil e sessão (Bearer)

| Método | Path |
|--------|------|
| GET/PATCH | `/me` |
| POST | `/onboarding/profile` |
| POST | `/session/ping`, `/session/renew` |
| POST/GET | `/drafts`, `/drafts/{identifier}` |

### 5.3 Treino

| Método | Path |
|--------|------|
| GET/POST/PUT/DELETE | `/training-plans`, `/training-plans/{id}` |
| GET | `/exercise-catalog` |
| GET/POST/PATCH | `/workout-sessions`, `/workout-sessions/active`, `/workout-sessions/start` |
| POST | `/load-logs`, `/exercise-logs/sync` |
| POST | `/workout-import/*` (IA, throttle `ai`) |

### 5.4 Nutrição e hidratação

| Método | Path |
|--------|------|
| GET/POST/PUT/DELETE | `/nutrition/diary`, `/nutrition/diary/{entry}` |
| GET/PUT/POST | `/nutrition/goal` |
| GET/POST | `/nutrition/meal-templates`, `…/apply` |
| POST | `/uploads/nutrition-photo` |
| POST | `/nutrition/analyze-*`, `/nutrition/suggest-meal`, `/nutrition/weekly-audit` (IA) |
| GET/POST/DELETE | `/hydration/*` |
| GET | `/food/search`, `/food/product/{code}` |

### 5.5 Saúde, evolução, avaliações

| Método | Path | Notas |
|--------|------|--------|
| GET/POST | `/assessments`, `/assessments/summary` | |
| GET | `/student/assessments/{id}/pdf` | |
| GET/POST/DELETE | `/evolution-photos` | |
| GET/POST | `/evolution-reports/*`, `/evolution/*` | IA sob `throttle:ai` |
| GET | `/body-analysis`, `/body-analysis/{id}`, `/body-analysis/compare` | |
| POST | `/body-analysis` | premium + IA |
| GET | `/student/medical-documents/*` | downloads PDF por tipo |

### 5.6 Comunidade, mensagens, IA

| Método | Path |
|--------|------|
| GET/POST | `/community/posts`, comentários, `/community/react/{type}/{id}` |
| GET/POST | `/messages/conversations/*` |
| GET/POST | `/chat/history`, `/chat/send`, `/chat/consent` |
| GET/POST | `/ai/credits/*` |

### 5.7 Assinaturas e pagamentos

| Método | Path |
|--------|------|
| GET | `/payments/status` |
| GET/POST | `/subscriptions/plans`, `/checkout`, `/current`, `/cancel` |

### 5.8 Aluno — vínculos e agenda

Prefixo `/student/…` — profissionais, consultas, permissões de vínculo, gamificação, active-rest, suplementos, **shop** (`/shop/categories`, `/shop/products`), communication-groups.

### 5.9 API profissional (`middleware: api.professional`)

| Método | Path |
|--------|------|
| GET | `/dashboard` |
| GET | `/professional/patients`, `/professional/patients/{id}` |
| GET/POST | `/professional/patients/requests/*` (approve/reject) |
| GET/PATCH | `/professional/appointments`, `/professional/alerts` |
| GET | `/professional/protocols` |
| GET/POST | `/professional/patients/{patientId}/training-plans`, `assessments`, `evolution-photos` |

### 5.10 API paciente (`/patient/…`)

| Método | Path | Header extra |
|--------|------|----------------|
| GET | `/patient/contexts`, `/patient/links` | — |
| POST | `/patient/active-context` | — |
| * | `/patient/dashboard`, messages, medical-records, evolution, assessments, agenda | **`X-Active-Context` ou `X-Active-Context-ID`** (ID do vínculo) |

---

## 6. Painel administrativo (web)

Autenticação: **sessão Laravel** (`POST /admin/login`, `throttle:20,1`). Autorização: middleware `admin` + permissões de menu.

### 6.1 Módulos principais (rotas em `routes/admin.php`)

| Área | Prefixo / exemplos |
|------|-------------------|
| Usuários e LGPD | `/admin/users`, export LGPD |
| Empresas / tenant | Academy companies, impersonação clínica (web) |
| Planos e monetização | plans, coupons, monetization |
| Financeiro web | dashboards, relatórios (Gates `admin.financial.*`) |
| PDF suite | templates, geração, assinatura |
| Integrações | API integrations, payment settings |
| Deploy | `/admin/deploy` — homologação aprovada para produção |
| Bug Surgeon | incidentes + **API agente** (token, não sessão) |
| **Loja admin** | `/admin/shop/products`, `orders`, `shipping` |
| Comunidade, leads, suporte, KB, omni | conforme sidebar |

### 6.2 API administrativa por token (automação)

| Prefixo | Auth | Uso |
|---------|------|-----|
| `/admin/bug-surgeon/agent/*` | Header `X-Bug-Surgeon-Token` ou Bearer (`BUG_SURGEON_AGENT_TOKEN`) | Contexto de incidente, relatório CI |

Não expor tokens em clientes mobile.

### 6.3 SSO Portal Central (web)

| Rota | Doc |
|------|-----|
| Callback JWT HUB | [SSO_PORTAL_CENTRAL_HOMOLOGACAO.md](./SSO_PORTAL_CENTRAL_HOMOLOGACAO.md) |

Variáveis: `PORTAL_CENTRAL_SSO_ENABLED`, `PORTAL_CENTRAL_SSO_SECRET_KEY` (produção: segredo real, não o valor de dev).

---

## 7. Loja pública (web, não JSON)

| Método | Path |
|--------|------|
| GET | `/loja`, `/loja/produto/{slug}` |
| * | `/loja/carrinho`, `/loja/checkout`, `/loja/pedido/{trackingToken}` |

Pagamento via Mercado Pago conforme `ShopOrderPaymentService`; webhook em `routes/mercado_pago.php` (HMAC obrigatório em produção).

---

## 8. Permissões resumidas (matriz)

| Perfil | API v1 |
|--------|--------|
| Público | `/health`, auth*, `/finance/*` com token hub |
| Aluno | Bearer + dados próprios + `/student/*` |
| Premium | recursos IA / body-analysis conforme middleware `premium` |
| Profissional | + grupo `/professional/*` |
| Paciente (app) | + `/patient/*` com contexto ativo |
| Admin no app | **sem** bypass cross-tenant na API profissional |

---

## 9. Comandos de homologação

```bash
php artisan test
php artisan app:deploy:checklist --target=homologacao
php artisan app:api:smoke --url=https://{host-homolog}
php scripts/sso-smoke.php   # SSO local/homolog
```

Variáveis úteis: `SMOKE_TEST_EMAIL`, `SMOKE_TEST_PASSWORD`, `FINANCE_HUB_READ_TOKEN`, credenciais MP sandbox.