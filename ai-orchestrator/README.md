# AI Orchestrator (reservado)

Pasta reservada para orquestracao de IA **fora** do monolito Laravel, se/quando fizer sentido extrair.

## Estado atual

- **Producao hoje:** logica de IA no `backend/` (jobs, servicos, APIs).
- **Contratos e prompts:** `ai-agents/` (markdown por agente).
- **Este diretorio:** ainda sem codigo; use apenas apos definir arquitetura (worker Laravel, servico dedicado, fila, etc.).

## Antes de implementar aqui

1. Documentar o criterio de extracao (carga, latencia, deploy independente).
2. Alinhar com o [Orchestrator](../ai-agents/orchestrator.md) e regras em [ai-agents/README.md](../ai-agents/README.md).
3. Manter `clinic_id`, planos (Free/Premium) e auditoria equivalentes ao backend.
