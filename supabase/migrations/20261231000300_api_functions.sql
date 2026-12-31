-- Funções públicas da API (RPC). Todas validam a autorização no servidor.

create function app.hash_token(p text) returns text language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(p, 'UTF8')), 'hex')
$$;

create function app.my_email() returns text language sql stable security definer set search_path = '' as $$
  select lower(email) from auth.users where id = auth.uid() and email_confirmed_at is not null
$$;

-- Tudo que a interface precisa após o login, em uma única chamada.
create function public.my_context() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'user_id', auth.uid(),
    'full_name', (select full_name from public.profiles where id = auth.uid()),
    'platform_role', (select role from public.platform_admins where user_id = auth.uid() and is_active),
    'companies', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'cnpj', c.cnpj, 'trade_name', c.trade_name,
        'member_id', m.id, 'role', r.name, 'is_owner', r.is_owner,
        'access', app.company_access(c.id),
        'plan', pl.name, 'subscription_status', s.status, 'trial_ends_at', s.trial_ends_at,
        'modules', (select coalesce(jsonb_agg(code order by sort_order), '[]') from public.modules mo
                     where mo.is_released and app.module_enabled(c.id, mo.code)),
        'permissions', (select coalesce(jsonb_agg(p.code order by p.code), '[]') from public.permissions p
                         where c.id in (select app.companies_with(p.code)))
      ) order by c.trade_name)
      from public.company_members m
      join public.companies c on c.id = m.company_id
      join public.roles r on r.id = m.role_id
      left join public.subscriptions s on s.company_id = c.id
      left join public.plans pl on pl.id = s.plan_id
      where m.user_id = auth.uid() and m.status = 'active'), '[]')
  ) end
$$;

create function public.list_members(p_company uuid)
returns table (id uuid, user_id uuid, full_name text, email text, role_id uuid, role_name text, is_owner boolean, status text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.require(p_company, 'users.view');
  return query select m.id, m.user_id, p.full_name, u.email::text, r.id, r.name, r.is_owner, m.status, m.created_at
    from public.company_members m
    join public.roles r on r.id = m.role_id
    join auth.users u on u.id = m.user_id
    left join public.profiles p on p.id = m.user_id
    where m.company_id = p_company order by p.full_name, u.email;
end $$;

create function app.new_invitation(p_company uuid, p_email text, p_role uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare token text := encode(extensions.gen_random_bytes(32), 'hex'); mail text := lower(btrim(p_email));
begin
  perform 1 from public.companies where id = p_company for update;
  if exists (select 1 from public.company_members m join auth.users u on u.id = m.user_id
              where m.company_id = p_company and lower(u.email) = mail) then
    perform app.fail('already_member', 'Esta pessoa já faz parte da oficina.');
  end if;
  update public.invitations set revoked_at = now()
    where company_id = p_company and email = mail and accepted_at is null and revoked_at is null;
  perform app.require_user_slot(p_company);
  insert into public.invitations (company_id, email, role_id, token_hash, invited_by)
  values (p_company, mail, p_role, app.hash_token(token), auth.uid());
  return token;
end $$;

-- Devolve o token uma única vez. O envio por e-mail/WhatsApp é externo.
create function public.create_invitation(p_company uuid, p_email text, p_role uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare r public.roles;
begin
  perform app.require(p_company, 'users.create');
  select * into r from public.roles where id = p_role and company_id = p_company;
  if not found then perform app.fail('not_found', 'Perfil não encontrado.'); end if;
  perform app.require_covers(p_company,
    array(select permission_code from public.role_permissions where role_id = r.id), r.is_owner);
  return app.new_invitation(p_company, p_email, r.id);
end $$;

create function public.revoke_invitation(p_invitation uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c uuid;
begin
  select company_id into c from public.invitations where id = p_invitation;
  perform app.require(c, 'users.create');
  update public.invitations set revoked_at = now()
    where id = p_invitation and accepted_at is null and revoked_at is null;
  if not found then perform app.fail('not_found', 'Convite não está mais pendente.'); end if;
end $$;

-- Única função aberta a visitantes: exige o token de 256 bits do convite.
create function public.invitation_preview(p_token text)
returns table (company_name text, email text, role_name text)
language sql stable security definer set search_path = '' as $$
  select c.trade_name, i.email, r.name from public.invitations i
  join public.companies c on c.id = i.company_id join public.roles r on r.id = i.role_id
  where i.token_hash = app.hash_token(p_token) and i.accepted_at is null and i.revoked_at is null and i.expires_at > now()
$$;

create function public.accept_invitation(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare i public.invitations;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta para aceitar o convite.' using errcode = '42501', hint = 'forbidden';
  end if;
  -- Ordem de travas igual à das demais funções: empresa primeiro, convite depois.
  perform 1 from public.companies where id =
    (select company_id from public.invitations where token_hash = app.hash_token(p_token)) for update;
  select * into i from public.invitations
    where token_hash = app.hash_token(p_token) and accepted_at is null and revoked_at is null and expires_at > now()
    for update;
  if not found then perform app.fail('invalid_invitation', 'Convite inválido, expirado ou já utilizado.'); end if;
  if i.email is distinct from app.my_email() then
    perform app.fail('email_mismatch', 'Este convite foi enviado para outro e-mail.');
  end if;
  if exists (select 1 from public.company_members where company_id = i.company_id and user_id = auth.uid()) then
    perform app.fail('already_member', 'Você já faz parte desta oficina.');
  end if;
  perform app.require_user_slot(i.company_id, i.id);
  insert into public.company_members (company_id, user_id, role_id) values (i.company_id, auth.uid(), i.role_id);
  update public.invitations set accepted_at = now() where id = i.id;
  return i.company_id;
end $$;

create function public.update_member(p_member uuid, p_role uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.company_members; old_owner boolean; r public.roles;
begin
  select * into m from public.company_members where id = p_member;
  perform app.require(m.company_id, 'users.edit');
  perform 1 from public.companies where id = m.company_id for update;
  select * into m from public.company_members where id = p_member for update;
  if m.user_id = auth.uid() then
    perform app.fail('self_change', 'Você não pode alterar o próprio acesso.');
  end if;
  select * into r from public.roles where id = p_role and company_id = m.company_id;
  if not found then perform app.fail('not_found', 'Perfil não encontrado.'); end if;
  if p_status is null or p_status not in ('active','suspended') then perform app.fail('invalid', 'Situação inválida.'); end if;
  select is_owner into old_owner from public.roles where id = m.role_id;
  -- Precisa cobrir tanto o que a pessoa tem hoje quanto o que passará a ter.
  perform app.require_covers(m.company_id,
    array(select app.assigned_permissions(m.id) union select permission_code from public.role_permissions where role_id = r.id),
    old_owner or r.is_owner);
  if m.status = 'suspended' and p_status = 'active' then perform app.require_user_slot(m.company_id); end if;
  update public.company_members set role_id = r.id, status = p_status where id = m.id;
  if not exists (select 1 from public.company_members x join public.roles o on o.id = x.role_id
                  where x.company_id = m.company_id and x.status = 'active' and o.is_owner) then
    perform app.fail('last_owner', 'A oficina precisa ter ao menos um proprietário ativo.');
  end if;
end $$;

-- p_granted: true concede, false nega, null volta a seguir o perfil.
create function public.set_member_permission(p_member uuid, p_permission text, p_granted boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.company_members; target_owner boolean;
begin
  select * into m from public.company_members where id = p_member;
  perform app.require(m.company_id, 'users.edit');
  if m.user_id = auth.uid() then perform app.fail('self_change', 'Você não pode alterar o próprio acesso.'); end if;
  if not exists (select 1 from public.permissions where code = p_permission) then
    perform app.fail('not_found', 'Permissão desconhecida.');
  end if;
  select is_owner into target_owner from public.roles where id = m.role_id;
  if target_owner then perform app.fail('invalid', 'O proprietário sempre tem acesso total.'); end if;
  perform app.require_covers(m.company_id, array(select app.assigned_permissions(m.id) union select p_permission), false);
  if p_granted is null then
    delete from public.member_permissions where member_id = m.id and permission_code = p_permission;
  else
    insert into public.member_permissions (company_id, member_id, permission_code, granted)
    values (m.company_id, m.id, p_permission, p_granted)
    on conflict (member_id, permission_code) do update set granted = excluded.granted;
  end if;
end $$;

create function public.save_role(p_company uuid, p_role uuid, p_name text, p_permissions text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.roles; rid uuid; before text[] := '{}';
begin
  perform app.require(p_company, 'roles.edit');
  p_permissions := coalesce(p_permissions, '{}');
  if exists (select unnest(p_permissions) except select code from public.permissions) then
    perform app.fail('not_found', 'Permissão desconhecida.');
  end if;
  if p_role is not null then
    select * into r from public.roles where id = p_role and company_id = p_company for update;
    if not found then perform app.fail('not_found', 'Perfil não encontrado.'); end if;
    if r.is_owner then perform app.fail('invalid', 'O perfil Proprietário não pode ser alterado.'); end if;
    before := array(select permission_code from public.role_permissions where role_id = r.id);
  end if;
  perform app.require_covers(p_company, before || p_permissions, false);
  if p_role is null then
    insert into public.roles (company_id, name) values (p_company, btrim(p_name)) returning id into rid;
  else
    rid := r.id;
    update public.roles set name = btrim(p_name) where id = rid and name is distinct from btrim(p_name);
  end if;
  delete from public.role_permissions where role_id = rid and permission_code <> all (p_permissions);
  insert into public.role_permissions (company_id, role_id, permission_code)
    select distinct p_company, rid, unnest(p_permissions) on conflict do nothing;
  return rid;
exception when unique_violation then
  raise exception 'Já existe um perfil com esse nome.' using errcode = 'P0001', hint = 'duplicate';
end $$;

create function public.delete_role(p_role uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.roles;
begin
  select * into r from public.roles where id = p_role;
  perform app.require(r.company_id, 'roles.edit');
  perform 1 from public.companies where id = r.company_id for update;
  if r.is_owner then perform app.fail('invalid', 'O perfil Proprietário não pode ser excluído.'); end if;
  perform app.require_covers(r.company_id, array(select permission_code from public.role_permissions where role_id = r.id), false);
  if exists (select 1 from public.company_members where role_id = r.id)
     or exists (select 1 from public.invitations where role_id = r.id and accepted_at is null and revoked_at is null) then
    perform app.fail('in_use', 'O perfil está em uso por pessoas ou convites.');
  end if;
  delete from public.roles where id = r.id;
end $$;

-- ---------------------------------------------------------------------------
-- Administração central
-- ---------------------------------------------------------------------------
create function public.platform_create_company(
  p_cnpj text, p_legal_name text, p_trade_name text, p_owner_name text, p_owner_email text, p_plan_code text)
returns table (company_id uuid, invitation_token text)
language plpgsql security definer set search_path = '' as $$
declare cid uuid; pl public.plans; owner_role uuid; cnpj_n text := app.normalize_cnpj(p_cnpj);
begin
  perform app.require_platform(array['owner','admin']);
  if not app.is_valid_cnpj(cnpj_n) then perform app.fail('invalid_cnpj', 'CNPJ inválido.'); end if;
  if exists (select 1 from public.companies where cnpj = cnpj_n) then
    perform app.fail('duplicate_cnpj', 'Este CNPJ já está cadastrado.');
  end if;
  select * into pl from public.plans where code = p_plan_code and is_active;
  if not found then perform app.fail('not_found', 'Plano não encontrado.'); end if;

  insert into public.companies (cnpj, legal_name, trade_name, responsible_name, email)
  values (cnpj_n, btrim(p_legal_name), btrim(p_trade_name), btrim(p_owner_name), lower(btrim(p_owner_email)))
  returning id into cid;
  insert into public.company_settings (company_id) values (cid);
  insert into public.subscriptions (company_id, plan_id, status, trial_ends_at)
  values (cid, pl.id, 'trialing', now() + make_interval(days => pl.trial_days));
  perform set_config('app.seeding_roles', 'on', true);
  insert into public.roles (company_id, template_code, name, is_owner)
    select cid, t.code, t.name, t.is_owner from public.role_templates t;
  insert into public.role_permissions (company_id, role_id, permission_code)
    select cid, r.id, tp.permission_code from public.roles r
    join public.role_template_permissions tp on tp.template_code = r.template_code where r.company_id = cid;
  perform set_config('app.seeding_roles', 'off', true);
  select id into owner_role from public.roles where roles.company_id = cid and is_owner;
  return query select cid, app.new_invitation(cid, p_owner_email, owner_role);
end $$;

create function public.platform_update_company(p_company uuid, p_cnpj text, p_legal_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_platform(array['owner','admin']);
  if not app.is_valid_cnpj(app.normalize_cnpj(p_cnpj)) then perform app.fail('invalid_cnpj', 'CNPJ inválido.'); end if;
  update public.companies set cnpj = app.normalize_cnpj(p_cnpj), legal_name = btrim(p_legal_name) where id = p_company;
  if not found then perform app.fail('not_found', 'Empresa não encontrada.'); end if;
exception when unique_violation then
  raise exception 'Este CNPJ já está cadastrado.' using errcode = 'P0001', hint = 'duplicate_cnpj';
end $$;

create function public.platform_set_company_status(p_company uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_platform(array['owner','admin']);
  update public.companies set status = p_status where id = p_company;
  if not found then perform app.fail('not_found', 'Empresa não encontrada.'); end if;
end $$;

-- Registra a situação da assinatura. Não realiza cobrança.
create function public.platform_set_subscription(
  p_company uuid, p_plan_code text, p_status text, p_billing_cycle text, p_trial_ends_at timestamptz, p_period_end timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare pid uuid;
begin
  perform app.require_platform(array['owner','admin']);
  select id into pid from public.plans where code = p_plan_code;
  if pid is null then perform app.fail('not_found', 'Plano não encontrado.'); end if;
  if (p_status = 'trialing' and p_trial_ends_at is null) or (p_status in ('past_due','canceled') and p_period_end is null) then
    perform app.fail('invalid', 'Informe a data de vencimento para esta situação.');
  end if;
  update public.subscriptions set plan_id = pid, status = p_status, billing_cycle = p_billing_cycle,
    trial_ends_at = p_trial_ends_at, current_period_end = p_period_end where company_id = p_company;
  if not found then perform app.fail('not_found', 'Empresa não encontrada.'); end if;
end $$;

-- p_enabled null = volta a seguir o plano.
create function public.platform_set_module(p_company uuid, p_module text, p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_platform(array['owner','admin']);
  if exists (select 1 from public.modules where code = p_module and is_core) then
    perform app.fail('invalid', 'Módulo essencial não pode ser alterado.');
  end if;
  if p_enabled is null then
    delete from public.company_module_overrides where company_id = p_company and module_code = p_module;
  else
    insert into public.company_module_overrides (company_id, module_code, enabled) values (p_company, p_module, p_enabled)
    on conflict (company_id, module_code) do update set enabled = excluded.enabled;
  end if;
end $$;

-- Só cadastro, assinatura e contagem de uso; nenhum dado de operação da oficina.
create function public.platform_companies(p_search text default '', p_limit int default 50, p_offset int default 0)
returns table (id uuid, cnpj text, legal_name text, trade_name text, status text, access text, plan_code text,
  subscription_status text, billing_cycle text, trial_ends_at timestamptz, current_period_end timestamptz,
  active_users bigint, max_users bigint, created_at timestamptz, total bigint)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(btrim(coalesce(p_search, ''))); qc text := app.normalize_cnpj(p_search);
begin
  perform app.require_platform(array['owner','admin','support']);
  return query select c.id, c.cnpj, c.legal_name, c.trade_name, c.status, app.company_access(c.id), p.code,
      s.status, s.billing_cycle, s.trial_ends_at, s.current_period_end,
      (select count(*) from public.company_members m where m.company_id = c.id and m.status = 'active'),
      (select l.max_value from public.plan_limits l where l.plan_id = p.id and l.limit_code = 'users'),
      c.created_at, count(*) over ()
    from public.companies c join public.subscriptions s on s.company_id = c.id join public.plans p on p.id = s.plan_id
    where q = '' or strpos(lower(c.trade_name), q) > 0 or strpos(lower(c.legal_name), q) > 0
       or (qc <> '' and strpos(c.cnpj, qc) > 0)
    order by c.trade_name, c.id limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;

-- ---------------------------------------------------------------------------
-- Concessões de execução (o padrão é negar)
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon;
revoke execute on all functions in schema app from public, anon, authenticated;
grant execute on all functions in schema public to authenticated;
grant execute on function public.invitation_preview(text) to anon;
-- Usadas dentro das políticas RLS:
grant execute on function app.my_companies(), app.companies_with(text), app.is_platform_admin(text[]) to authenticated;
-- Usadas em restrições CHECK:
grant execute on function app.is_valid_cnpj(text) to authenticated;
