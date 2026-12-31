import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { db, anon, newPlatformAdmin, newCompany, addMember, ok } from './helpers.js';

let admin, a, b, bMechanic, demo;
before(async () => {
  admin = await newPlatformAdmin();
  [a, b] = await Promise.all([newCompany(admin), newCompany(admin)]);
  bMechanic = await addMember(b, 'mechanic');
  // Tabela de demonstração criada com o mesmo padrão que as próximas fases usarão.
  demo = `demo_${a.id.slice(0, 8)}`;
  await db.query(`create table public.${demo} (id uuid default gen_random_uuid(), company_id uuid not null references companies(id),
    name text, updated_at timestamptz default now(), version int default 1, primary key (company_id, id))`);
  await db.query(`select app.setup_tenant_table($1, 'customers')`, [demo]);
  await db.query(`notify pgrst, 'reload schema'`);
  for (let i = 0; i < 50; i++) {
    const { error } = await a.owner.client.from(demo).select('id').limit(1);
    if (!error) break;
    await new Promise(r => setTimeout(r, 100));
  }
});
after(async () => {
  if (demo) await db.query(`drop table if exists public.${demo}`);
  await db.query(`notify pgrst, 'reload schema'`);
  await db.end();
});

const TENANT_TABLES = ['company_settings', 'subscriptions', 'roles', 'role_permissions', 'company_members', 'member_permissions', 'audit_log'];

test('leitura: a oficina A só recebe linhas da própria empresa, mesmo pedindo as de B', async () => {
  for (const t of TENANT_TABLES) {
    const all = await ok(a.owner.client.from(t).select('company_id'));
    assert.ok(all.every(r => r.company_id === a.id), t);
    assert.deepEqual(await ok(a.owner.client.from(t).select('*').eq('company_id', b.id)), [], t);
  }
  assert.ok((await ok(a.owner.client.from('roles').select('id'))).length >= 10);
  assert.deepEqual((await ok(a.owner.client.from('companies').select('id'))).map(c => c.id), [a.id]);
  const inv = await ok(a.owner.client.from('invitations').select('id, company_id'));
  assert.ok(inv.length > 0 && inv.every(r => r.company_id === a.id));
});

test('escrita: A não altera a empresa nem as configurações de B', async () => {
  assert.deepEqual(await ok(a.owner.client.from('companies').update({ trade_name: 'Invadida' }).eq('id', b.id).select()), []);
  assert.deepEqual(await ok(a.owner.client.from('company_settings').update({ timezone: 'UTC' }).eq('company_id', b.id).select()), []);
  const { rows } = await db.query('select c.trade_name, s.timezone from companies c join company_settings s on s.company_id=c.id where c.id=$1', [b.id]);
  assert.equal(rows[0].trade_name, `Oficina ${b.cnpj}`);
  assert.equal(rows[0].timezone, 'America/Sao_Paulo');
});

test('funções: A recebe erro ao usar identificadores de B', async () => {
  const c = a.owner.client;
  const calls = [
    ['list_members', { p_company: b.id }],
    ['create_invitation', { p_company: b.id, p_email: 'x@teste.local', p_role: b.roles.admin }],
    ['update_member', { p_member: bMechanic.memberId, p_role: a.roles.admin, p_status: 'active' }],
    ['update_member', { p_member: bMechanic.memberId, p_role: b.roles.mechanic, p_status: 'suspended' }],
    ['set_member_permission', { p_member: bMechanic.memberId, p_permission: 'users.view', p_granted: true }],
    ['save_role', { p_company: b.id, p_role: b.roles.mechanic, p_name: 'X', p_permissions: [] }],
    ['save_role', { p_company: a.id, p_role: b.roles.mechanic, p_name: 'X', p_permissions: [] }],
    ['delete_role', { p_role: b.roles.stock }],
    ['create_invitation', { p_company: a.id, p_email: 'x@teste.local', p_role: b.roles.admin }],
  ];
  for (const [fn, args] of calls) {
    const { error } = await c.rpc(fn, args);
    assert.ok(error, `${fn} deveria falhar`);
    assert.ok(['forbidden', 'not_found'].includes(error.hint), `${fn}: ${error.hint} ${error.message}`);
  }
});

test('mesmos identificadores nas duas oficinas: nenhuma vê, altera ou exclui a linha da outra', async () => {
  const id = crypto.randomUUID();
  await ok(a.owner.client.from(demo).insert({ id, company_id: a.id, name: 'cliente de A' }));
  await ok(b.owner.client.from(demo).insert({ id, company_id: b.id, name: 'cliente de B' }));
  const row = await ok(a.owner.client.from(demo).select('name').eq('id', id));
  assert.deepEqual(row, [{ name: 'cliente de A' }]);
  const upd = await ok(a.owner.client.from(demo).update({ name: 'alterado por A' }).eq('id', id).select());
  assert.equal(upd.length, 1);
  await ok(a.owner.client.from(demo).delete().eq('id', id));
  assert.deepEqual(await ok(b.owner.client.from(demo).select('name').eq('id', id)), [{ name: 'cliente de B' }]);
});

test('company_id forjado é recusado ao inserir e ao mover registro', async () => {
  const forged = await a.owner.client.from(demo).insert({ company_id: b.id, name: 'forjado' });
  assert.equal(forged.error.code, '42501');
  const [mine] = await ok(a.owner.client.from(demo).insert({ company_id: a.id, name: 'meu' }).select());
  const moved = await a.owner.client.from(demo).update({ company_id: b.id }).eq('id', mine.id);
  assert.equal(moved.error.code, '42501');
});

test('quem trabalha em duas oficinas não consegue mover registros entre elas', async () => {
  const token = await ok(b.owner.client.rpc('create_invitation', { p_company: b.id, p_email: a.owner.email, p_role: b.roles.admin }));
  await ok(a.owner.client.rpc('accept_invitation', { p_token: token }));
  try {
    const [row] = await ok(a.owner.client.from(demo).insert({ company_id: a.id, name: 'x' }).select());
    const { error } = await a.owner.client.from(demo).update({ company_id: b.id }).eq('id', row.id);
    assert.equal(error.hint, 'company_immutable');
  } finally {
    await db.query('delete from employees where company_id=$1 and member_id in (select id from company_members where user_id=$2)', [b.id, a.owner.id]);
    await db.query('delete from company_members where company_id=$1 and user_id=$2', [b.id, a.owner.id]);
  }
});

test('o banco recusa vínculo cruzado mesmo com acesso privilegiado', async () => {
  await assert.rejects(db.query('update company_members set role_id=$1 where id=$2', [a.roles.admin, bMechanic.memberId]), /foreign key/);
});

test('visitante sem login não lê nenhuma tabela', async () => {
  const { rows } = await db.query(`select tablename from pg_tables where schemaname='public'`);
  for (const { tablename } of rows) {
    const { data, error } = await anon().from(tablename).select('*').limit(1);
    assert.ok(error && !data?.length, `${tablename} acessível sem login`);
  }
});

test('administrador central vê o cadastro, mas não os dados internos da oficina', async () => {
  const c = admin.client;
  assert.equal((await ok(c.from('companies').select('id').in('id', [a.id, b.id]))).length, 2);
  for (const t of [demo, 'company_members', 'roles', 'invitations', 'company_settings'])
    assert.deepEqual(await ok(c.from(t).select('company_id')), [], t);
  const { error } = await c.rpc('list_members', { p_company: a.id });
  assert.equal(error.hint, 'forbidden');
  const tables = new Set((await ok(c.from('audit_log').select('table_name').in('company_id', [a.id, b.id]))).map(r => r.table_name));
  assert.ok(tables.has('companies') && !tables.has(demo) && !tables.has('company_members'));
});

test('estrutura: toda tabela tem RLS e nada além do previsto é aberto', async () => {
  const noRls = await db.query(`select relname from pg_class where relnamespace='public'::regnamespace and relkind in ('r','p') and not relrowsecurity`);
  assert.deepEqual(noRls.rows, []);
  const anonFns = await db.query(`select proname from pg_proc where pronamespace in ('public'::regnamespace,'app'::regnamespace)
    and has_function_privilege('anon', oid, 'execute')`);
  assert.deepEqual(anonFns.rows.map(r => r.proname), ['invitation_preview']);
  const anonTables = await db.query(`select relname from pg_class where relnamespace='public'::regnamespace and relkind in ('r','p','v','m')
    and (has_table_privilege('anon', oid, 'select') or has_table_privilege('anon', oid, 'insert')
      or has_table_privilege('anon', oid, 'update') or has_table_privilege('anon', oid, 'delete'))`);
  assert.deepEqual(anonTables.rows, []);
  // Funções com privilégio elevado precisam fixar o search_path.
  const unsafe = await db.query(`select proname from pg_proc where pronamespace in ('public'::regnamespace,'app'::regnamespace)
    and prosecdef and not coalesce(proconfig::text, '') like '%search_path=%'`);
  assert.deepEqual(unsafe.rows, []);
  const views = await db.query(`select relname from pg_class where relnamespace='public'::regnamespace and relkind='v'
    and not coalesce(reloptions::text,'') like '%security_invoker=true%'`);
  assert.deepEqual(views.rows, []);
});
