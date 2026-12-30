# NexShape — Relatório de auditoria de migrations (MySQL 8.4)

**Data:** 2026-12-29  
**Contexto:** Falha em homologação (`nexshape_staging`, MySQL 8.4.13, PHP 8.3 Alpine, Laravel 12.78.0) na migration `2026_07_28_175902_create_drafts_table.php`.  
**Infra de referência:** commit `8394f71`, imagem `nexshape-production-php:alpine-e0cadb9`.

---

## 1. Inventário

| Métrica | Valor |
|--------|------|
| Arquivos em `backend/database/migrations/` | **261** (260 legadas + 1 reparo) |
| Migrations aplicadas (banco vazio, MySQL 8.4 local) | **261** |
| Tabelas no schema final (`information_schema`) | **221** |
| Ordem cronológica | Nomes `YYYY_MM_DD_*`; dependências respeitadas na cadeia completa testada |

### Evidência VPS (`nexshape_staging`) — 2026-12-29

Inspeção direta do banco (sem alterações na VPS):

| Métrica | Homologação VPS | Instalação nova local (audit) |
|--------|------------------|-------------------------------|
| Tabelas | **213** | **221** |
| Registros em `migrations` | **249** | **261** |
| `users.id` | INT UNSIGNED | INT UNSIGNED |
| `drafts.user_id` | BIGINT UNSIGNED (incompatível) | INT UNSIGNED (após correção) |
| `drafts` — colunas | Presentes (schema esperado) | Completo |
| `drafts` — índices | **Somente PRIMARY (`id`)** | PK + `drafts_identifier_index` + `drafts_expires_at_index` + UNIQUE `(user_id, identifier)` |
| FK `drafts_user_id_foreign` | **Ausente** (falha na criação da FK) | Presente, `ON DELETE CASCADE` |
| Dados em `drafts` / `users` | 0 registros | N/A |

Conclusão: a homologação manteve a tabela `drafts` **parcialmente criada** (cenário que a auditoria local inicial assumia improvável). A migration de reparo `2026_12_29_120000_repair_drafts_table_if_partial.php` foi ampliada para restaurar tipo, FK, índices e UNIQUE de forma idempotente, com validação de dados antes de alterações estruturais.

---

## 2. Causa raiz — `drafts_user_id_foreign`

A tabela `users` é criada em `0001_01_01_000000_create_users_table.php` com:

```php
$table->increments('id'); // INT UNSIGNED
```

A migration de `drafts` usava:

```php
$table->foreignId('user_id')->constrained()->cascadeOnDelete(); // BIGINT UNSIGNED
```

No **MySQL 8.4** (modo estrito, erro 3780), coluna referenciada e referência precisam ter o **mesmo tipo inteiro** (tamanho e signedness). `BIGINT UNSIGNED` → `INT UNSIGNED` é rejeitado.  
No **SQLite** (testes PHPUnit padrão), a checagem de tipos em FK é permissiva — daí passar em CI antigo só com SQLite.

**Correção aplicada:** `unsignedInteger('user_id')` + `foreign(...)->references('id')->on('users')`, alinhado às centenas de migrations já existentes.

---

## 3. Matriz de incompatibilidades

### 3.1 Corrigidas neste trabalho

| Migration | Problema | Severidade | Ação |
|-----------|----------|------------|------|
| `2026_07_28_175902_create_drafts_table.php` | `foreignId(user_id)` vs `users.id` INT | **Bloqueante MySQL** | Corrigido |
| `2026_12_29_120000_repair_drafts_table_if_partial.php` | Recuperação staging: `user_id` BIGINT, FK/índices/UNIQUE ausentes | **Operacional** | Reparo completo (estrutura efetiva + idempotência + guards de dados) |

Nenhuma migration posterior depende de `drafts` antes do reparo; apenas `create_drafts` e `repair_drafts` referenciam a tabela.

### 3.2 Dívida técnica (sem FK hoje — não bloqueia migrate)

Colunas `BIGINT` que semanticamente apontam para `users.id` (`INT UNSIGNED`), **sem** `FOREIGN KEY` declarada:

| Tabela / coluna | Migration | Risco se adicionar FK sem alterar tipo |
|-----------------|-----------|----------------------------------------|
| `bug_incidents.affected_user_id`, `opened_by`, `approved_by` | `2026_08_03_230000_*` | Erro 3780 |
| `bug_incident_events.user_id` | `2026_08_03_232000_*` | Erro 3780 |
| `shop_orders.user_id` | `2026_11_23_231000_*` | Erro 3780 |
| `system_errors.user_id` (nullable) | `2026_04_08_000000_*` | Erro 3780 |

**Recomendação:** ao criar FKs, usar `unsignedInteger` para qualquer referência a `users.id`. Não alterar `users.id` para BIGINT sem plano de migração de dados.

### 3.3 Padrão dominante do projeto

| Entidade | PK `id` | FK típica para `users` |
|----------|---------|-------------------------|
| `users` | `increments` → INT UNSIGNED | — |
| `conversations`, `communication_groups` | `increments` → INT UNSIGNED | `unsignedInteger` |
| Demais tabelas (`id()`, `bigIncrements`) | BIGINT UNSIGNED | `unsignedInteger` para `user_id` / `patient_id` / etc. |
| `patients` | BIGINT | `user_id` INT UNSIGNED (OK) |
| `organizations` | BIGINT | `owner_id` INT UNSIGNED (OK) |
| `academy_companies`, `clinics`, `plans` | BIGINT | `foreignId` → OK entre tabelas BIGINT |

Análise estática (`php scripts/audit_migration_foreign_keys.php`): **0 erros** após correção de `drafts`.

### 3.4 MySQL-only vs SQLite

Migrations com `DB::statement` / `ALTER TABLE ... MODIFY` (falham ou são ignoradas em SQLite):

- `2026_04_13_170000_update_communication_groups_system.php`
- `2026_04_22_180000_align_patient_management_structure.php`
- `2026_07_15_000002_extend_evolution_photo_types.php`
- `2026_07_17_000005_allow_guest_community_reactions.php`
- `2026_07_17_000006_allow_guest_community_comments.php`
- `2026_05_27_120000_add_tenant_columns_to_tracking_entries.php` (trecho condicional MySQL)
- `2026_12_29_120000_repair_drafts_table_if_partial.php` (no-op em SQLite)

`2026_04_26_232139_create_pulse_tables.php` usa colunas **generated** com ramo explícito `mysql`/`mariadb`.

### 3.5 Duplicidade / guards

Várias migrations usam `Schema::hasTable` / `hasColumn` (organizações, shop, pacientes, omnichannel). Catálogo shop evoluiu (`shop_products` → `shop_catalog_products` via `rebuild_shop_products_catalog`); creates duplicados estão protegidos por guards ou drops controlados — cadeia validada em MySQL 8.4.

Charset/collation: container de teste com `utf8mb4` / `utf8mb4_unicode_ci` (padrão Laravel + MySQL 8.4).

---

## 4. DatabaseSeeder (revisão, sem execução na VPS)

`DatabaseSeeder` encadeia:

1. `AiGovernanceSeeder`
2. `RolesAndPermissionsSeeder`
3. `AcademyCompanySeeder`
4. `MasterUserSeeder`
5. `TrainingSeeder`
6. `MuscleSeeder`
7. `User::factory()` + promoção opcional via `ADMIN_EMAIL`

**Dependências:** RBAC, academia, usuário master e catálogos de treino/músculo — exige schema completo (migrations OK). Para CI MySQL foi criado `SyntheticSmokeSeeder` (um usuário factory), sem substituir o seeder de produção/homologação.

---

## 5. Validação MySQL 8.4 (evidência)

| Ambiente | O que foi validado | Estado |
|----------|-------------------|--------|
| **Implementação** | Correção `create_drafts`, reparo ampliado, testes `MysqlMigrationChainTest`, CI `mysql-migrations` | No repositório (commit em revisão) |
| **Teste local descartável** | `migrate:fresh` + cenário VPS simulado (BIGINT, só PK, migrations drafts/repair desregistradas) | **OK** — MySQL 8.4 (`nexshape_audit`, container `nexshape-mysql-migrate-audit`, porta 3308); `phpunit --testsuite=MySQL-Migrations` → **8 tests, 37 assertions, 0 failures** (2026-12-29) |
| **CI GitHub** | Job `mysql-migrations`: auditoria estática, `migrate:fresh`, `phpunit --testsuite=MySQL-Migrations` com `NEXSHAPE_REQUIRE_MYSQL_TESTS=1` | Aguarda push |
| **Homologação VPS** | Estado real documentado na §1; **não** foi executado `migrate` incremental neste banco (restrição operacional) | Pendente deploy + `php artisan migrate --force` após merge |
| **Produção** | Fora do escopo desta entrega | Sem alterações |

Ambiente descartável de referência:

```text
Container: nexshape-mysql-migrate-audit
Image:     mysql:8.4
Database:  nexshape_audit
Port:      3308→3306
```

Comandos:

```bash
php scripts/audit_migration_foreign_keys.php   # exit 0, 0 incompatibilidades
php artisan migrate:fresh --force              # exit 0, 261 migrations DONE
php artisan migrate --force                      # Nothing to migrate
vendor/bin/phpunit --testsuite=MySQL-Migrations  # com DB mysql + NEXSHAPE_REQUIRE_MYSQL_TESTS=1
```

Trecho confirmando `drafts`:

```text
2026_07_28_175902_create_drafts_table ................ DONE
2026_12_29_120000_repair_drafts_table_if_partial ..... DONE
```

Contagens SQL (instalação nova):

- `SELECT COUNT(*) FROM migrations` → **261**
- Tabelas em `information_schema` → **221**

PHPUnit: suite padrão (`composer test`) usa SQLite e **exclui** `MysqlMigrationChainTest`; testes MySQL obrigatórios rodam apenas via testsuite `MySQL-Migrations` (CI ou ambiente local com `DB_CONNECTION=mysql` e banco na allowlist `*ci*`, `*audit*`, `*test*`).

---

## 6. Recuperação do staging parcialmente migrado

Cenário **comprovado** na VPS: migration `drafts` falhou na FK, mas a tabela permanece com colunas e **somente** PRIMARY KEY; `users.id` INT UNSIGNED; `drafts.user_id` BIGINT UNSIGNED; FK e índices secundários ausentes; migrations subsequentes continuaram (249 registros vs 261 esperados no schema completo).

Procedimento recomendado (após backup — **sem** `migrate:fresh` global):

1. Backup do banco `nexshape_staging` (snapshot Coolify/volume).
2. `SELECT * FROM migrations WHERE migration LIKE '%drafts%';`
3. `SHOW CREATE TABLE drafts\G`, `SHOW INDEX FROM drafts;`
4. Deploy de imagem/commit com correções (código dentro da imagem de produção — ver §7).
5. `php artisan migrate --force` → aplica migrations pendentes; `repair_drafts` ajusta tipo, FK CASCADE, índices e UNIQUE se necessário.
6. Se houver `user_id` órfão ou pares `(user_id, identifier)` duplicados, a migration **falha com mensagem explícita** (dados não são apagados automaticamente).

**Não usar:** `SET FOREIGN_KEY_CHECKS=0` para mascarar incompatibilidade. **Não** `DROP TABLE drafts` na VPS sem decisão operacional explícita.

---

## 7. Imagem PHP, código Laravel e guards

| Camada | Como o código chega ao runtime |
|--------|--------------------------------|
| **Produção / imagem `docker/production/Dockerfile`** | `COPY --from=vendor /app` para `/var/www/html` — artefato **empacotado na imagem**, sem bind mount do repositório |
| **Staging (compose validado)** | Volumes nomeados Coolify/staging; **sem** bind mount de `backend/` no host (ver `docker/staging/validate-compose-config.py`) |
| **CI / testes locais** | Checkout do repositório + `composer install` |

Nova tag de imagem após merge (fora do escopo imediato deste pacote — sem rebuild nesta tarefa):

1. Build/push `nexshape-production-php:alpine-<SHA_CURTO>`.
2. Incluir tag em `docker/staging/validate-compose-config.py` → `ALLOWED_IMAGES`.
3. Atualizar `docker/env.staging.example` → `NEXSHAPE_PHP_IMAGE`.
4. Rodar `docker/staging/test-staging-ops.sh` / validação de compose.
5. Aplicar na VPS somente após checklist (sem alterar credenciais/`APP_KEY`/Coolify).

---

## 8. Artefatos entregues no repositório

| Artefato | Caminho |
|----------|---------|
| Correção `drafts` | `backend/database/migrations/2026_07_28_175902_create_drafts_table.php` |
| Reparo staging | `backend/database/migrations/2026_12_29_120000_repair_drafts_table_if_partial.php` |
| Auditoria estática | `backend/scripts/audit_migration_foreign_keys.php` |
| Testes regressão MySQL | `backend/tests/Feature/MysqlMigrationChainTest.php` |
| Seed CI mínimo | `backend/database/seeders/SyntheticSmokeSeeder.php` |
| CI MySQL 8.4 | `.github/workflows/backend-ci.yml` → job `mysql-migrations` |
| PHPUnit | `backend/phpunit.xml` — suite `MySQL-Migrations` separada do `composer test` |

---

## 9. Pendências e riscos residuais

| Item | Risco |
|------|--------|
| `migrate` incremental em `nexshape_staging` real | **Pendente** até deploy autorizado; reparo cobre estrutura, mas dados anômalos exigem correção manual |
| Colunas BIGINT “de usuário” sem FK | Baixo hoje; médio se alguém adicionar FK sem `unsignedInteger` |
| Testes Feature em SQLite `:memory:` | Não provam DDL MySQL — mitigado pelo job `mysql-migrations` |
| Migrations `DB::statement` only-MySQL | Baixo em dev SQLite; documentado |
| Upgrade futuro `users.id` → BIGINT | Alto impacto; fora do escopo |
| Bancos legados em produção | Validar em cópia sanitizada com `migrate` incremental antes de homologação VPS |

---

## 10. Aprovação

**Instalação nova em MySQL 8.4:** aprovada com base na reexecução local (261 migrations, 221 tabelas, testsuite `MySQL-Migrations` com simulação VPS e preservação de dados), sujeita à confirmação do job CI `mysql-migrations` no push.

**Homologação VPS (`nexshape_staging`):** estrutura parcial documentada na §1; correção aplicada apenas após deploy e `migrate` — **não aprovada** por auditoria remota até essa etapa.

---

## 11. Complemento 2026-12-30 — `prompt_version` e catálogo IA

**Causa raiz confirmada em `nexshape_staging`:** `ai_agent_registry.prompt_version` (`VARCHAR(30)`) rejeita `evolution-report-orchestrator:v2` (32 chars) sob MySQL 8.4 strict; `AiGovernanceSeeder` / `app:catalog:seed` para após ~23 agentes.

| Ação | Artefato |
|------|-----------|
| Migration incremental | `2026_12_30_140000_expand_ai_prompt_and_schema_version_columns.php` |
| Tabelas | `ai_agent_registry`, `ai_execution_logs`, `evolution_reports` → `prompt_version` / `schema_version` → `VARCHAR(128) NULL` |
| Teste de recuperação | `tests/Feature/MysqlCatalogSeedRecoveryTest.php` (suite `MySQL-Migrations`) |
| Evidência | `.pr-evidence/mysql-84-ai-prompt-version-recovery.md` |

Inventário atualizado pós-deploy desta migration: **264** arquivos / registros em `migrations`, **221** tabelas. Migrations históricas e strict mode inalterados.