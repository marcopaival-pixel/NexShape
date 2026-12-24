# NexShape

Monorepo do ecossistema NexShape.


> **Guia completo:** [docs/DESENVOLVIMENTO_LOCAL.md](docs/DESENVOLVIMENTO_LOCAL.md) — Windows, MySQL, `artisan serve`, QA e Android.

## Estrutura

```text
NexShape/
├── backend/          # API e painel Laravel
├── android/          # App Android Kotlin/Jetpack Compose
├── ios/              # Reservado para app iOS (ver ios/README.md)
├── ai-orchestrator/  # Reservado para orquestracao de IA fora do Laravel
├── ai-agents/        # Prompts e definicoes dos agentes de IA
├── builds/           # APK/AAB locais de teste (nao versionados)
├── docs/             # Documentacao (incl. DESENVOLVIMENTO_LOCAL.md)
├── docker/           # Compose e artefatos Docker
└── scripts/          # Scripts auxiliares do monorepo
```

## Desenvolvimento local (ordem sugerida)

1. **Infra (opcional):** subir servicos com os arquivos em `docker/` conforme seu fluxo (Sail/Compose).
2. **Backend:**

```powershell
cd backend
composer install
copy .env.example .env   # se ainda nao existir
php artisan key:generate
php artisan migrate
php artisan serve --host=0.0.0.0 --port=8000
```

Atalhos na raiz: `npm run dev` e `npm run build` (encaminham para o Vite do `backend`).

3. **Android:** abra `android/` no Android Studio. API padrao em desenvolvimento: `http://<ip-do-pc>:8000/api/v1/`.

Scripts auxiliares: `scripts/` (ex.: pacotes de deploy, Bug Surgeon, QA aluno).

## APKs de teste

Nao deixe `.apk` na raiz do monorepo. Use:

- Gradle: `android/app/build/outputs/apk/`
- Copias para instalar no device: `builds/android/` (ver [builds/README.md](builds/README.md))

## IA no monorepo

| Local | Papel |
|-------|--------|
| `ai-agents/` | Prompts e contratos dos agentes (fonte de verdade documental) |
| `backend/` | Implementacao atual (API, jobs, creditos, governanca) |
| `ai-orchestrator/` | Placeholder para extracao futura (ver [ai-orchestrator/README.md](ai-orchestrator/README.md)) |

## Cursor / automacao

A pasta `.cursor/` (hooks, skills, Bug Surgeon) e opcional para quem nao usa o Cursor; pode ficar no repo como padrao da equipe que usa a IDE.
