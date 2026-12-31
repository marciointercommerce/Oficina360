-- Autorização: a empresa vem SEMPRE do vínculo do usuário autenticado
-- (auth.uid() -> company_members), nunca de um valor enviado pelo cliente.
-- A consulta ao vínculo é feita a cada requisição, então suspender alguém
-- tem efeito imediato, sem esperar o JWT expirar.

create function app.is_platform_admin(p_roles text[] default array['owner','admin','support']) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_admins
                  where user_id = auth.uid() and is_active and role = any (p_roles))
$$;

-- full: uso normal | read_only: consulta e exportação | blocked: sem acesso
create function app.company_access(p_company uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when c.status <> 'active' or s.company_id is null then 'blocked'
    when s.status = 'active' then 'full'
    when s.status = 'trialing' and s.trial_ends_at > now() then 'full'
    when s.status = 'past_due' and s.current_period_end + make_interval(days => s.grace_days) > now() then 'full'
    when s.status = 'canceled' and s.current_period_end > now() then 'full'
    else 'read_only' end
  from public.companies c left join public.subscriptions s on s.company_id = c.id
  where c.id = p_company
$$;

create function app.module_enabled(p_company uuid, p_module text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select true from public.modules where code = p_module and is_core),
    (select enabled from public.company_module_overrides where company_id = p_company and module_code = p_module),
    exists (select 1 from public.subscriptions s join public.plan_modules pm on pm.plan_id = s.plan_id
             where s.company_id = p_company and pm.module_code = p_module))
$$;

-- Permissões atribuídas à pessoa, sem considerar plano nem assinatura.
create function app.assigned_permissions(p_member uuid) returns setof text
language sql stable security definer set search_path = '' as $$
  select p.code
  from public.company_members m
  join public.roles r on r.id = m.role_id
  cross join public.permissions p
  left join public.member_permissions mp on mp.member_id = m.id and mp.permission_code = p.code
  where m.id = p_member
    and (r.is_owner or coalesce(mp.granted,
         exists (select 1 from public.role_permissions rp where rp.role_id = r.id and rp.permission_code = p.code)))
$$;

create function app.my_companies() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select company_id from public.company_members where user_id = auth.uid() and status = 'active'
$$;

-- Base de todas as políticas RLS: em quais empresas o usuário pode fazer X agora?
-- Usar como: company_id in (select app.companies_with('customers.view'))
create function app.companies_with(p_permission text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.company_id
  from public.company_members m
  join public.roles r on r.id = m.role_id
  join public.permissions p on p.code = p_permission
  left join public.member_permissions mp on mp.member_id = m.id and mp.permission_code = p.code
  where m.user_id = auth.uid() and m.status = 'active'
    and (r.is_owner or coalesce(mp.granted,
         exists (select 1 from public.role_permissions rp where rp.role_id = r.id and rp.permission_code = p.code)))
    and app.module_enabled(m.company_id, p.module_code)
    and app.company_access(m.company_id) = any (case when p.is_write then array['full'] else array['full','read_only'] end)
$$;

-- Para uso dentro de funções: interrompe se faltar a permissão.
create function app.require(p_company uuid, p_permission text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_company is null or not exists (select 1 from app.companies_with(p_permission) c where c = p_company) then
    raise exception 'Você não tem permissão para esta ação.' using errcode = '42501', hint = 'forbidden';
  end if;
end $$;

create function app.require_platform(p_roles text[]) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not app.is_platform_admin(p_roles) then
    raise exception 'Ação restrita à administração da plataforma.' using errcode = '42501', hint = 'forbidden';
  end if;
end $$;

create function app.fail(p_hint text, p_message text) returns void
language plpgsql set search_path = '' as $$
begin
  raise exception '%', p_message using errcode = 'P0001', hint = p_hint;
end $$;

create function app.my_member(p_company uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.company_members where company_id = p_company and user_id = auth.uid() and status = 'active'
$$;

-- Ninguém concede (nem retira) poder que não tem.
create function app.require_covers(p_company uuid, p_permissions text[], p_touches_owner boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := app.my_member(p_company); im_owner boolean;
begin
  select r.is_owner into im_owner from public.company_members m join public.roles r on r.id = m.role_id where m.id = me;
  if coalesce(im_owner, false) then return; end if;
  if me is null or p_touches_owner
     or exists (select unnest(p_permissions) except select app.assigned_permissions(me)) then
    raise exception 'Você não pode conceder ou alterar permissões que não possui.'
      using errcode = '42501', hint = 'privilege_escalation';
  end if;
end $$;

-- Trava a empresa e confere o limite de usuários (vínculos ativos + convites pendentes).
-- A trava impede que duas requisições simultâneas ultrapassem o plano.
create function app.require_user_slot(p_company uuid, p_ignore_invitation uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare lim bigint; used bigint;
begin
  perform 1 from public.companies where id = p_company for update;
  select l.max_value into lim from public.subscriptions s
    join public.plan_limits l on l.plan_id = s.plan_id and l.limit_code = 'users' where s.company_id = p_company;
  if not found then perform app.fail('plan_limit', 'O plano não define limite de usuários.'); end if;
  if lim is null then return; end if;
  select (select count(*) from public.company_members where company_id = p_company and status = 'active')
       + (select count(*) from public.invitations where company_id = p_company and accepted_at is null
            and revoked_at is null and expires_at > now() and id is distinct from p_ignore_invitation) into used;
  if used >= lim then
    perform app.fail('plan_limit', format('O plano permite até %s usuários (incluindo convites pendentes).', lim));
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Padrão para as tabelas das próximas fases. Uma linha por tabela:
--   select app.setup_tenant_table('customers', 'customers');
-- Exige colunas company_id, updated_at e version.
-- ---------------------------------------------------------------------------
create function app.setup_tenant_table(p_table text, p_permission_prefix text) returns void
language plpgsql set search_path = '' as $$
declare a text;
begin
  foreach a in array array['view','create','edit','delete'] loop
    if not exists (select 1 from public.permissions where code = p_permission_prefix || '.' || a) then
      raise exception 'Permissão %.% não existe', p_permission_prefix, a;
    end if;
  end loop;
  execute format('alter table public.%I enable row level security', p_table);
  execute format('grant select, insert, update, delete on public.%I to authenticated', p_table);
  execute format('create policy tenant_select on public.%I for select to authenticated using (company_id in (select app.companies_with(%L)))', p_table, p_permission_prefix || '.view');
  execute format('create policy tenant_insert on public.%I for insert to authenticated with check (company_id in (select app.companies_with(%L)))', p_table, p_permission_prefix || '.create');
  execute format('create policy tenant_update on public.%I for update to authenticated using (company_id in (select app.companies_with(%L))) with check (company_id in (select app.companies_with(%L)))', p_table, p_permission_prefix || '.edit', p_permission_prefix || '.edit');
  execute format('create policy tenant_delete on public.%I for delete to authenticated using (company_id in (select app.companies_with(%L)))', p_table, p_permission_prefix || '.delete');
  execute format('create trigger audit after insert or update or delete on public.%I for each row execute function app.audit_row()', p_table);
  execute format('create trigger touch before update on public.%I for each row execute function app.touch_row()', p_table);
  execute format('create trigger immutable_company before update on public.%I for each row execute function app.immutable_company()', p_table);
end $$;

-- ---------------------------------------------------------------------------
-- RLS e concessões
-- Papéis, vínculos, convites e assinaturas não têm escrita direta: só mudam
-- pelas funções da próxima migração, que validam as regras.
-- ---------------------------------------------------------------------------
do $$
declare t text;
begin
  for t in select tablename from pg_catalog.pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
  foreach t in array array['modules','permissions','plans','plan_modules','plan_limits'] loop
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy reference_read on public.%I for select to authenticated using (true)', t);
  end loop;
end $$;

grant select, update (full_name, phone) on public.profiles to authenticated;
create policy own_profile_read on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy own_profile_edit on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- O administrador da plataforma lê o cadastro e a assinatura, não os dados de operação.
grant select on public.companies, public.subscriptions, public.company_module_overrides to authenticated;
create policy member_read on public.companies for select to authenticated
  using (id in (select app.my_companies()) or (select app.is_platform_admin()));
create policy member_read on public.subscriptions for select to authenticated
  using (company_id in (select app.companies_with('company.view')) or (select app.is_platform_admin()));
create policy member_read on public.company_module_overrides for select to authenticated
  using (company_id in (select app.companies_with('company.view')) or (select app.is_platform_admin()));

-- CNPJ, razão social e status só mudam pela administração central.
grant update (trade_name, responsible_name, email, phone, postal_code, street, street_number,
              complement, district, city, state) on public.companies to authenticated;
create policy company_edit on public.companies for update to authenticated
  using (id in (select app.companies_with('company.edit'))) with check (id in (select app.companies_with('company.edit')));

grant select, update (timezone) on public.company_settings to authenticated;
create policy settings_read on public.company_settings for select to authenticated
  using (company_id in (select app.companies_with('company.view')));
create policy settings_edit on public.company_settings for update to authenticated
  using (company_id in (select app.companies_with('company.edit'))) with check (company_id in (select app.companies_with('company.edit')));

grant select on public.roles, public.role_permissions, public.company_members, public.member_permissions to authenticated;
create policy roles_read on public.roles for select to authenticated using (company_id in (select app.companies_with('users.view')));
create policy roles_read on public.role_permissions for select to authenticated using (company_id in (select app.companies_with('users.view')));
create policy members_read on public.company_members for select to authenticated using (company_id in (select app.companies_with('users.view')));
create policy members_read on public.member_permissions for select to authenticated using (company_id in (select app.companies_with('users.view')));

grant select (id, company_id, email, role_id, invited_by, expires_at, accepted_at, revoked_at, created_at)
  on public.invitations to authenticated;
create policy invitations_read on public.invitations for select to authenticated
  using (company_id in (select app.companies_with('users.view')));

grant select on public.audit_log to authenticated;
create policy audit_read on public.audit_log for select to authenticated
  using (company_id in (select app.companies_with('audit.view')));
create policy audit_platform_read on public.audit_log for select to authenticated
  using ((select app.is_platform_admin()) and table_name in
    ('plans','plan_modules','plan_limits','platform_admins','companies','subscriptions','company_module_overrides'));

-- platform_admins e role_templates*: sem política = invisíveis pela API.
