# Banco de dados

PostgreSQL 17. Migrações em `supabase/migrations`, aplicadas em ordem.

## Schemas
- `public`: tabelas e funções da API. Tudo com RLS.
- `app`: funções internas (autorização, auditoria). Não é exposto pela API.

## Tabelas da fundação

| Grupo | Tabelas |
|---|---|
| Plataforma | `modules`, `permissions`, `plans`, `plan_modules`, `plan_limits`, `platform_admins`, `role_templates`, `role_template_permissions` |
| Oficina | `companies` (CNPJ único), `company_settings`, `subscriptions`, `company_module_overrides` |
| Acesso | `profiles`, `roles`, `role_permissions`, `company_members`, `member_permissions`, `invitations` |
| Equipe e clientes | `employees`, `customers`, `vehicles` |
| Catálogo | `item_categories`, `master_items`, `master_item_versions`, `catalog_contributions` (compartilhados, sem preço); `catalog_items` (da oficina) |
| OS | `service_orders`, `service_order_items`, `service_checks`, `service_order_history`, `service_order_photos`, `order_counters` |
| Auditoria | `audit_log` (somente inclusão) |

```
companies ─┬─ subscriptions ── plans ─┬─ plan_modules
           ├─ company_module_overrides └─ plan_limits
           ├─ roles ── role_permissions ── permissions ── modules
           ├─ company_members ── member_permissions
           └─ invitations
auth.users ── profiles / company_members / platform_admins
```

Acesso efetivo = vínculo ativo **e** módulo ligado **e** situação da assinatura **e** (dono, ou exceção individual, ou perfil).

## Situação da oficina (`app.company_access`)

| Resultado | Quando |
|---|---|
| `full` | teste válido, ativa, em atraso dentro da tolerância, ou cancelada com período pago |
| `read_only` | teste vencido, atraso além da tolerância, cancelada e vencida |
| `blocked` | empresa suspensa |

## Ordem de serviço

```
quote ─► awaiting_approval ─► approved ─► in_progress ⇄ awaiting_check ─► finished ─► delivered
   └────────(aprovação)──────────┘   ⇅ waiting_parts                        └─► in_progress (reabertura)
Qualquer situação aberta ─► canceled, com motivo
```

- As tabelas de OS só mudam pelas funções; não há escrita direta.
- `in_progress` ⇄ `awaiting_check` é automático, pelo andamento dos serviços.
- Finalizar exige todos os serviços conferidos e valor até o aprovado pelo cliente. Se o valor subir, é preciso nova aprovação.
- O preço é copiado para o item: reajustar o catálogo não altera OS existente. Preço abaixo da tabela e desconto exigem `service_orders.approve`.
- Quem executou não aprova o próprio serviço, salvo com `service_orders.authorize_self_check` e justificativa, que fica em `service_checks`. Vale também o vínculo do momento da execução (`executor_member_id`).
- `id` de OS e item é gerado no aparelho, e reenviar não duplica. As funções recebem a `version` que a pessoa estava vendo.
- Fotos: bucket privado `os-photos`, caminho `<empresa>/<OS>/<arquivo>`, até 5 MB, com o limite do plano conferido no envio.

## Receita: nova tabela de oficina

```sql
create table public.customers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  name text not null check (length(btrim(name)) between 2 and 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id)              -- permite FK composta
);
create index on public.customers (company_id, name);
select app.setup_tenant_table('customers', 'customers');
```

`setup_tenant_table(tabela, prefixo)` liga o RLS e cria políticas (`prefixo.view/create/edit/delete`), concessões, auditoria, controle de versão e trava de `company_id`.

Referência entre tabelas de oficina é sempre composta, para o próprio banco impedir ligação cruzada:

```sql
foreign key (company_id, customer_id) references public.customers (company_id, id)
```

Para tabela que só muda por função, use `app.setup_function_table('tabela', 'permissao.view')`.

Também:
- Dinheiro em centavos, `bigint`. Nunca `float`.
- Operação com regra (aprovar, conferir, baixar estoque, pagar) é função, sem escrita direta. Comece por `app.require(empresa, 'permissao')`, use `security definer set search_path = ''` e, ao final, `revoke execute ... from public, anon` e `grant ... to authenticated`.
- Ao travar linhas, trave a empresa primeiro, para evitar impasse entre transações.
- Ao entregar o módulo: `update public.modules set is_released = true where code = '...'`.
- Alinhe os dados pessoais novos com a seção LGPD de SECURITY.md.

## Funções da API

| Quem | Funções |
|---|---|
| Visitante | `invitation_preview` |
| Autenticado | `my_context`, `accept_invitation` |
| Oficina | `list_members`, `create_invitation`, `revoke_invitation`, `update_member`, `set_member_permission`, `save_role`, `delete_role` |
| Catálogo | `find_similar_items`, `submit_contribution`, `import_master_items`, `platform_review_contribution`, `platform_save_master_item` |
| OS | `create_service_order`, `update_service_order`, `save_order_item`, `delete_order_item`, `set_order_discount`, `approve_order`, `set_order_status`, `execute_service`, `check_service`, `add_order_photo`, `delete_order_photo`, `list_service_orders`, `service_order_counts` |
| Administração | `platform_companies`, `platform_create_company`, `platform_update_company`, `platform_set_company_status`, `platform_set_subscription`, `platform_set_module` |

Erros de negócio usam o código `P0001`, com mensagem em português e identificador estável em `hint`.
