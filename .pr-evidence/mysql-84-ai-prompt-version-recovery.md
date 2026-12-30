# Evidência — MySQL 8.4 `prompt_version` / recuperação de catálogo

Data: 2026-12-30  
Ambiente: **MySQL 8.4** (`mysql:8.4`, container `nexshape-mysql-test`, banco `nexshape_ci`)  
Escopo: diagnóstico VPS `nexshape_staging` — **sem alterações em produção/staging real**.

## Causa raiz

| Item | Valor |
|------|--------|
| Coluna | `ai_agent_registry.prompt_version` |
| Tipo legado | `VARCHAR(30) NULL` (`utf8mb4_unicode_ci`) |
| Valor bloqueado | `evolution-report-orchestrator:v2` (**32** caracteres) |
| Efeito | `AiGovernanceSeeder` interrompido após **23** agentes; `app:catalog:seed` incompleto |

## Correção aplicada (migration incremental)

Arquivo: `backend/database/migrations/2026_12_30_140000_expand_ai_prompt_and_schema_version_columns.php`

| Tabela | Colunas | Novo tipo | Nullable | Collation |
|--------|---------|-----------|----------|-----------|
| `ai_agent_registry` | `prompt_version`, `schema_version` | `VARCHAR(128)` | `YES` / `DEFAULT NULL` | `utf8mb4_unicode_ci` |
| `ai_execution_logs` | `prompt_version`, `schema_version` | idem | idem | idem |
| `evolution_reports` | `prompt_version`, `schema_version` | idem | idem | idem |

Migrations históricas **não** alteradas. Strict mode **não** desabilitado.

### Auditoria de outras colunas (identificadores IA / versão)

Busca no repositório por `string('prompt_version'` / `string('schema_version'` nas migrations: **somente** as três tabelas acima.

| Campo relacionado | Tabela | Limite | Observação |
|-------------------|--------|--------|------------|
| `agent_key` | `ai_agent_registry` | 80 | índice único; maior chave no seed ≈ 28 chars |
| `entry_agent_key` / `auditor_agent_key` | `ai_feature_routes` | 80 | sem coluna de versão de prompt |
| `model` | `ai_agent_registry` | 80 | nomes OpenAI atuais cabem |
| `schema_version` (API JSON) | Finance Hub | N/A | literal `"1.0"` em resposta HTTP, não é coluna de governança IA |

Maior `schema_version` no seed atual: `bug-surgeon-diagnosis:v1` (24 chars) — cabia em 30; ampliação para 128 alinha com `prompt_version` e logs/relatórios de evolução.

## Contagens pós-`migrate:fresh` (MySQL 8.4 local)

```
migrations: 264
tables:     221
```

Colunas após migration (via `information_schema`):

```
ai_agent_registry.prompt_version   varchar(128) YES NULL utf8mb4_unicode_ci
ai_agent_registry.schema_version   varchar(128) YES NULL utf8mb4_unicode_ci
ai_execution_logs.prompt_version   varchar(128) YES NULL utf8mb4_unicode_ci
ai_execution_logs.schema_version   varchar(128) YES NULL utf8mb4_unicode_ci
evolution_reports.prompt_version   varchar(128) YES NULL utf8mb4_unicode_ci
evolution_reports.schema_version   varchar(128) YES NULL utf8mb4_unicode_ci
```

## Teste obrigatório de recuperação (PHPUnit)

Comando:

```bash
NEXSHAPE_REQUIRE_MYSQL_TESTS=1 DB_CONNECTION=mysql DB_HOST=127.0.0.1 DB_PORT=3307 \
  DB_DATABASE=nexshape_ci DB_USERNAME=root DB_PASSWORD=root APP_ENV=testing \
  vendor/bin/phpunit --testsuite=MySQL-Migrations
```

Classe: `tests/Feature/MysqlCatalogSeedRecoveryTest.php`

Cenário reproduzido:

1. `migrate:fresh` (release com migration expand).
2. Simula release **anterior**: colunas voltam a `VARCHAR(30)`; registro da migration expand removido de `migrations`.
3. `RolesAndPermissionsSeeder` + `PlanSeeder` + `AiGovernanceSeeder` → falha MySQL **1406** no 24º agente; **23** linhas em `ai_agent_registry`.
4. `php artisan migrate` aplica expand idempotente.
5. `php artisan app:catalog:seed --force` completa os **14** seeders estruturais.

Validações no teste:

- IDs dos 23 agentes preservados.
- 8 planos, 14 roles, 20 permissões preservados; preço customizado do plano mantido.
- `evolution_report_comparison` cadastrado com `prompt_version` = `evolution-report-orchestrator:v2` (32 chars intactos).
- 27 agentes no total após catálogo.
- `users` = 0; sem linhas em tabelas financeiras simuladas do catálogo.
- Segunda execução de `app:catalog:seed` sem duplicação.

Resultado local (2026-12-30, MySQL 8.4):

| Suite (job `mysql-migrations`) | Testes | Assertions |
|-------------------------------|--------|------------|
| `MySQL-Migrations` | 14 | 210 |
| Seeders / Finance Hub / Catalog (passo CI dedicado) | 16 | 30 |
| **Total job MySQL** | **30** | **240** |

Inclui `MysqlCatalogSeedRecoveryTest`, `MysqlHomologDatabaseSeederTest`, cadeia de migrations VPS (drafts), `PlanSeederIdempotency`, `ConfigurationCenterSeeder`, guards de demo/ambiente, Finance Hub e exercícios.

**Nota sobre 27 × 75 (release anterior):** contagem antiga referia-se ao mesmo job `mysql-migrations` com menos métodos de teste (12 na suite principal + ~15 no passo de seeders ≈ 27) e asserções mais granulares por método. A suite principal passou a concentrar validações de recuperação (IDs, colunas, 14 seeders, financeiro vazio) em menos testes com mais assertions — não houve remoção de cenários do CI, apenas consolidação e acréscimo de homolog/DatabaseSeeder.

## GitHub Actions

Workflow: `.github/workflows/backend-ci.yml` — job `mysql-migrations`

Atualizações:

- Asserção **264** migrations / **221** tabelas em `mysql:8.4`.
- Suite `MySQL-Migrations` inclui `MysqlCatalogSeedRecoveryTest.php`.

> Após merge/push, anexar URL do run verde do job `mysql-migrations` a este arquivo (execução CI não disparada neste workspace).