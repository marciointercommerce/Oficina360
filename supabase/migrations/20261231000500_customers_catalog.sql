-- Fase 3, parte 1: colaboradores, clientes, veículos e catálogo.

create extension if not exists pg_trgm with schema extensions;

-- Busca sem acento e sem diferença de maiúsculas.
create function app.fold(p text) returns text language sql immutable set search_path = '' as $$
  select translate(lower(coalesce(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn')
$$;

create function app.is_valid_cpf(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s int; r int; n int; i int;
begin
  if p is null or p !~ '^[0-9]{11}$' or p ~ '^(.)\1{10}$' then return false; end if;
  foreach n in array array[9, 10] loop
    s := 0;
    for i in 1..n loop s := s + substr(p, i, 1)::int * (n + 2 - i); end loop;
    r := (s * 10) % 11 % 10;
    if r <> substr(p, n + 1, 1)::int then return false; end if;
  end loop;
  return true;
end $$;
create function app.is_valid_document(p text) returns boolean language sql immutable set search_path = '' as $$
  select app.is_valid_cpf(p) or app.is_valid_cnpj(p)
$$;
grant execute on function app.fold(text), app.is_valid_cpf(text), app.is_valid_document(text) to authenticated;

-- Tabela de oficina sem escrita direta: só leitura pela API, mudanças por função.
create function app.setup_function_table(p_table text, p_view_permission text) returns void
language plpgsql set search_path = '' as $$
begin
  execute format('alter table public.%I enable row level security', p_table);
  execute format('grant select on public.%I to authenticated', p_table);
  execute format('create policy tenant_select on public.%I for select to authenticated using (company_id in (select app.companies_with(%L)))', p_table, p_view_permission);
  execute format('create trigger audit after insert or update or delete on public.%I for each row execute function app.audit_row()', p_table);
  execute format('create trigger immutable_company before update on public.%I for each row execute function app.immutable_company()', p_table);
end $$;

-- ---------------------------------------------------------------------------
-- Colaboradores: quem trabalha na oficina, com ou sem acesso ao sistema.
-- ---------------------------------------------------------------------------
insert into public.permissions (code, module_code, name, is_write, sort_order) values
  ('employees.view','core','Ver colaboradores',false,8),('employees.create','core','Cadastrar colaboradores',true,8),
  ('employees.edit','core','Editar colaboradores',true,8),('employees.delete','core','Excluir colaboradores',true,8);
insert into public.role_template_permissions (template_code, permission_code) values
  ('admin','employees.view'),('admin','employees.create'),('admin','employees.edit'),('admin','employees.delete'),
  ('manager','employees.view'),('manager','employees.create'),('manager','employees.edit'),('manager','employees.delete'),
  ('receptionist','employees.view'),('mechanic','employees.view'),('tuner','employees.view'),('electrician','employees.view'),
  ('checker','employees.view'),('finance','employees.view');

create table public.employees (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  member_id uuid,
  name text not null check (length(btrim(name)) between 2 and 120),
  job_title text not null default '' check (length(job_title) <= 60),
  phone text check (length(phone) <= 20),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id),
  foreign key (company_id, member_id) references public.company_members (company_id, id) on delete restrict
);
create unique index employees_member_uq on public.employees (member_id) where member_id is not null;
select app.setup_tenant_table('employees', 'employees');

create function app.plan_limit(p_company uuid, p_limit text) returns bigint
language sql stable security definer set search_path = '' as $$
  select l.max_value from public.subscriptions s join public.plan_limits l on l.plan_id = s.plan_id and l.limit_code = p_limit
   where s.company_id = p_company
$$;

create function app.check_employee_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim bigint;
begin
  if not new.is_active or (tg_op = 'UPDATE' and old.is_active) then return new; end if;
  perform 1 from public.companies where id = new.company_id for update;
  lim := app.plan_limit(new.company_id, 'employees');
  if lim is not null and (select count(*) from public.employees where company_id = new.company_id and is_active and id <> new.id) >= lim then
    perform app.fail('plan_limit', format('O plano permite até %s colaboradores ativos.', lim));
  end if;
  return new;
end $$;
create trigger employee_limit before insert or update of is_active on public.employees
  for each row execute function app.check_employee_limit();

-- Quem entra na oficina já aparece como colaborador, se houver vaga no plano.
create function app.employee_for_member() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim bigint := app.plan_limit(new.company_id, 'employees');
begin
  if lim is null or (select count(*) from public.employees where company_id = new.company_id and is_active) < lim then
    insert into public.employees (company_id, member_id, name, job_title)
    select new.company_id, new.id,
      case when length(btrim(p.full_name)) >= 2 then btrim(p.full_name) else split_part(u.email, '@', 1) || ' (sem nome)' end, r.name
    from auth.users u left join public.profiles p on p.id = u.id, public.roles r where u.id = new.user_id and r.id = new.role_id;
  end if;
  return null;
end $$;
create trigger employee_for_member after insert on public.company_members
  for each row execute function app.employee_for_member();

create function app.my_employee(p_company uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.employees where company_id = p_company and member_id = app.my_member(p_company) and is_active
$$;

-- ---------------------------------------------------------------------------
-- Clientes e veículos
-- ---------------------------------------------------------------------------
create table public.customers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  name text not null check (length(btrim(name)) between 2 and 200),
  document text check (document is null or app.is_valid_document(document)),
  phone text check (length(phone) <= 20),
  whatsapp text check (length(whatsapp) <= 20),
  email text check (length(email) <= 254),
  postal_code text check (postal_code ~ '^[0-9]{8}$'),
  street text check (length(street) <= 200),
  street_number text check (length(street_number) <= 20),
  complement text check (length(complement) <= 100),
  district text check (length(district) <= 100),
  city text check (length(city) <= 100),
  state text check (state ~ '^[A-Z]{2}$'),
  notes text check (length(notes) <= 4000),
  archived_at timestamptz,
  search_text text generated always as (app.fold(name || ' ' || coalesce(document, '') || ' '
    || regexp_replace(coalesce(phone, '') || ' ' || coalesce(whatsapp, ''), '[^0-9 ]', '', 'g') || ' ' || coalesce(email, ''))) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id)
);
create unique index customers_document_uq on public.customers (company_id, document) where document is not null;
create index customers_name_ix on public.customers (company_id, name);
create index customers_search_ix on public.customers using gin (search_text extensions.gin_trgm_ops);
select app.setup_tenant_table('customers', 'customers');

create table public.vehicles (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid not null,
  plate text check (plate ~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'),   -- padrão antigo e Mercosul
  brand text not null check (length(btrim(brand)) between 2 and 60),
  model text not null check (length(btrim(model)) between 1 and 80),
  trim_level text check (length(trim_level) <= 80),
  model_year int check (model_year between 1900 and 2100),
  vin text check (vin ~ '^[A-HJ-NPR-Z0-9]{17}$'),
  engine text check (length(engine) <= 80),
  fuel text check (fuel in ('gasoline','ethanol','flex','diesel','cng','hybrid','electric','other')),
  odometer_km int check (odometer_km between 0 and 9999999),
  notes text check (length(notes) <= 4000),
  archived_at timestamptz,
  search_text text generated always as (app.fold(coalesce(plate, '') || ' ' || brand || ' ' || model || ' ' || coalesce(vin, ''))) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id),
  foreign key (company_id, customer_id) references public.customers (company_id, id) on delete restrict
);
create unique index vehicles_plate_uq on public.vehicles (company_id, plate) where plate is not null and archived_at is null;
create index vehicles_customer_ix on public.vehicles (company_id, customer_id);
create index vehicles_search_ix on public.vehicles using gin (search_text extensions.gin_trgm_ops);
select app.setup_tenant_table('vehicles', 'customers');

-- ---------------------------------------------------------------------------
-- Catálogo mestre (compartilhado) — nunca contém preço, custo ou fornecedor.
-- ---------------------------------------------------------------------------
create table public.item_categories (
  code text primary key check (code ~ '^[a-z_]+$'),
  name text not null,
  sort_order int not null default 0
);
alter table public.item_categories enable row level security;
grant select on public.item_categories to authenticated;
create policy reference_read on public.item_categories for select to authenticated using (true);
insert into public.item_categories (code, name, sort_order) values
  ('maintenance','Manutenção',10),('engine','Motor',20),('suspension','Suspensão e direção',30),('brakes','Freios',40),
  ('electrical','Elétrica',50),('transmission','Transmissão',60),('injection','Injeção eletrônica',70),('cooling','Arrefecimento',80),
  ('air_conditioning','Ar-condicionado',90),('exhaust','Escapamento',100),('diagnostics','Diagnóstico',110),
  ('performance','Preparação',120),('body','Carroceria e acabamento',130),('fluids','Fluidos e lubrificantes',140),('other','Outros',999);

create table public.master_items (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('service','part','product')),
  name text not null check (length(btrim(name)) between 3 and 160),
  description text not null default '' check (length(description) <= 2000),
  category_code text not null references public.item_categories(code),
  application text not null default '' check (length(application) <= 500),
  unit text not null default 'un' check (length(unit) between 1 and 10),
  procedure text not null default '' check (length(procedure) <= 8000),
  estimated_minutes int check (estimated_minutes between 1 and 60000),
  status text not null default 'active' check (status in ('active','archived')),
  search_text text generated always as (app.fold(name || ' ' || application)) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1
);
create unique index master_items_uq on public.master_items (kind, app.fold(name), app.fold(application));
create index master_items_search_ix on public.master_items using gin (search_text extensions.gin_trgm_ops);
create index on public.master_items (category_code);
alter table public.master_items enable row level security;
grant select on public.master_items to authenticated;
create policy master_read on public.master_items for select to authenticated
  using (status = 'active' or (select app.is_platform_admin()));
create trigger audit after insert or update or delete on public.master_items for each row execute function app.audit_row();
create trigger touch before update on public.master_items for each row execute function app.touch_row();

create table public.master_item_versions (
  item_id uuid not null references public.master_items(id) on delete cascade,
  version int not null,
  data jsonb not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  primary key (item_id, version)
);
alter table public.master_item_versions enable row level security;
grant select on public.master_item_versions to authenticated;
create policy platform_read on public.master_item_versions for select to authenticated using ((select app.is_platform_admin()));
create function app.snapshot_master_item() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.master_item_versions (item_id, version, data, created_by)
  values (new.id, new.version, to_jsonb(new) - array['search_text','created_at','updated_at','version','id'], auth.uid());
  return null;
end $$;
create trigger snapshot after insert or update on public.master_items for each row execute function app.snapshot_master_item();

-- ---------------------------------------------------------------------------
-- Catálogo da oficina: preços e ajustes são privados.
-- ---------------------------------------------------------------------------
create table public.catalog_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  master_item_id uuid references public.master_items(id) on delete restrict,
  master_version int,
  kind text not null check (kind in ('service','part','product')),
  code text check (length(btrim(code)) between 1 and 40),
  name text not null check (length(btrim(name)) between 3 and 160),
  description text not null default '' check (length(description) <= 2000),
  category_code text not null references public.item_categories(code),
  application text not null default '' check (length(application) <= 500),
  unit text not null default 'un' check (length(unit) between 1 and 10),
  procedure text not null default '' check (length(procedure) <= 8000),
  estimated_minutes int check (estimated_minutes between 1 and 60000),
  price_cents bigint check (price_cents between 0 and 100000000000),   -- null = ainda sem preço
  archived_at timestamptz,
  search_text text generated always as (app.fold(coalesce(code, '') || ' ' || name || ' ' || application)) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id)
);
create unique index catalog_items_code_uq on public.catalog_items (company_id, lower(code)) where code is not null;
create unique index catalog_items_master_uq on public.catalog_items (company_id, master_item_id) where master_item_id is not null;
create index catalog_items_name_ix on public.catalog_items (company_id, name);
create index catalog_items_search_ix on public.catalog_items using gin (search_text extensions.gin_trgm_ops);
create index on public.catalog_items (master_item_id);
create index on public.catalog_items (category_code);
select app.setup_tenant_table('catalog_items', 'catalog');

create table public.catalog_contributions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete restrict,
  kind text not null check (kind in ('service','part','product')),
  name text not null check (length(btrim(name)) between 3 and 160),
  description text not null default '' check (length(description) <= 2000),
  category_code text not null references public.item_categories(code),
  application text not null default '' check (length(application) <= 500),
  unit text not null default 'un' check (length(unit) between 1 and 10),
  procedure text not null default '' check (length(procedure) <= 8000),
  estimated_minutes int check (estimated_minutes between 1 and 60000),
  status text not null default 'pending' check (status in ('pending','changes_requested','approved','rejected')),
  review_note text not null default '' check (length(review_note) <= 1000),
  master_item_id uuid references public.master_items(id) on delete restrict,
  created_by uuid,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1
);
create index on public.catalog_contributions (company_id, created_at desc);
create index on public.catalog_contributions (status, created_at);
create index on public.catalog_contributions (master_item_id);
create index on public.catalog_contributions (category_code);
select app.setup_function_table('catalog_contributions', 'catalog.view');
create trigger touch before update on public.catalog_contributions for each row execute function app.touch_row();
create policy platform_read on public.catalog_contributions for select to authenticated using ((select app.is_platform_admin()));

create function public.find_similar_items(p_name text)
returns table (id uuid, name text, application text, kind text, score real)
language sql stable security definer set search_path = '' as $$
  select m.id, m.name, m.application, m.kind, extensions.similarity(app.fold(m.name), app.fold(p_name))
  from public.master_items m
  where auth.uid() is not null and m.status = 'active' and extensions.similarity(app.fold(m.name), app.fold(p_name)) >= 0.35
  order by 5 desc, m.name limit 5
$$;

-- p_id nulo cria; preenchido reenvia uma sugestão para a qual pediram ajustes.
create function public.submit_contribution(p_company uuid, p_id uuid, p_kind text, p_name text, p_category text,
  p_description text, p_application text, p_unit text, p_procedure text, p_minutes int) returns uuid
language plpgsql security definer set search_path = '' as $$
declare cid uuid;
begin
  perform app.require(p_company, 'catalog.create');
  if exists (select 1 from public.master_items where kind = p_kind and status = 'active'
              and app.fold(name) = app.fold(btrim(p_name)) and app.fold(application) = app.fold(btrim(p_application))) then
    perform app.fail('duplicate', 'Este item já existe no catálogo mestre. Você pode importá-lo.');
  end if;
  if p_id is null then
    if (select count(*) from public.catalog_contributions where company_id = p_company and status = 'pending') >= 50 then
      perform app.fail('too_many', 'Há 50 sugestões aguardando análise. Espere a revisão antes de enviar outras.');
    end if;
    insert into public.catalog_contributions (company_id, kind, name, category_code, description, application, unit, procedure, estimated_minutes, created_by)
    values (p_company, p_kind, btrim(p_name), p_category, btrim(p_description), btrim(p_application), btrim(p_unit), btrim(p_procedure), p_minutes, auth.uid())
    returning id into cid;
  else
    update public.catalog_contributions set kind = p_kind, name = btrim(p_name), category_code = p_category, description = btrim(p_description),
      application = btrim(p_application), unit = btrim(p_unit), procedure = btrim(p_procedure), estimated_minutes = p_minutes, status = 'pending'
    where id = p_id and company_id = p_company and status = 'changes_requested' returning id into cid;
    if cid is null then perform app.fail('not_found', 'Esta sugestão não está aguardando ajustes.'); end if;
  end if;
  return cid;
end $$;

-- p_master preenchido: a sugestão é duplicada e aponta para o item já existente.
create function public.platform_review_contribution(p_id uuid, p_decision text, p_note text, p_master uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.catalog_contributions; mid uuid := p_master;
begin
  perform app.require_platform(array['owner','admin']);
  select * into c from public.catalog_contributions where id = p_id for update;
  if not found or c.status <> 'pending' then perform app.fail('not_found', 'Esta sugestão não está pendente.'); end if;
  if p_decision not in ('approved','rejected','changes_requested') then perform app.fail('invalid', 'Decisão inválida.'); end if;
  if p_decision <> 'approved' and length(btrim(coalesce(p_note, ''))) < 3 then
    perform app.fail('invalid', 'Explique o motivo para a oficina.');
  end if;
  if p_decision = 'approved' then
    if mid is null then
      begin
        insert into public.master_items (kind, name, description, category_code, application, unit, procedure, estimated_minutes)
        values (c.kind, c.name, c.description, c.category_code, c.application, c.unit, c.procedure, c.estimated_minutes) returning id into mid;
      exception when unique_violation then
        perform app.fail('duplicate', 'Já existe um item igual no catálogo mestre.');
      end;
    elsif not exists (select 1 from public.master_items where id = mid) then
      perform app.fail('not_found', 'Item do catálogo mestre não encontrado.');
    end if;
  else mid := null;
  end if;
  update public.catalog_contributions set status = p_decision, review_note = btrim(coalesce(p_note, '')), master_item_id = mid,
    reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
  return mid;
end $$;

create function public.platform_save_master_item(p_id uuid, p_version int, p_kind text, p_name text, p_category text, p_description text,
  p_application text, p_unit text, p_procedure text, p_minutes int, p_status text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare mid uuid;
begin
  perform app.require_platform(array['owner','admin']);
  if p_id is null then
    insert into public.master_items (kind, name, category_code, description, application, unit, procedure, estimated_minutes)
    values (p_kind, btrim(p_name), p_category, btrim(p_description), btrim(p_application), btrim(p_unit), btrim(p_procedure), p_minutes)
    returning id into mid;
  else
    update public.master_items set kind = p_kind, name = btrim(p_name), category_code = p_category, description = btrim(p_description),
      application = btrim(p_application), unit = btrim(p_unit), procedure = btrim(p_procedure), estimated_minutes = p_minutes, status = p_status
    where id = p_id and version = p_version returning id into mid;
    if mid is null then perform app.fail('conflict', 'Outra pessoa alterou este item. Recarregue e tente de novo.'); end if;
  end if;
  return mid;
exception when unique_violation then
  raise exception 'Já existe um item igual no catálogo mestre.' using errcode = 'P0001', hint = 'duplicate';
end $$;

-- Importa sem preço: cada oficina define o seu. Repetir a importação não duplica.
create function public.import_master_items(p_company uuid, p_items uuid[]) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform app.require(p_company, 'catalog.create');
  if coalesce(cardinality(p_items), 0) not between 1 and 500 then perform app.fail('invalid', 'Selecione de 1 a 500 itens.'); end if;
  insert into public.catalog_items (company_id, master_item_id, master_version, kind, name, description, category_code, application, unit, procedure, estimated_minutes)
  select p_company, m.id, m.version, m.kind, m.name, m.description, m.category_code, m.application, m.unit, m.procedure, m.estimated_minutes
  from public.master_items m where m.id = any (p_items) and m.status = 'active'
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

grant execute on function public.find_similar_items(text),
  public.submit_contribution(uuid,uuid,text,text,text,text,text,text,text,int),
  public.platform_review_contribution(uuid,text,text,uuid),
  public.platform_save_master_item(uuid,int,text,text,text,text,text,text,text,int,text),
  public.import_master_items(uuid,uuid[]) to authenticated;
