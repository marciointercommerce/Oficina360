import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { db, anon, service, PASSWORD, newUser, newCnpj, newPlatformAdmin, newCompany, addMember, ok } from './helpers.js';

let admin;
before(async () => { admin = await newPlatformAdmin(); });
after(() => db.end());

const hint = async p => (await p).error?.hint;
const ctx = async u => ok(u.client.rpc('my_context'));

test('login: senha errada falha, senha certa entra, sem login não há contexto', async () => {
  const u = await newUser('Maria');
  const bad = await anon().auth.signInWithPassword({ email: u.email, password: 'errada12345' });
  assert.ok(bad.error);
  const c = await ctx(u);
  assert.equal(c.full_name, 'Maria');
  assert.deepEqual(c.companies, []);
  assert.equal(c.platform_role, null);
  assert.ok((await anon().rpc('my_context')).error);
});

test('login: senha fraca é recusada no cadastro', async () => {
  const { error } = await anon().auth.signUp({ email: `fraca${Date.now()}@teste.local`, password: '12345' });
  assert.equal(error.code, 'weak_password');
});

test('CNPJ: numérico, alfanumérico e inválidos', async () => {
  const v = async s => (await db.query('select app.is_valid_cnpj(app.normalize_cnpj($1)) v', [s])).rows[0].v;
  assert.equal(await v('11.222.333/0001-81'), true);
  assert.equal(await v('12.abc.345/01de-35'), true);
  for (const s of ['11.222.333/0001-82', '00000000000000', '12ABC34501DE36', '123', '', null]) assert.equal(await v(s), false, s);
});

test('cadastro: só a administração central cria oficina, CNPJ é único e validado', async () => {
  const c = await newCompany(admin);
  const args = { p_cnpj: newCnpj(), p_legal_name: 'Teste Ltda', p_trade_name: 'Teste', p_owner_name: 'X', p_owner_email: 'x@teste.local', p_plan_code: 'PRO' };
  assert.equal(await hint(c.owner.client.rpc('platform_create_company', args)), 'forbidden');
  const support = await newPlatformAdmin('support');
  assert.equal(await hint(support.client.rpc('platform_create_company', args)), 'forbidden');
  assert.equal(await hint(admin.client.rpc('platform_create_company', { ...args, p_cnpj: c.cnpj })), 'duplicate_cnpj');
  assert.equal(await hint(admin.client.rpc('platform_create_company', { ...args, p_cnpj: '11222333000182' })), 'invalid_cnpj');
  const [me] = (await ctx(c.owner)).companies;
  assert.equal(me.is_owner, true);
  assert.equal(me.access, 'full');
  assert.equal(me.subscription_status, 'trialing');
});

test('cadastro: a oficina edita contato, mas não CNPJ, razão social nem status', async () => {
  const c = await newCompany(admin);
  await ok(c.owner.client.from('companies').update({ city: 'Curitiba', state: 'PR' }).eq('id', c.id));
  for (const patch of [{ cnpj: newCnpj() }, { legal_name: 'Outra' }, { status: 'active' }])
    assert.equal((await c.owner.client.from('companies').update(patch).eq('id', c.id)).error.code, '42501');
  assert.equal((await c.owner.client.from('subscriptions').update({ status: 'active' }).eq('company_id', c.id)).error.code, '42501');
});

test('convite: e-mail precisa bater, uso único, revogação e expiração', async () => {
  const c = await newCompany(admin);
  const u = await newUser(), other = await newUser();
  const invite = () => ok(c.owner.client.rpc('create_invitation', { p_company: c.id, p_email: u.email.toUpperCase(), p_role: c.roles.mechanic }));
  const first = await invite();
  const second = await invite();
  assert.equal(await hint(u.client.rpc('accept_invitation', { p_token: first })), 'invalid_invitation'); // substituído
  assert.equal(await hint(other.client.rpc('accept_invitation', { p_token: second })), 'email_mismatch');
  assert.equal((await ok(anon().rpc('invitation_preview', { p_token: second })))[0].email, u.email);
  assert.deepEqual(await ok(anon().rpc('invitation_preview', { p_token: 'chute' })), []);
  await db.query(`update invitations set expires_at = now() - interval '1 minute' where company_id=$1 and email=$2`, [c.id, u.email]);
  assert.equal(await hint(u.client.rpc('accept_invitation', { p_token: second })), 'invalid_invitation');
  const third = await invite();
  await ok(u.client.rpc('accept_invitation', { p_token: third }));
  assert.equal(await hint(u.client.rpc('accept_invitation', { p_token: third })), 'invalid_invitation');
  assert.equal((await c.owner.client.from('invitations').select('token_hash')).error.code, '42501');
});

test('permissões: mecânico não gerencia usuários; suspensão tem efeito imediato na mesma sessão', async () => {
  const c = await newCompany(admin);
  const m = await addMember(c, 'mechanic');
  assert.equal(await hint(m.client.rpc('list_members', { p_company: c.id })), 'forbidden');
  assert.deepEqual(await ok(m.client.from('roles').select('id')), []);
  assert.deepEqual(await ok(m.client.from('audit_log').select('id')), []);
  assert.equal((await ctx(m)).companies.length, 1);
  await ok(c.owner.client.rpc('update_member', { p_member: m.memberId, p_role: c.roles.mechanic, p_status: 'suspended' }));
  assert.equal((await ctx(m)).companies.length, 0);
  assert.deepEqual(await ok(m.client.from('companies').select('id')), []);
});

test('permissões individuais: conceder, negar e voltar ao perfil', async () => {
  const c = await newCompany(admin);
  const m = await addMember(c, 'mechanic');
  const set = v => ok(c.owner.client.rpc('set_member_permission', { p_member: m.memberId, p_permission: 'users.view', p_granted: v }));
  const can = async () => (await ctx(m)).companies[0].permissions.includes('users.view');
  assert.equal(await can(), false);
  await set(true); assert.equal(await can(), true);
  await set(false); assert.equal(await can(), false);
  await set(null); assert.equal(await can(), false);
});

test('escalada de privilégio: ninguém concede o que não tem nem mexe em quem pode mais', async () => {
  const c = await newCompany(admin);
  const [manager, adm, mech] = [await addMember(c, 'manager'), await addMember(c, 'admin'), await addMember(c, 'mechanic')];
  const g = manager.client;
  const esc = 'privilege_escalation';
  assert.equal(await hint(g.rpc('create_invitation', { p_company: c.id, p_email: 'n@teste.local', p_role: c.roles.owner })), esc);
  assert.equal(await hint(g.rpc('create_invitation', { p_company: c.id, p_email: 'n@teste.local', p_role: c.roles.admin })), esc);
  assert.equal(await hint(g.rpc('update_member', { p_member: mech.memberId, p_role: c.roles.admin, p_status: 'active' })), esc);
  assert.equal(await hint(g.rpc('update_member', { p_member: adm.memberId, p_role: c.roles.mechanic, p_status: 'active' })), esc);
  assert.equal(await hint(g.rpc('update_member', { p_member: manager.memberId, p_role: c.roles.admin, p_status: 'active' })), 'self_change');
  assert.equal(await hint(g.rpc('set_member_permission', { p_member: mech.memberId, p_permission: 'roles.edit', p_granted: true })), esc);
  assert.equal(await hint(g.rpc('save_role', { p_company: c.id, p_role: null, p_name: 'Super', p_permissions: ['roles.edit'] })), 'forbidden');
  // Administrador tem todas as permissões, mas não é proprietário.
  const { rows } = await db.query('select m.id from company_members m join roles r on r.id=m.role_id where m.company_id=$1 and r.is_owner', [c.id]);
  assert.equal(await hint(adm.client.rpc('update_member', { p_member: rows[0].id, p_role: c.roles.mechanic, p_status: 'suspended' })), esc);
  // Escrita direta nas tabelas de acesso é recusada até para o proprietário.
  for (const [t, row] of [['company_members', { company_id: c.id, user_id: mech.id, role_id: c.roles.owner }],
    ['member_permissions', { company_id: c.id, member_id: mech.memberId, permission_code: 'users.view', granted: true }],
    ['platform_admins', { user_id: c.owner.id, role: 'owner' }]])
    assert.equal((await c.owner.client.from(t).insert(row)).error.code, '42501', t);
  // Dentro do próprio alcance, o gerente trabalha normalmente.
  await ok(g.rpc('update_member', { p_member: mech.memberId, p_role: c.roles.checker, p_status: 'active' }));
});

test('dois proprietários se rebaixando ao mesmo tempo: sempre sobra ao menos um', async () => {
  const c = await newCompany(admin);
  const o2 = await addMember(c, 'owner');
  const { rows } = await db.query('select id from company_members where company_id=$1 and user_id=$2', [c.id, c.owner.id]);
  const res = await Promise.all([
    c.owner.client.rpc('update_member', { p_member: o2.memberId, p_role: c.roles.mechanic, p_status: 'active' }),
    o2.client.rpc('update_member', { p_member: rows[0].id, p_role: c.roles.mechanic, p_status: 'active' })]);
  assert.equal(res.filter(r => !r.error).length, 1);
  const n = await db.query(`select count(*)::int n from company_members m join roles r on r.id=m.role_id where m.company_id=$1 and r.is_owner and m.status='active'`, [c.id]);
  assert.equal(n.rows[0].n, 1);
});

test('perfis: criar, alterar, impedir duplicado, proteger Proprietário e perfil em uso', async () => {
  const c = await newCompany(admin);
  const o = c.owner.client;
  const id = await ok(o.rpc('save_role', { p_company: c.id, p_role: null, p_name: 'Lavador', p_permissions: ['users.view'] }));
  await ok(o.rpc('save_role', { p_company: c.id, p_role: id, p_name: 'Lavador', p_permissions: ['audit.view'] }));
  assert.deepEqual((await ok(o.from('role_permissions').select('permission_code').eq('role_id', id))).map(r => r.permission_code), ['audit.view']);
  assert.equal(await hint(o.rpc('save_role', { p_company: c.id, p_role: null, p_name: 'LAVADOR', p_permissions: [] })), 'duplicate');
  assert.equal(await hint(o.rpc('save_role', { p_company: c.id, p_role: c.roles.owner, p_name: 'X', p_permissions: [] })), 'invalid');
  await addMember(c, 'mechanic');
  assert.equal(await hint(o.rpc('delete_role', { p_role: c.roles.mechanic })), 'in_use');
  await ok(o.rpc('delete_role', { p_role: id }));
});

test('limite do plano: convites simultâneos não ultrapassam o START (3 usuários)', async () => {
  const c = await newCompany(admin, 'START');
  const res = await Promise.all([1, 2, 3, 4, 5].map(i => c.owner.client.rpc('create_invitation',
    { p_company: c.id, p_email: `p${i}-${c.cnpj}@teste.local`, p_role: c.roles.mechanic })));
  assert.equal(res.filter(r => !r.error).length, 2);
  assert.ok(res.filter(r => r.error).every(r => r.error.hint === 'plan_limit'));
});

test('assinatura: teste vencido vira somente leitura; suspensão bloqueia; reativação devolve', async () => {
  const c = await newCompany(admin);
  const o = c.owner.client, access = async () => (await ctx(c.owner)).companies[0].access;
  const sub = (status, trial, end) => ok(admin.client.rpc('platform_set_subscription', { p_company: c.id, p_plan_code: 'PRO',
    p_status: status, p_billing_cycle: 'monthly', p_trial_ends_at: trial, p_period_end: end }));
  const day = n => new Date(Date.now() + n * 864e5).toISOString();
  await sub('trialing', day(-1), null);
  assert.equal(await access(), 'read_only');
  assert.ok((await ok(o.rpc('list_members', { p_company: c.id }))).length === 1);
  assert.equal(await hint(o.rpc('create_invitation', { p_company: c.id, p_email: 'n@teste.local', p_role: c.roles.mechanic })), 'forbidden');
  assert.deepEqual(await ok(o.from('companies').update({ city: 'X' }).eq('id', c.id).select()), []);
  await sub('past_due', null, day(-3)); assert.equal(await access(), 'full');       // dentro da tolerância
  await sub('past_due', null, day(-30)); assert.equal(await access(), 'read_only');
  await sub('canceled', null, day(5)); assert.equal(await access(), 'full');        // período já pago
  await sub('active', null, null); assert.equal(await access(), 'full');
  await ok(admin.client.rpc('platform_set_company_status', { p_company: c.id, p_status: 'suspended' }));
  assert.equal(await access(), 'blocked');
  assert.equal(await hint(o.rpc('list_members', { p_company: c.id })), 'forbidden');
  await ok(admin.client.rpc('platform_set_company_status', { p_company: c.id, p_status: 'active' }));
  assert.equal(await access(), 'full');
});

test('módulos por CNPJ: ligar em uma oficina não muda a outra, e a oficina não liga sozinha', async () => {
  const [c, d] = await Promise.all([newCompany(admin), newCompany(admin)]);
  const has = async x => (await ctx(x.owner)).companies[0].permissions.includes('public_booking.edit');
  assert.equal(await has(c), false); // PRO não inclui
  assert.equal(await hint(c.owner.client.rpc('platform_set_module', { p_company: c.id, p_module: 'public_booking', p_enabled: true })), 'forbidden');
  await ok(admin.client.rpc('platform_set_module', { p_company: c.id, p_module: 'public_booking', p_enabled: true }));
  assert.equal(await has(c), true); assert.equal(await has(d), false);
  await ok(admin.client.rpc('platform_set_module', { p_company: c.id, p_module: 'public_booking', p_enabled: null }));
  assert.equal(await has(c), false);
});

test('auditoria: registra quem fez, só o que mudou, sem segredos, e não pode ser alterada', async () => {
  const c = await newCompany(admin);
  // Perfis padrão não poluem a trilha; mudanças feitas por pessoas, sim.
  const roleRows = () => ok(c.owner.client.from('audit_log').select('id').in('table_name', ['roles', 'role_permissions']));
  assert.equal((await roleRows()).length, 0);
  await ok(c.owner.client.rpc('save_role', { p_company: c.id, p_role: null, p_name: 'Novo', p_permissions: ['users.view'] }));
  assert.equal((await roleRows()).length, 2);
  await ok(c.owner.client.from('companies').update({ city: 'Santos' }).eq('id', c.id));
  const [e] = await ok(c.owner.client.from('audit_log').select('*').eq('table_name', 'companies').eq('action', 'update').order('id', { ascending: false }).limit(1));
  assert.equal(e.actor_id, c.owner.id);
  assert.deepEqual(e.new_data, { city: 'Santos' });
  assert.deepEqual(e.old_data, { city: null });
  const inv = await ok(c.owner.client.from('audit_log').select('new_data').eq('table_name', 'invitations'));
  assert.ok(inv.length && inv.every(r => !JSON.stringify(r).includes('token_hash')));
  assert.equal((await c.owner.client.from('audit_log').delete().eq('id', e.id)).error.code, '42501');
  assert.ok((await service.from('audit_log').delete().eq('id', e.id)).error);
  await assert.rejects(db.query('update audit_log set action=$1 where id=$2', ['insert', e.id]), /auditoria/);
});

test('administração: a busca encontra por CNPJ formatado e por nome; oficinas não usam', async () => {
  const c = await newCompany(admin);
  const fmt = c.cnpj.replace(/^(..)(...)(...)(....)(..)$/, '$1.$2.$3/$4-$5');
  const rows = await ok(admin.client.rpc('platform_companies', { p_search: fmt }));
  assert.deepEqual(rows.map(r => r.id), [c.id]);
  assert.equal(rows[0].active_users, 1);
  assert.deepEqual(await ok(admin.client.rpc('platform_companies', { p_search: '%_nada_%' })), []);
  assert.equal(await hint(c.owner.client.rpc('platform_companies', {})), 'forbidden');
});
