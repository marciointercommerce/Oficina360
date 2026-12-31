-- Fase 3, parte 2: ordens de serviço, execução, conferência e fotos.
-- Nenhuma tabela aqui aceita escrita direta: o fluxo é garantido pelas funções.

create table public.order_counters (
  company_id uuid primary key references public.companies(id) on delete restrict,
  last_number bigint not null default 0
);
alter table public.order_counters enable row level security;   -- sem política: invisível pela API

create table public.service_orders (
  id uuid primary key,                          -- gerado no aparelho: reenviar não duplica
  company_id uuid not null references public.companies(id) on delete restrict,
  number bigint not null,
  customer_id uuid not null,
  vehicle_id uuid,                              -- nulo: serviço em peça avulsa
  status text not null default 'quote' check (status in ('quote','awaiting_approval','approved','waiting_parts',
    'in_progress','awaiting_check','finished','delivered','canceled')),
  odometer_km int check (odometer_km between 0 and 9999999),
  entered_at timestamptz not null default now(),
  promised_at timestamptz,
  complaint text not null default '' check (length(complaint) <= 4000),
  diagnosis text not null default '' check (length(diagnosis) <= 8000),
  notes text not null default '' check (length(notes) <= 4000),
  subtotal_cents bigint not null default 0,
  discount_cents bigint not null default 0 check (discount_cents >= 0),
  total_cents bigint generated always as (subtotal_cents - discount_cents) stored,
  approved_total_cents bigint,
  approved_at timestamptz,
  approved_by_name text check (length(approved_by_name) <= 120),
  approval_method text check (approval_method in ('in_person','phone','whatsapp','email')),
  finished_at timestamptz,
  delivered_at timestamptz,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id),
  unique (company_id, number),
  check (discount_cents <= subtotal_cents),
  foreign key (company_id, customer_id) references public.customers (company_id, id) on delete restrict,
  foreign key (company_id, vehicle_id) references public.vehicles (company_id, id) on delete restrict
);
create index on public.service_orders (company_id, status, number desc);
create index on public.service_orders (company_id, customer_id);
create index on public.service_orders (company_id, vehicle_id);
create index on public.service_orders (company_id, created_at);
select app.setup_function_table('service_orders', 'service_orders.view');
create trigger touch before update on public.service_orders for each row execute function app.touch_row();

create table public.service_order_items (
  id uuid primary key,
  company_id uuid not null,
  order_id uuid not null,
  kind text not null check (kind in ('service','part','product')),
  catalog_item_id uuid,
  description text not null check (length(btrim(description)) between 2 and 300),
  unit text not null default 'un' check (length(unit) between 1 and 10),
  quantity numeric(12,3) not null check (quantity > 0),
  unit_price_cents bigint not null check (unit_price_cents between 0 and 100000000000),   -- cópia do momento
  total_cents bigint generated always as (round(quantity * unit_price_cents)::bigint) stored,
  executor_id uuid,
  exec_status text check (exec_status in ('pending','in_progress','done','rework','approved')),
  started_at timestamptz,
  completed_at timestamptz,
  executor_member_id uuid,                       -- acesso do executor no momento da execução
  completed_by uuid,                             -- vínculo que registrou a conclusão
  exec_notes text not null default '' check (length(exec_notes) <= 4000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1,
  unique (company_id, id),
  check ((kind = 'service') = (exec_status is not null)),
  check (kind = 'service' or executor_id is null),
  check (exec_status in ('pending') or exec_status is null or executor_id is not null),
  foreign key (company_id, order_id) references public.service_orders (company_id, id) on delete restrict,
  foreign key (company_id, catalog_item_id) references public.catalog_items (company_id, id) on delete restrict,
  foreign key (company_id, executor_id) references public.employees (company_id, id) on delete restrict,
  foreign key (company_id, completed_by) references public.company_members (company_id, id) on delete restrict
);
create index on public.service_order_items (company_id, order_id);
create index on public.service_order_items (company_id, catalog_item_id);
create index on public.service_order_items (company_id, executor_id);
create index on public.service_order_items (company_id, completed_by);
select app.setup_function_table('service_order_items', 'service_orders.view');
create trigger touch before update on public.service_order_items for each row execute function app.touch_row();

create table public.service_checks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  order_id uuid not null,
  item_id uuid not null,
  executor_id uuid not null,
  checker_id uuid not null,                      -- vínculo de quem conferiu
  result text not null check (result in ('approved','rejected')),
  notes text not null default '' check (length(notes) <= 2000),
  self_check_reason text check (length(btrim(self_check_reason)) >= 5),   -- exceção autorizada
  created_at timestamptz not null default now(),
  foreign key (company_id, order_id) references public.service_orders (company_id, id) on delete restrict,
  foreign key (company_id, item_id) references public.service_order_items (company_id, id) on delete restrict,
  foreign key (company_id, executor_id) references public.employees (company_id, id) on delete restrict,
  foreign key (company_id, checker_id) references public.company_members (company_id, id) on delete restrict
);
create index on public.service_checks (company_id, order_id);
create index on public.service_checks (company_id, item_id);
create index on public.service_checks (company_id, executor_id);
create index on public.service_checks (company_id, checker_id);
select app.setup_function_table('service_checks', 'service_orders.view');

create table public.service_order_history (
  id bigint generated always as identity primary key,
  company_id uuid not null,
  order_id uuid not null,
  from_status text,
  to_status text not null,
  note text not null default '' check (length(note) <= 1000),
  actor_id uuid,
  actor_name text not null default '',
  created_at timestamptz not null default now(),
  foreign key (company_id, order_id) references public.service_orders (company_id, id) on delete restrict
);
create index on public.service_order_history (company_id, order_id, id);
alter table public.service_order_history enable row level security;
grant select on public.service_order_history to authenticated;
create policy tenant_select on public.service_order_history for select to authenticated
  using (company_id in (select app.companies_with('service_orders.view')));

create table public.service_order_photos (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  order_id uuid not null,
  item_id uuid,
  path text not null unique,
  caption text not null default '' check (length(caption) <= 200),
  created_by uuid,
  created_at timestamptz not null default now(),
  foreign key (company_id, order_id) references public.service_orders (company_id, id) on delete restrict,
  foreign key (company_id, item_id) references public.service_order_items (company_id, id) on delete restrict
);
create index on public.service_order_photos (company_id, order_id);
create index on public.service_order_photos (company_id, item_id);
select app.setup_function_table('service_order_photos', 'service_orders.view');

-- ---------------------------------------------------------------------------
-- Apoio
-- ---------------------------------------------------------------------------
create function app.log_status(o public.service_orders, p_from text, p_to text, p_note text) returns void
language sql security definer set search_path = '' as $$
  insert into public.service_order_history (company_id, order_id, from_status, to_status, note, actor_id, actor_name)
  values (o.company_id, o.id, p_from, p_to, btrim(coalesce(p_note, '')), auth.uid(),
    coalesce((select full_name from public.profiles where id = auth.uid()), ''))
$$;

-- Trava a OS, confere permissão e (se informada) a versão que a pessoa estava vendo.
create function app.lock_order(p_order uuid, p_permission text, p_version int default null) returns public.service_orders
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders;
begin
  select * into o from public.service_orders where id = p_order;
  perform app.require(o.company_id, p_permission);
  select * into o from public.service_orders where id = p_order for update;
  if p_version is not null and p_version <> o.version then
    perform app.fail('conflict', 'Outra pessoa alterou esta OS. Recarregue e tente de novo.');
  end if;
  return o;
end $$;

create function app.require_open(o public.service_orders) returns void
language plpgsql set search_path = '' as $$
begin
  if o.status in ('finished','delivered','canceled') then
    perform app.fail('order_closed', 'Esta OS está encerrada. Reabra para alterar.');
  end if;
end $$;

create function app.recalc_order(p_order uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s bigint;
begin
  select coalesce(sum(total_cents), 0) into s from public.service_order_items where order_id = p_order;
  if s < (select discount_cents from public.service_orders where id = p_order) then
    perform app.fail('invalid', 'O desconto ficaria maior que o valor da OS. Reduza o desconto primeiro.');
  end if;
  update public.service_orders set subtotal_cents = s where id = p_order;
end $$;

-- Em execução <-> aguardando conferência, conforme o andamento dos serviços.
create function app.sync_order_status(p_order uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; open_n int; done_n int; target text;
begin
  select * into o from public.service_orders where id = p_order;
  if o.status not in ('approved','waiting_parts','in_progress','awaiting_check') then return; end if;
  select count(*) filter (where exec_status in ('pending','in_progress','rework')), count(*) filter (where exec_status = 'done')
    into open_n, done_n from public.service_order_items where order_id = p_order and kind = 'service';
  if open_n = 0 and done_n > 0 then target := 'awaiting_check';
  elsif open_n > 0 and o.status = 'awaiting_check' then target := 'in_progress';
  else return; end if;
  if target <> o.status then
    update public.service_orders set status = target where id = p_order;
    perform app.log_status(o, o.status, target, 'Automático, pelo andamento dos serviços');
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Funções da API
-- ---------------------------------------------------------------------------
create function public.create_service_order(p_company uuid, p_id uuid, p_customer uuid, p_vehicle uuid,
  p_odometer int, p_promised_at timestamptz, p_complaint text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare lim bigint; tz text; n bigint; o public.service_orders;
begin
  perform app.require(p_company, 'service_orders.create');
  if p_id is null then perform app.fail('invalid', 'Identificador ausente.'); end if;
  perform 1 from public.companies where id = p_company for update;
  if exists (select 1 from public.service_orders where id = p_id and company_id = p_company) then return p_id; end if;
  if not exists (select 1 from public.customers where id = p_customer and company_id = p_company and archived_at is null) then
    perform app.fail('not_found', 'Cliente não encontrado.');
  end if;
  if p_vehicle is not null and not exists (select 1 from public.vehicles
      where id = p_vehicle and company_id = p_company and customer_id = p_customer and archived_at is null) then
    perform app.fail('not_found', 'O veículo não pertence a este cliente.');
  end if;
  lim := app.plan_limit(p_company, 'service_orders_month');
  if lim is not null then
    select timezone into tz from public.company_settings where company_id = p_company;
    if (select count(*) from public.service_orders where company_id = p_company
         and created_at >= date_trunc('month', now() at time zone tz) at time zone tz) >= lim then
      perform app.fail('plan_limit', format('O plano permite até %s OS por mês.', lim));
    end if;
  end if;
  insert into public.order_counters as c (company_id, last_number) values (p_company, 1)
    on conflict (company_id) do update set last_number = c.last_number + 1 returning last_number into n;
  insert into public.service_orders (id, company_id, number, customer_id, vehicle_id, odometer_km, promised_at, complaint, created_by)
  values (p_id, p_company, n, p_customer, p_vehicle, p_odometer, p_promised_at, btrim(coalesce(p_complaint, '')), auth.uid()) returning * into o;
  update public.vehicles set odometer_km = p_odometer
    where id = p_vehicle and company_id = p_company and p_odometer > coalesce(odometer_km, 0);
  perform app.log_status(o, null, 'quote', '');
  return o.id;
end $$;

create function public.update_service_order(p_order uuid, p_version int, p_odometer int, p_promised_at timestamptz,
  p_complaint text, p_diagnosis text, p_notes text) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders;
begin
  o := app.lock_order(p_order, 'service_orders.edit', p_version);
  perform app.require_open(o);
  update public.service_orders set odometer_km = p_odometer, promised_at = p_promised_at, complaint = btrim(coalesce(p_complaint, '')),
    diagnosis = btrim(coalesce(p_diagnosis, '')), notes = btrim(coalesce(p_notes, '')) where id = o.id;
end $$;

create function public.set_order_discount(p_order uuid, p_version int, p_discount_cents bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders;
begin
  o := app.lock_order(p_order, 'service_orders.approve', p_version);
  perform app.require_open(o);
  if p_discount_cents is null or p_discount_cents < 0 or p_discount_cents > o.subtotal_cents then
    perform app.fail('invalid', 'O desconto precisa ficar entre zero e o valor da OS.');
  end if;
  update public.service_orders set discount_cents = p_discount_cents where id = o.id;
end $$;

-- Cria ou altera um item. p_id é gerado no aparelho.
create function public.save_order_item(p_order uuid, p_id uuid, p_kind text, p_catalog_item uuid, p_description text,
  p_unit text, p_quantity numeric, p_unit_price_cents bigint, p_executor uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; c public.catalog_items; i public.service_order_items;
begin
  o := app.lock_order(p_order, 'service_orders.edit');
  perform app.require_open(o);
  if p_id is null then perform app.fail('invalid', 'Identificador ausente.'); end if;
  if p_quantity is null or p_quantity <= 0 then perform app.fail('invalid', 'A quantidade precisa ser maior que zero.'); end if;
  if p_catalog_item is not null then
    select * into c from public.catalog_items where id = p_catalog_item and company_id = o.company_id;
    if not found or c.kind <> p_kind then perform app.fail('not_found', 'Item do catálogo não encontrado.'); end if;
  end if;
  if p_unit_price_cents is null then perform app.fail('invalid', 'Informe o preço.'); end if;
  -- Vender abaixo da tabela é desconto, e desconto exige autorização.
  if c.price_cents is not null and p_unit_price_cents < c.price_cents then perform app.require(o.company_id, 'service_orders.approve'); end if;
  if p_executor is not null and not exists (select 1 from public.employees where id = p_executor and company_id = o.company_id and is_active) then
    perform app.fail('not_found', 'Colaborador não encontrado ou inativo.');
  end if;
  select * into i from public.service_order_items where id = p_id;
  if not found then
    insert into public.service_order_items (id, company_id, order_id, kind, catalog_item_id, description, unit, quantity, unit_price_cents, executor_id, exec_status)
    values (p_id, o.company_id, o.id, p_kind, p_catalog_item, btrim(p_description), btrim(p_unit), p_quantity, p_unit_price_cents,
      case when p_kind = 'service' then p_executor end, case when p_kind = 'service' then 'pending' end);
  else
    if i.order_id <> o.id then perform app.fail('not_found', 'Item não encontrado nesta OS.'); end if;
    if i.kind <> p_kind then perform app.fail('invalid', 'O tipo do item não pode mudar.'); end if;
    if i.exec_status <> 'pending' and (i.executor_id is distinct from p_executor or i.description <> btrim(p_description)
        or i.catalog_item_id is distinct from p_catalog_item) then
      perform app.fail('already_started', 'O serviço já começou: só quantidade e preço podem mudar.');
    end if;
    update public.service_order_items set catalog_item_id = p_catalog_item, description = btrim(p_description), unit = btrim(p_unit),
      quantity = p_quantity, unit_price_cents = p_unit_price_cents, executor_id = case when p_kind = 'service' then p_executor end where id = i.id;
  end if;
  perform app.recalc_order(o.id);
  perform app.sync_order_status(o.id);
end $$;

create function public.delete_order_item(p_item uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; i public.service_order_items;
begin
  select * into i from public.service_order_items where id = p_item;
  o := app.lock_order(i.order_id, 'service_orders.edit');
  perform app.require_open(o);
  select * into i from public.service_order_items where id = p_item;
  if i.exec_status <> 'pending' then perform app.fail('already_started', 'Um serviço já iniciado não pode ser removido.'); end if;
  if exists (select 1 from public.service_order_photos where item_id = p_item) then
    perform app.fail('in_use', 'Remova primeiro as fotos deste item.');
  end if;
  delete from public.service_order_items where id = p_item;
  perform app.recalc_order(o.id);
  perform app.sync_order_status(o.id);
end $$;

-- Registra a aprovação do CLIENTE para o valor atual. Se o total subir depois,
-- a OS só pode ser finalizada com nova aprovação.
create function public.approve_order(p_order uuid, p_version int, p_customer_name text, p_method text) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; next text;
begin
  o := app.lock_order(p_order, 'service_orders.edit', p_version);
  perform app.require_open(o);
  if not exists (select 1 from public.service_order_items where order_id = o.id) then
    perform app.fail('empty_order', 'Inclua ao menos um item antes de aprovar.');
  end if;
  if length(btrim(coalesce(p_customer_name, ''))) < 2 or p_method is null then
    perform app.fail('invalid', 'Informe quem aprovou e por qual meio.');
  end if;
  next := case when o.status in ('quote','awaiting_approval') then 'approved' else o.status end;
  update public.service_orders set status = next, approved_at = now(), approved_by_name = btrim(p_customer_name),
    approval_method = p_method, approved_total_cents = total_cents where id = o.id;
  perform app.log_status(o, o.status, next, format('Cliente aprovou R$ %s', replace(to_char(o.total_cents / 100.0, 'FM999999990.00'), '.', ',')));
end $$;

create function public.set_order_status(p_order uuid, p_version int, p_to text, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; need text;
begin
  need := case when p_to = 'canceled' then 'service_orders.delete' else 'service_orders.edit' end;
  o := app.lock_order(p_order, need, p_version);
  if not (o.status, p_to) in (values
      ('quote','awaiting_approval'), ('awaiting_approval','quote'),
      ('approved','waiting_parts'), ('in_progress','waiting_parts'), ('waiting_parts','in_progress'), ('approved','in_progress'),
      ('approved','finished'), ('in_progress','finished'), ('awaiting_check','finished'),
      ('finished','delivered'), ('finished','in_progress'),
      ('quote','canceled'), ('awaiting_approval','canceled'), ('approved','canceled'), ('waiting_parts','canceled'),
      ('in_progress','canceled'), ('awaiting_check','canceled')) then
    perform app.fail('invalid_transition', 'Esta mudança de situação não é permitida agora.');
  end if;
  if p_to = 'awaiting_approval' and not exists (select 1 from public.service_order_items where order_id = o.id) then
    perform app.fail('empty_order', 'Inclua ao menos um item antes de enviar para aprovação.');
  end if;
  if p_to = 'canceled' and length(btrim(coalesce(p_note, ''))) < 3 then perform app.fail('invalid', 'Informe o motivo do cancelamento.'); end if;
  if o.status = 'finished' and p_to = 'in_progress' then
    perform app.require(o.company_id, 'service_orders.approve');
    if length(btrim(coalesce(p_note, ''))) < 3 then perform app.fail('invalid', 'Informe o motivo da reabertura.'); end if;
  end if;
  if p_to = 'finished' then
    if exists (select 1 from public.service_order_items where order_id = o.id and kind = 'service' and exec_status <> 'approved') then
      perform app.fail('check_required', 'Todos os serviços precisam ser executados e conferidos antes de finalizar.');
    end if;
    if o.total_cents > coalesce(o.approved_total_cents, -1) then
      perform app.fail('approval_required', 'O valor aumentou depois da aprovação. Registre a nova aprovação do cliente.');
    end if;
  end if;
  update public.service_orders set status = p_to,
    finished_at = case when p_to = 'finished' then now() when p_to = 'in_progress' then null else finished_at end,
    delivered_at = case when p_to = 'delivered' then now() else delivered_at end where id = o.id;
  perform app.log_status(o, o.status, p_to, p_note);
end $$;

-- p_done=false inicia; true conclui e envia para conferência.
create function public.execute_service(p_item uuid, p_done boolean, p_notes text) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.service_order_items; o public.service_orders; me uuid; who uuid;
begin
  select * into i from public.service_order_items where id = p_item;
  o := app.lock_order(i.order_id, 'service_orders.execute');
  select * into i from public.service_order_items where id = p_item;
  if i.kind <> 'service' then perform app.fail('invalid', 'Apenas serviços são executados.'); end if;
  if o.status not in ('approved','waiting_parts','in_progress') then
    perform app.fail('not_approved', 'A OS precisa estar aprovada e aberta para executar serviços.');
  end if;
  me := app.my_employee(o.company_id);
  who := coalesce(i.executor_id, me);
  if who is null then perform app.fail('no_employee', 'Seu usuário não está ligado a um colaborador. Defina o executor do serviço.'); end if;
  -- Registrar em nome de outra pessoa é tarefa de quem edita a OS.
  if who is distinct from me then perform app.require(o.company_id, 'service_orders.edit'); end if;
  if p_done then
    if i.exec_status not in ('pending','in_progress','rework') then perform app.fail('invalid', 'Este serviço já foi concluído.'); end if;
    update public.service_order_items set exec_status = 'done', executor_id = who, executor_member_id = (select member_id from public.employees where id = who), started_at = coalesce(started_at, now()),
      completed_at = now(), completed_by = app.my_member(o.company_id), exec_notes = btrim(coalesce(p_notes, exec_notes)) where id = i.id;
  else
    if i.exec_status not in ('pending','rework') then perform app.fail('invalid', 'Este serviço já foi iniciado.'); end if;
    update public.service_order_items set exec_status = 'in_progress', executor_id = who, executor_member_id = (select member_id from public.employees where id = who), started_at = coalesce(started_at, now()) where id = i.id;
  end if;
  if o.status <> 'in_progress' then
    update public.service_orders set status = 'in_progress' where id = o.id;
    perform app.log_status(o, o.status, 'in_progress', '');
  end if;
  perform app.sync_order_status(o.id);
end $$;

create function public.check_service(p_item uuid, p_approved boolean, p_notes text, p_self_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.service_order_items; o public.service_orders; self boolean;
begin
  select * into i from public.service_order_items where id = p_item;
  o := app.lock_order(i.order_id, 'service_orders.check');
  select * into i from public.service_order_items where id = p_item;
  if i.exec_status is distinct from 'done' or o.status in ('finished','delivered','canceled') then
    perform app.fail('invalid', 'Este serviço não está aguardando conferência.');
  end if;
  if p_approved is null then perform app.fail('invalid', 'Informe o resultado.'); end if;
  if not p_approved and length(btrim(coalesce(p_notes, ''))) < 3 then perform app.fail('invalid', 'Explique o que precisa ser corrigido.'); end if;
  -- Vale o vínculo atual e o do momento da execução: desligar o colaborador do usuário não contorna a regra.
  self := i.executor_member_id is not distinct from app.my_member(o.company_id)
    or exists (select 1 from public.employees where id = i.executor_id and member_id = app.my_member(o.company_id));
  if self and p_approved then
    if not exists (select 1 from app.companies_with('service_orders.authorize_self_check') c where c = o.company_id) then
      raise exception 'Quem executou não pode aprovar o próprio serviço.' using errcode = 'P0001', hint = 'self_check';
    end if;
    if length(btrim(coalesce(p_self_reason, ''))) < 5 then
      perform app.fail('self_check_reason', 'Você executou este serviço. Justifique a exceção para aprovar.');
    end if;
  end if;
  insert into public.service_checks (company_id, order_id, item_id, executor_id, checker_id, result, notes, self_check_reason)
  values (o.company_id, o.id, i.id, i.executor_id, app.my_member(o.company_id), case when p_approved then 'approved' else 'rejected' end,
    btrim(coalesce(p_notes, '')), case when self and p_approved then btrim(p_self_reason) end);
  update public.service_order_items set exec_status = case when p_approved then 'approved' else 'rework' end where id = i.id;
  perform app.sync_order_status(o.id);
end $$;

-- security invoker: a RLS de cada tabela continua valendo.
create function public.list_service_orders(p_company uuid, p_statuses text[] default null, p_search text default '',
  p_customer uuid default null, p_vehicle uuid default null, p_limit int default 50, p_offset int default 0)
returns table (id uuid, number bigint, status text, customer_name text, plate text, vehicle text, total_cents bigint,
  entered_at timestamptz, promised_at timestamptz, total bigint)
language sql stable security invoker set search_path = '' as $$
  select o.id, o.number, o.status, c.name, v.plate, v.brand || ' ' || v.model, o.total_cents, o.entered_at, o.promised_at, count(*) over ()
  from public.service_orders o
  left join public.customers c on c.id = o.customer_id
  left join public.vehicles v on v.id = o.vehicle_id
  where o.company_id = p_company
    and (p_statuses is null or o.status = any (p_statuses))
    and (p_customer is null or o.customer_id = p_customer)
    and (p_vehicle is null or o.vehicle_id = p_vehicle)
    and (btrim(coalesce(p_search, '')) = '' or o.number::text = btrim(p_search)
      or strpos(c.search_text, app.fold(btrim(p_search))) > 0
      or strpos(v.search_text, app.fold(replace(btrim(p_search), '-', ''))) > 0)
  order by o.number desc limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
$$;

create function public.service_order_counts(p_company uuid) returns table (status text, total bigint)
language sql stable security invoker set search_path = '' as $$
  select o.status, count(*) from public.service_orders o where o.company_id = p_company group by o.status
$$;

-- ---------------------------------------------------------------------------
-- Fotos: bucket privado, caminho <empresa>/<OS>/<arquivo>
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('os-photos', 'os-photos', false, 5242880, array['image/jpeg','image/png','image/webp']) on conflict (id) do nothing;

create function app.storage_has_room(p_company text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare lim bigint;
begin
  if p_company !~ '^[0-9a-f-]{36}$' or not (p_company::uuid in (select app.my_companies())) then return false; end if;
  lim := app.plan_limit(p_company::uuid, 'storage_mb');
  return lim is null or (select coalesce(sum((metadata ->> 'size')::bigint), 0) from storage.objects
    where bucket_id = 'os-photos' and name like p_company || '/%') < lim * 1048576;
end $$;
grant execute on function app.storage_has_room(text) to authenticated;

create policy os_photos_read on storage.objects for select to authenticated using (bucket_id = 'os-photos'
  and (storage.foldername(name))[1] in (select c::text from app.companies_with('service_orders.view') c));
create policy os_photos_add on storage.objects for insert to authenticated with check (bucket_id = 'os-photos'
  and ((storage.foldername(name))[1] in (select c::text from app.companies_with('service_orders.edit') c)
    or (storage.foldername(name))[1] in (select c::text from app.companies_with('service_orders.execute') c))
  and app.storage_has_room((storage.foldername(name))[1]));
create policy os_photos_remove on storage.objects for delete to authenticated using (bucket_id = 'os-photos'
  and (storage.foldername(name))[1] in (select c::text from app.companies_with('service_orders.edit') c));

create function public.add_order_photo(p_order uuid, p_item uuid, p_path text, p_caption text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare o public.service_orders; pid uuid;
begin
  select * into o from public.service_orders where id = p_order;
  if not exists (select 1 from app.companies_with('service_orders.execute') c where c = o.company_id) then
    perform app.require(o.company_id, 'service_orders.edit');
  end if;
  perform app.require_open(o);
  if p_path not like o.company_id || '/' || o.id || '/%'
     or not exists (select 1 from storage.objects where bucket_id = 'os-photos' and name = p_path) then
    perform app.fail('not_found', 'Arquivo da foto não encontrado.');
  end if;
  if p_item is not null and not exists (select 1 from public.service_order_items where id = p_item and order_id = o.id) then
    perform app.fail('not_found', 'Item não encontrado nesta OS.');
  end if;
  insert into public.service_order_photos (company_id, order_id, item_id, path, caption, created_by)
  values (o.company_id, o.id, p_item, p_path, btrim(coalesce(p_caption, '')), auth.uid()) returning id into pid;
  return pid;
end $$;

create function public.delete_order_photo(p_photo uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.service_order_photos; o public.service_orders;
begin
  select * into p from public.service_order_photos where id = p_photo;
  o := app.lock_order(p.order_id, 'service_orders.edit');
  perform app.require_open(o);
  delete from public.service_order_photos where id = p_photo;
end $$;

grant execute on function public.create_service_order(uuid,uuid,uuid,uuid,int,timestamptz,text),
  public.update_service_order(uuid,int,int,timestamptz,text,text,text), public.set_order_discount(uuid,int,bigint),
  public.save_order_item(uuid,uuid,text,uuid,text,text,numeric,bigint,uuid), public.delete_order_item(uuid),
  public.approve_order(uuid,int,text,text), public.set_order_status(uuid,int,text,text),
  public.execute_service(uuid,boolean,text), public.check_service(uuid,boolean,text,text),
  public.list_service_orders(uuid,text[],text,uuid,uuid,int,int), public.service_order_counts(uuid),
  public.add_order_photo(uuid,uuid,text,text), public.delete_order_photo(uuid) to authenticated;

update public.modules set is_released = true where code in ('customers','catalog','service_orders');
