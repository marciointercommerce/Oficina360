-- Dados de referência. is_released passa a true na fase que entregar o módulo.
insert into public.modules (code, name, is_core, is_released, sort_order) values
  ('core','Administração da oficina',true,true,0),
  ('customers','Clientes e veículos',false,false,10),
  ('catalog','Catálogo de serviços e peças',false,false,20),
  ('service_orders','Ordens de serviço',false,false,30),
  ('inventory','Estoque',false,false,40),
  ('finance','Financeiro',false,false,50),
  ('commissions','Comissões',false,false,60),
  ('preparation','Preparação e kits',false,false,70),
  ('schedule','Agenda',false,false,80),
  ('public_booking','Agendamento público',false,false,90),
  ('reports','Relatórios',false,false,100),
  ('advanced_reports','Relatórios avançados',false,false,110);

insert into public.permissions (code, module_code, name, is_write, sort_order)
select x.code, x.module, x.name, x.w, (row_number() over ())::int from (values
  ('company.view','core','Ver dados da oficina',false),('company.edit','core','Editar dados da oficina',true),
  ('users.view','core','Ver usuários e perfis',false),('users.create','core','Convidar usuários',true),
  ('users.edit','core','Alterar acesso de usuários',true),('roles.edit','core','Criar e alterar perfis',true),
  ('audit.view','core','Ver auditoria',false),
  ('customers.view','customers','Ver clientes e veículos',false),('customers.create','customers','Cadastrar clientes e veículos',true),
  ('customers.edit','customers','Editar clientes e veículos',true),('customers.delete','customers','Excluir clientes e veículos',true),
  ('customers.export','customers','Exportar clientes e veículos',false),
  ('catalog.view','catalog','Ver catálogo',false),('catalog.create','catalog','Criar itens',true),
  ('catalog.edit','catalog','Editar itens e preços',true),('catalog.delete','catalog','Excluir itens',true),
  ('service_orders.view','service_orders','Ver OS',false),('service_orders.create','service_orders','Criar OS',true),
  ('service_orders.edit','service_orders','Editar OS',true),('service_orders.delete','service_orders','Cancelar OS',true),
  ('service_orders.approve','service_orders','Autorizar descontos e reabrir OS',true),('service_orders.export','service_orders','Exportar OS',false),
  ('service_orders.execute','service_orders','Executar serviços',true),('service_orders.check','service_orders','Conferir serviços',true),
  ('service_orders.authorize_self_check','service_orders','Autorizar conferência do próprio serviço',true),
  ('inventory.view','inventory','Ver estoque',false),('inventory.create','inventory','Registrar entradas e saídas',true),
  ('inventory.edit','inventory','Editar itens de estoque',true),('inventory.delete','inventory','Excluir itens de estoque',true),
  ('inventory.approve','inventory','Aprovar ajustes e inventário',true),('inventory.export','inventory','Exportar estoque',false),
  ('finance.view','finance','Ver financeiro',false),('finance.create','finance','Lançar receitas e despesas',true),
  ('finance.edit','finance','Editar lançamentos',true),('finance.delete','finance','Excluir lançamentos',true),
  ('finance.approve','finance','Aprovar e conciliar',true),('finance.export','finance','Exportar financeiro',false),
  ('commissions.view_own','commissions','Ver as próprias comissões',false),('commissions.view','commissions','Ver todas as comissões',false),
  ('commissions.edit','commissions','Configurar regras de comissão',true),('commissions.approve','commissions','Aprovar e estornar comissões',true),
  ('commissions.export','commissions','Exportar comissões',false),
  ('preparation.view','preparation','Ver kits',false),('preparation.create','preparation','Criar kits',true),
  ('preparation.edit','preparation','Editar kits',true),('preparation.delete','preparation','Excluir kits',true),
  ('schedule.view','schedule','Ver agenda',false),('schedule.create','schedule','Criar agendamentos',true),
  ('schedule.edit','schedule','Reagendar e editar',true),('schedule.delete','schedule','Cancelar agendamentos',true),
  ('schedule.approve','schedule','Confirmar solicitações',true),
  ('public_booking.view','public_booking','Ver página pública',false),('public_booking.edit','public_booking','Configurar página pública',true),
  ('reports.view','reports','Ver relatórios',false),('reports.export','reports','Exportar relatórios',false),
  ('advanced_reports.view','advanced_reports','Ver relatórios avançados',false)
) as x(code, module, name, w);

-- Preços ficam nulos até o proprietário da plataforma definir os valores.
-- Limites e módulos abaixo são uma proposta inicial, editável por SQL ou, na Fase 8, pelo painel.
insert into public.plans (code, name, sort_order) values ('START','Start',1),('PRO','Pro',2),('PREMIUM','Premium',3);
insert into public.plan_limits (plan_id, limit_code, max_value)
select p.id, v.lim, v.max from public.plans p join (values
  ('START','users',3::bigint),('START','employees',5),('START','service_orders_month',100),('START','storage_mb',500),
  ('PRO','users',10),('PRO','employees',20),('PRO','service_orders_month',500),('PRO','storage_mb',5000),
  ('PREMIUM','users',null),('PREMIUM','employees',null),('PREMIUM','service_orders_month',null),('PREMIUM','storage_mb',20000)
) v(plan, lim, max) on v.plan = p.code;
insert into public.plan_modules (plan_id, module_code)
select p.id, m.code from public.plans p join public.modules m on not m.is_core and (
  p.code = 'PREMIUM'
  or (p.code = 'PRO' and m.code not in ('public_booking','advanced_reports'))
  or (p.code = 'START' and m.code in ('customers','catalog','service_orders','schedule','reports')));

insert into public.role_templates (code, name, is_owner, sort_order) values
  ('owner','Proprietário',true,1),('admin','Administrador',false,2),('manager','Gerente',false,3),
  ('receptionist','Recepcionista',false,4),('mechanic','Mecânico',false,5),('tuner','Preparador',false,6),
  ('electrician','Eletricista',false,7),('checker','Conferente',false,8),('stock','Estoquista',false,9),('finance','Financeiro',false,10);
insert into public.role_template_permissions (template_code, permission_code)
select t.code, p.code from public.role_templates t join public.permissions p on case t.code
  when 'admin' then true
  when 'manager' then p.code not in ('roles.edit','company.edit','service_orders.authorize_self_check','finance.delete')
  when 'receptionist' then p.code ~ '^(customers|schedule|service_orders)\.(view|create|edit)$' or p.code in ('catalog.view','schedule.approve','company.view')
  when 'mechanic' then p.code in ('customers.view','catalog.view','service_orders.view','service_orders.execute','schedule.view','commissions.view_own')
  when 'electrician' then p.code in ('customers.view','catalog.view','service_orders.view','service_orders.execute','schedule.view','commissions.view_own')
  when 'tuner' then p.code in ('customers.view','catalog.view','service_orders.view','service_orders.execute','schedule.view','commissions.view_own','preparation.view','preparation.create','preparation.edit')
  when 'checker' then p.code in ('customers.view','catalog.view','service_orders.view','service_orders.execute','service_orders.check','schedule.view','commissions.view_own')
  when 'stock' then p.code ~ '^inventory\.(view|create|edit|export)$' or p.code in ('catalog.view','catalog.create','catalog.edit','service_orders.view')
  when 'finance' then p.code ~ '^(finance|commissions)\.(view|create|edit|approve|export)$' or p.code in ('customers.view','service_orders.view','reports.view','reports.export','company.view')
  else false end;
