# Desenvolvimento local — NexShape

Guia unificado para rodar o monorepo no **Windows** (PHP + MySQL + opcional Android). Para deploy em servidor, use [DEPLOY_NEXSHAPE.md](./DEPLOY_NEXSHAPE.md). Para QA do perfil aluno, use também [TESTE_ALUNO_CHECKLIST.md](./TESTE_ALUNO_CHECKLIST.md).

---

## Pré-requisitos

| Componente | Versão / nota |
|------------|----------------|
| PHP | 8.2+ (`pdo_mysql`, `mbstring`, `openssl`, `curl`, `fileinfo`, `zip`, `json`, `xml`) |
| Composer | 2.x |
| MySQL / MariaDB | XAMPP ou serviço standalone (banco padrão: `projetoacademia`) |
| Node.js | 18+ (opcional; necessário para `npm run dev` / build do painel) |
| Android Studio | Opcional — app em `android/` |

Caminho assumido do repositório: `C:\Projetos\NexShape`.

---

## Primeira vez — backend

### 1. MySQL

1. Inicie o MySQL (painel XAMPP ou serviço).
2. Crie o banco (se ainda não existir):

```sql
CREATE DATABASE projetoacademia CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
```

### 2. Dependências e ambiente

```powershell
cd C:\Projetos\NexShape\backend
composer install
```

Se não existir `.env`:

```powershell
copy .env.example .env
php artisan key:generate
```

Ajuste no `.env` (valores típicos com XAMPP):

```dotenv
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=projetoacademia
DB_USERNAME=root
DB_PASSWORD=

APP_URL=http://localhost:8000
```

### 3. Schema

```powershell
php artisan migrate
```

---

## Subir o sistema (modo recomendado: `artisan serve`)

Deixe um terminal aberto:

```powershell
cd C:\Projetos\NexShape\backend
php artisan serve --host=0.0.0.0 --port=8000
```

| O quê | URL |
|-------|-----|
| Login / painel web | http://localhost:8000/login |
| Health da API | http://localhost:8000/api/v1/health |

O `--host=0.0.0.0` permite que o **celular na mesma Wi‑Fi** acesse a API (necessário para o app Android).

---

## Alternativa: XAMPP / Apache

Use quando preferir Apache em vez do servidor embutido do PHP.

- **Document root:** aponte o virtual host (ou alias) para `backend/public/`.
- **`APP_URL`:** deve ser a URL real do browser (ex.: `http://localhost/NexShape/backend/public`).
- **MySQL:** igual ao modo `artisan serve` (`DB_HOST=127.0.0.1`).
- **Filas:** `QUEUE_CONNECTION=sync` (simples) ou `database` + `php artisan queue:work`.

Detalhes operacionais: [DEPLOY_NEXSHAPE.md § 13 — XAMPP](./DEPLOY_NEXSHAPE.md).

URLs do Android com XAMPP variam — veja [android/README.md](../android/README.md).

---

## Front-end do painel (Vite)

Só precisa se estiver alterando assets (CSS/JS) ou se o painel pedir hot-reload.

```powershell
cd C:\Projetos\NexShape\backend
npm install
npm run dev
```

Build para produção local / teste de assets compilados:

```powershell
npm run build
```

Atalhos na **raiz** do monorepo: `npm run dev` e `npm run build` (encaminham para `backend/`).

---

## Filas e jobs (opcional)

O `.env.example` usa `QUEUE_CONNECTION=database`. Com isso, jobs assíncronos exigem um worker em outro terminal:

```powershell
cd C:\Projetos\NexShape\backend
php artisan queue:work
```

Para desenvolvimento simples, pode definir `QUEUE_CONNECTION=sync` no `.env` e dispensar o worker.

---

## Dados de teste — perfil aluno (recomendado)

Automatiza `.env`, migrations, seeds de planos/clínica, 9 perfis de aluno e (opcional) smoke da API:

```powershell
cd C:\Projetos\NexShape
.\scripts\qa-aluno-setup.ps1 -RunSmoke
```

Depois, suba de novo o servidor:

```powershell
cd backend
php artisan serve --host=0.0.0.0 --port=8000
```

**Senha de todos os usuários QA:** `Teste@123`  
Exemplo: `aluno.completo@test.nexshape`

Smoke manual:

```powershell
cd C:\Projetos\NexShape\backend
php artisan app:api:smoke --url=http://localhost:8000 --email=aluno.completo@test.nexshape --password=Teste@123
```

Checklist completo: [TESTE_ALUNO_CHECKLIST.md](./TESTE_ALUNO_CHECKLIST.md).

---

## App Android

1. Abra `C:\Projetos\NexShape\android` no Android Studio (JDK 17).
2. Configure `API_BASE_URL` em `android/app/build.gradle.kts` → `defaultConfig`:

| Cenário | URL exemplo |
|---------|-------------|
| Emulador + `artisan serve` | `http://10.0.2.2:8000/api/v1/` |
| Celular na mesma Wi‑Fi + `artisan serve` | `http://192.168.x.x:8000/api/v1/` |
| Emulador + XAMPP | `http://10.0.2.2/.../backend/public/api/v1/` |

3. No celular, teste no browser o endpoint **health** antes de rodar o app.
4. Script que detecta IP, mostra a URL e inicia o `serve`:

```powershell
cd C:\Projetos\NexShape\android
powershell -ExecutionPolicy Bypass -File scripts\serve-for-mobile.ps1
```

Build debug via linha de comando:

```powershell
cd C:\Projetos\NexShape\android
.\gradlew.bat :app:assembleDebug
```

APK: `android/app/build/outputs/apk/` ou cópias em `builds/android/` (ver [builds/README.md](../builds/README.md)).

Documentação: [android/README.md](../android/README.md).

---

## Verificação rápida

```text
[ ] MySQL ativo e banco projetoacademia existe
[ ] backend/.env com DB_* corretos
[ ] php artisan migrate sem erro
[ ] http://localhost:8000/api/v1/health retorna JSON ok
[ ] (Opcional) qa-aluno-setup.ps1 concluído
[ ] (Android) API_BASE_URL com IP/porta corretos
```

---

## Problemas comuns

| Sintoma | O que checar |
|---------|----------------|
| `SQLSTATE[HY000] [2002]` | MySQL parado ou `DB_HOST` / senha errados |
| API ok no PC, app não conecta | Firewall; use `0.0.0.0` no serve; IP da Wi‑Fi no Gradle; porta igual (8000) |
| Painel sem estilo | Rodar `npm run build` ou `npm run dev` no `backend` |
| Jobs não rodam | `queue:work` ou `QUEUE_CONNECTION=sync` |
| Composer avisa SSL desabilitado | Config global do Composer / CA do PHP — em dev local costuma não bloquear |

---

## Testes automatizados (opcional)

```powershell
cd C:\Projetos\NexShape\backend
composer test
```

Requer base de testes configurada (ver `phpunit.xml`).

---

## Referências

| Documento | Conteúdo |
|-----------|----------|
| [README.md](../README.md) | Visão do monorepo |
| [DEPLOY_NEXSHAPE.md](./DEPLOY_NEXSHAPE.md) | Deploy, XAMPP resumido, produção |
| [TESTE_ALUNO_CHECKLIST.md](./TESTE_ALUNO_CHECKLIST.md) | QA aluno passo a passo |
| [backend/docs/API_V1.md](../backend/docs/API_V1.md) | API REST |
| [RUNBOOK_PRODUCAO_NEXSHAPE.md](./RUNBOOK_PRODUCAO_NEXSHAPE.md) | Produção / incidentes |
