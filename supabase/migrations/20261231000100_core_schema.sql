-- Oficina 360 — fundação: esquema central (empresas, planos, papéis, auditoria).
-- Convenções em docs/DATABASE.md.

-- ---------------------------------------------------------------------------
-- Negar por padrão. O Supabase concede tudo a anon/authenticated em objetos
-- novos do schema public; aqui cada concessão passa a ser explícita.
-- ---------------------------------------------------------------------------
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on functions from anon, authenticated;
alter default privileges for role postgres revoke execute on functions from public;

-- Funções internas ficam em "app", que NÃO é exposto pela API.
create schema app;
grant usage on schema app to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------
create function app.touch_row() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  new.version := old.version + 1;
  return new;
end $$;

create function app.immutable_company() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.company_id is distinct from old.company_id then
    raise exception 'O registro não pode mudar de empresa.' using errcode = '42501', hint = 'company_immutable';
  end if;
  return new;
end $$;

create function app.normalize_cnpj(p text) returns text
language sql immutable set search_path = '' as $$
  select upper(regexp_replace(coalesce(p, ''), '[./\s-]', '', 'g'))
$$;

-- Aceita o CNPJ numérico e o alfanumérico (em emissão desde julho de 2026).
-- Valor de cada caractere = ASCII - 48; módulo 11.
create function app.is_valid_cnpj(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  w constant int[] := array[6,5,4,3,2,9,8,7,6,5,4,3,2];
  s int; r int; n int; i int;
begin
  if p is null or p !~ '^[0-9A-Z]{12}[0-9]{2}$' or p ~ '^(.)\1{13}$' then
    return false;
  end if;
  foreach n in array array[12, 13] loop
    s := 0;
    for i in 1..n loop
      s := s + (ascii(substr(p, i, 1)) - 48) * w[13 - n + i];
    end loop;
    r := s % 11;
    r := case when r < 2 then 0 else 11 - r end;
    if r <> substr(p, n + 1, 1)::int then return false; end if;
  end loop;
  return true;
end $$;

-- ---------------------------------------------------------------------------
-- Módulos, permissões e planos (dados de referência da plataforma)
-- ---------------------------------------------------------------------------
create table public.modules (
  code text primary key check (code ~ '^[a-z_]+$'),
  name text not null,
  description text not null default '',
  is_core boolean not null default false,       -- sempre ligado, não depende de plano
  is_released boolean not null default false,   -- funcionalidade já entregue? controla exibição
  sort_order int not null default 0
);

create table public.permissions (
  code text primary key check (code ~ '^[a-z_]+\.[a-z_]+$'),
  module_code text not null references public.modules(code),
  name text not null,
  is_write boolean not null,                    -- escrita é bloqueada em empresa somente leitura
  sort_order int not null default 0
);

create table public.plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z_]+$'),
  name text not null,
  description text not null default '',
  price_monthly_cents bigint check (price_monthly_cents >= 0),  -- null = preço ainda não definido
  price_yearly_cents bigint check (price_yearly_cents >= 0),
  trial_days int not null default 14 check (trial_days between 0 and 365),
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1
);

create table public.plan_modules (
  plan_id uuid not null references public.plans(id) on delete cascade,
  module_code text not null references public.modules(code),
  primary key (plan_id, module_code)
);

create table public.plan_limits (
  plan_id uuid not null references public.plans(id) on delete cascade,
  limit_code text not null check (limit_code in ('users','employees','service_orders_month','storage_mb')),
  max_value bigint check (max_value >= 0),      -- null = ilimitado
  primary key (plan_id, limit_code)
);

-- ---------------------------------------------------------------------------
-- Pessoas
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '' check (length(full_name) <= 120),
  phone text check (length(phone) <= 20),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1
);

create function app.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'full_name', ''), 120));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function app.handle_new_user();

create table public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete restrict,
  role text not null check (role in ('owner','admin','support')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Empresas (tenants)
-- ---------------------------------------------------------------------------
create table public.companies (
  id uuid primary key default gen_random_uuid(),
  cnpj text not null unique check (app.is_valid_cnpj(cnpj)),
  legal_name text not null check (length(btrim(legal_name)) between 2 and 200),
  trade_name text not null check (length(btrim(trade_name)) between 2 and 200),
  responsible_name text not null default '' check (length(responsible_name) <= 120),
  email text check (length(email) <= 254),
  phone text check (length(phone) <= 20),
  postal_code text check (postal_code ~ '^[0-9]{8}$'),
  street text check (length(street) <= 200),
  street_number text check (length(street_number) <= 20),
  complement text check (length(complement) <= 100),
  district text check (length(district) <= 100),
  city text check (length(city) <= 100),
  state text check (state ~ '^[A-Z]{2}$'),
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1
);

create table public.company_settings (
  company_id uuid primary key references public.companies(id) on delete restrict,
  timezone text not null default 'America/Sao_Paulo' check (length(timezone) <= 64),
  updated_at timestamptz not null default now(),
  version int not null default 1
);

create table public.subscriptions (
  company_id uuid primary key references public.companies(id) on delete restrict,
  plan_id uuid not null references public.plans(id),
  status text not null check (status in ('trialing','active','past_due','canceled')),
  billing_cycle text not null default 'monthly' check (billing_cycle in ('monthly','yearly')),
  trial_ends_at timestamptz,
  current_period_end timestamptz,
  grace_days int not null default 7 check (grace_days between 0 and 90),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  check (status <> 'trialing' or trial_ends_at is not null),
  check (status not in ('past_due','canceled') or current_period_end is not null)
);
create index on public.subscriptions (plan_id);

create table public.company_module_overrides (
  company_id uuid not null references public.companies(id) on delete restrict,
  module_code text not null references public.modules(code),
  enabled boolean not null,
  created_at timestamptz not null default now(),
  primary key (company_id, module_code)
);

-- ---------------------------------------------------------------------------
-- Papéis, vínculos e convites
-- As chaves estrangeiras compostas (company_id, x_id) tornam impossível, no
-- próprio banco, ligar registros de empresas diferentes.
-- ---------------------------------------------------------------------------
create table public.role_templates (
  code text primary key,
  name text not null,
  is_owner boolean not null default false,
  sort_order int not null default 0
);
create table public.role_template_permissions (
  template_code text not null references public.role_templates(code) on delete cascade,
  permission_code text not null references public.permissions(code) on delete cascade,
  primary key (template_code, permission_code)
);

create table public.roles (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  template_code text references public.role_templates(code),
  name text not null check (length(btrim(name)) between 2 and 60),
  is_owner boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id)
);
create unique index roles_name_uq on public.roles (company_id, lower(name));
create unique index roles_owner_uq on public.roles (company_id) where is_owner;

create table public.role_permissions (
  company_id uuid not null,
  role_id uuid not null,
  permission_code text not null references public.permissions(code) on delete cascade,
  primary key (role_id, permission_code),
  foreign key (company_id, role_id) references public.roles (company_id, id) on delete cascade
);
create index on public.role_permissions (company_id);

create table public.company_members (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  role_id uuid not null,
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, user_id),
  unique (company_id, id),
  foreign key (company_id, role_id) references public.roles (company_id, id) on delete restrict
);
create index on public.company_members (user_id);
create index on public.company_members (company_id, role_id);

-- Exceções individuais: concedem ou negam uma permissão a uma pessoa.
create table public.member_permissions (
  company_id uuid not null,
  member_id uuid not null,
  permission_code text not null references public.permissions(code) on delete cascade,
  granted boolean not null,
  primary key (member_id, permission_code),
  foreign key (company_id, member_id) references public.company_members (company_id, id) on delete cascade
);
create index on public.member_permissions (company_id);

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  email text not null check (email = lower(email) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 254),
  role_id uuid not null,
  token_hash text not null unique,              -- só o hash; o token é exibido uma única vez
  invited_by uuid,
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (company_id, role_id) references public.roles (company_id, id) on delete cascade
);
create unique index invitations_pending_uq on public.invitations (company_id, email)
  where accepted_at is null and revoked_at is null;
create index on public.invitations (company_id, role_id);

-- ---------------------------------------------------------------------------
-- Auditoria (somente inclusão)
-- ---------------------------------------------------------------------------
create table public.audit_log (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default now(),
  company_id uuid,
  actor_id uuid,                 -- null = operação do sistema
  action text not null check (action in ('insert','update','delete')),
  table_name text not null,
  record_key jsonb not null,
  old_data jsonb,
  new_data jsonb
);
create index on public.audit_log (company_id, id desc);

create function app.audit_immutable() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'A auditoria não pode ser alterada.' using errcode = '42501', hint = 'audit_immutable';
end $$;
create trigger audit_no_change before update or delete on public.audit_log
  for each row execute function app.audit_immutable();
create trigger audit_no_truncate before truncate on public.audit_log
  for each statement execute function app.audit_immutable();

-- Registra apenas os campos alterados. Segredos nunca entram na trilha.
create function app.audit_row() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  hidden constant text[] := array['token_hash'];
  noise constant text[] := array['updated_at','version'];
  o jsonb; n jsonb; full_row jsonb; cid uuid; k jsonb;
begin
  -- Os perfis padrão de uma oficina nova são iguais para todas: não geram ~150 linhas de ruído.
  if tg_table_name in ('roles','role_permissions') and current_setting('app.seeding_roles', true) = 'on' then
    return null;
  end if;
  if tg_op <> 'INSERT' then o := to_jsonb(old) - hidden; end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new) - hidden; end if;
  full_row := coalesce(n, o);
  cid := case when tg_table_name = 'companies' then (full_row ->> 'id')::uuid
              else (full_row ->> 'company_id')::uuid end;
  select coalesce(jsonb_object_agg(key, value), '{}') into k from jsonb_each(full_row)
   where key in ('id','role_id','member_id','permission_code','module_code','plan_id','user_id','limit_code')
     and (key = 'id' or not full_row ? 'id');
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(e.key, e.value), jsonb_object_agg(e.key, o -> e.key) into n, o
      from jsonb_each(n) e where e.value is distinct from o -> e.key and e.key <> all (noise);
    if n is null then return null; end if;
  end if;
  insert into public.audit_log (company_id, actor_id, action, table_name, record_key, old_data, new_data)
  values (cid, auth.uid(), lower(tg_op), tg_table_name, k, o, n);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['plans','plan_modules','plan_limits','platform_admins','companies','company_settings',
    'subscriptions','company_module_overrides','roles','role_permissions','company_members','member_permissions','invitations'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function app.audit_row()', t);
  end loop;
  foreach t in array array['plans','profiles','companies','company_settings','subscriptions','roles','company_members'] loop
    execute format('create trigger touch before update on public.%I for each row execute function app.touch_row()', t);
  end loop;
  foreach t in array array['company_settings','subscriptions','company_module_overrides','roles','role_permissions',
    'company_members','member_permissions','invitations'] loop
    execute format('create trigger immutable_company before update on public.%I for each row execute function app.immutable_company()', t);
  end loop;
end $$;
