# Homologação SSO — NexShape (Laravel) × Portal Central (HUB)

## Pré-requisitos

| Componente | URL / nota |
|------------|------------|
| Portal Central | `http://localhost:3000` (ou porta do `npm run dev` do `portal-central`) |
| NexShape backend | `http://localhost:8000` (`php artisan serve` ou Apache → `public/`) |
| MySQL | HUB (Prisma) + NexShape (Laravel) — bases distintas |

## Configuração NexShape (`backend/.env`)

```env
PORTAL_CENTRAL_SSO_ENABLED=true
PORTAL_CENTRAL_SSO_SECRET_KEY=dev_suite_nexshape_fitness_secret_32ch
# Opcional: UUID do System no HUB (claim JWT `target`). Só preencher se quiser validação estrita.
# PORTAL_CENTRAL_SYSTEM_ID=<uuid do sistema nexshape-fitness no painel>
```

O secret deve coincidir com **System.secretKey** no HUB (slug `nexshape-fitness`).

## Configuração HUB

1. `cd portal-central && npm run db:seed` (ou actualizar sistema no painel admin).
2. Sistema **NexShape Saúde & Performance** (`nexshape-fitness`):
   - `baseUrl`: `http://localhost:8000`
   - `ssoUrl`: `/auth/sso`
   - `healthUrl`: `/api/v1/health`
   - `isActive`: `true`
3. Utilizador HUB com permissão no sistema (ou SUPER_ADMIN).
4. Utilizador NexShape com **o mesmo e-mail** que no HUB (v1 não provisiona contas).

## Fluxo de teste

1. Login no HUB.
2. Dashboard → card NexShape → **Acessar** (chama `GET /api/auth/sso?systemId=...`).
3. Redireccionamento para: `http://localhost:8000/auth/sso?token=<JWT>`.
4. NexShape valida HS256, faz login na sessão web e redirecciona:
   - role admin SSO → `admin.dashboard`
   - caso contrário → `dashboard`

## Claims JWT (HUB `lib/sso.ts`)

- `uid`, `email`, `name`, `role` (`admin` | `user`), `target` (UUID do System)
- Expiração: 60 segundos

## Implementação NexShape

| Ficheiro | Função |
|----------|--------|
| `app/Services/Auth/HubSsoJwtVerifier.php` | Validação JWT manual (sem `firebase/php-jwt`) |
| `app/Http/Controllers/Auth/PortalCentralSsoController.php` | `GET /auth/sso` |
| `config/services.php` → `portal_central` | Flags e secret |
| `routes/auth.php` | Rota `auth.portal-central.sso` |

## Verificações rápidas

```bash
cd backend
php -l app/Services/Auth/HubSsoJwtVerifier.php
php artisan route:list --name=portal-central
php artisan test --filter=HubSsoJwtVerifier
```

Health do NexShape (para o painel HUB): `GET /api/v1/health`.

## Falhas comuns

| Sintoma | Causa provável |
|---------|----------------|
| 403 no HUB ao clicar Acessar | Sistema inactivo ou sem permissão |
| Redirect login + “Falha na autenticação SSO” | Secret diferente, token expirado (>60s) ou assinatura inválida |
| “Conta não encontrada” | E-mail no HUB ≠ e-mail no NexShape |
| `target` rejeitado | `PORTAL_CENTRAL_SYSTEM_ID` definido mas não coincide com o JWT |

## Notas v1

- Sem auto-registo; apenas utilizadores existentes no NexShape.
- SSO só afecta sessão web Laravel (não emite Sanctum/API token nesta rota).
## Smoke test (NexShape, sem HUB)

Script: `backend/scripts/sso-smoke.php` — gera JWT com o secret de dev e chama `http://127.0.0.1:8000/auth/sso`.

**Resultado validado (ambiente local):** HTTP **302** → `http://127.0.0.1:8000/admin`, sessão Laravel (2 cookies).

```bash
cd backend
php scripts/sso-smoke.php
```

## E-mail HUB × NexShape

O seed do HUB cria `admin@paivatech.com`. Na base NexShape local, o admin encontrado foi **`master@academia.com`**.

Para o botão **Acessar** no HUB funcionar de ponta a ponta, use **o mesmo e-mail** nas duas bases (criar utilizador no HUB ou no NexShape, ou acrescentar utilizador de homologação no seed).

## Windows: `localhost` vs `127.0.0.1`

Se `http://localhost:8000/api/v1/health` devolver 404 mas `http://127.0.0.1:8000/api/v1/health` responder 200, alinhe `baseUrl` do sistema no HUB a `http://127.0.0.1:8000` ou corrija o binding do servidor.

## Testes automatizados

```bash
php artisan test --filter=HubSsoJwtVerifier
php artisan test --filter=PortalCentralSso
```
## Utilizador HUB para homologação NexShape

Após o seed: **master@academia.com** / **Admin@123456** (SUPER_ADMIN, permissões em todos os sistemas).

## Smoke E2E via HUB (validado)

1. Login no HUB com master@academia.com.
2. Dashboard → **NexShape Saúde & Performance** → **Acessar**.
3. Redireciona para NexShape com JWT (requer aseUrl **http://127.0.0.1:8000** no sistema HUB — já ajustado no seed).
## Login HUB correcto para E2E NexShape

Use **`master@academia.com`** (não `admin@paivatech.com`) — só este e-mail existe no NexShape local com `is_admin`.

Se o SSO abrir o login do NexShape com mensagem genérica, confira o e-mail da sessão HUB e `php scripts/sso-smoke.php` para isolar o backend.

**APP_URL local:** alinhar ao host do `artisan serve` (ex. `http://127.0.0.1:8000`); o `.env` actual pode estar em outro host/porta sem afectar o smoke directo a 127.0.0.1.
## Falha: login após SSO com "sessão expirou"

**Causa:** `SessionTimeoutMiddleware` compara `last_activity_at` antes do primeiro pedido autenticado; contas admin inactivas há >15 min eram deslogadas logo após o redirect.

**Correcção:** `PortalCentralSsoController` actualiza `last_activity_at` no login SSO.

**Script URL de teste:** `php scripts/sso-url.php` (abrir no browser em <60s).