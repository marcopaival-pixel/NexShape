# NexShape — Relatório de auditoria de migrations (MySQL 8.4)

**Data:** 2025-12-29  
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
| `2026_12_29_120000_repair_drafts_table_if_partial.php` | Recuperação staging com `user_id` BIGINT ou FK ausente | **Operacional** | Nova migration (no-op se schema já OK) |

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

## 5. Validação MySQL 8.4 (evidência local)

Ambiente descartável:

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
```

Trecho confirmando `drafts`:

```text
2026_07_28_175902_create_drafts_table ................ DONE
2026_12_29_120000_repair_drafts_table_if_partial ..... DONE
```

Contagens SQL:

- `SELECT COUNT(*) FROM migrations` → **261**
- Tabelas em `information_schema` → **221**

PHPUnit grupo `mysql` (`MysqlMigrationChainTest`) adicionado; execução local requer `composer install` (dev) com `vendor/bin/phpunit`. Job **mysql-migrations** em `.github/workflows/backend-ci.yml` roda a cadeia + auditoria + testes no GitHub.

---

## 6. Recuperação do staging parcialmente migrado

Cenário reportado: migration `drafts` **falhou** → em MySQL o `CREATE TABLE` inteiro é revertido; **não** deve constar em `migrations` nem existir tabela `drafts`.

Se houver estado anômalo (tabela manual, coluna BIGINT):

1. Backup do banco `nexshape_staging` (snapshot Coolify/volume — **sem** `migrate:fresh` global).
2. Verificar: `SELECT * FROM migrations WHERE migration LIKE '%drafts%';`
3. Verificar: `SHOW CREATE TABLE drafts\G` (se existir).
4. Deploy da imagem/commit com as correções.
5. `php artisan migrate --force` (aplica correção + `repair_drafts` se necessário).
6. Se `drafts` existir só com schema errado e migration não registrada: após backup, `DROP TABLE drafts;` e novo `migrate` — ou confiar em `2026_12_29_120000_repair_drafts_table_if_partial.php`.

**Não usar:** `SET FOREIGN_KEY_CHECKS=0` para mascarar incompatibilidade.

---

## 7. Atualização de imagem PHP e guards

Esta entrega é **só código de migrations/CI/docs**. A imagem `alpine-e0cadb9` permanece válida; o backend monta código do repositório no container.

Para nova tag após merge:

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

---

## 9. Pendências e riscos residuais

| Item | Risco |
|------|--------|
| Colunas BIGINT “de usuário” sem FK | Baixo hoje; médio se alguém adicionar FK sem `unsignedInteger` |
| Testes Feature ainda em SQLite `:memory:` | Não provam DDL MySQL — mitigado pelo job `mysql-migrations` |
| Migrations `DB::statement` only-MySQL | Baixo em dev SQLite; documentado |
| Upgrade futuro `users.id` → BIGINT | Alto impacto; fora do escopo (explicitamente evitado) |
| Bancos legados em produção | Validar em cópia sanitizada com `migrate` incremental antes de homologação VPS |

---

## 10. Aprovação

**Homologação de migrations em MySQL 8.4 (instalação nova):** aprovada com base na execução local descrita na §5, sujeita à confirmação do job CI `mysql-migrations` no push deste commit.