// Fase 3: clientes, catálogo, ordens de serviço, conferência e fotos.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { db, newPlatformAdmin, newCompany, addMember, ok } from './helpers.js';

let admin, a, b;
before(async () => { admin = await newPlatformAdmin(); [a, b] = await Promise.all([newCompany(admin), newCompany(admin)]); });
after(() => db.end());

const uuid = () => crypto.randomUUID();
const hint = async p => (await p).error?.hint;
const one = q => ok(q.select().single());
const customer = (c, name = 'José da Silva', extra = {}) => one(c.owner.client.from('customers').insert({ company_id: c.id, name, ...extra }));
const vehicle = (c, cust, extra = {}) => one(c.owner.client.from('vehicles').insert({ company_id: c.id, customer_id: cust.id, brand: 'VW', model: 'Gol', ...extra }));
const order = async (c, cust, veh, client = c.owner.client) => {
  const id = uuid();
  await ok(client.rpc('create_service_order', { p_company: c.id, p_id: id, p_customer: cust.id, p_vehicle: veh?.id ?? null, p_odometer: 50000, p_promised_at: null, p_complaint: 'Barulho' }));
  return id;
};
const get = (c, id) => ok(c.owner.client.from('service_orders').select('*').eq('id', id).single());
const item = async (client, orderId, x = {}) => {
  const id = x.id ?? uuid();
  const r = await client.rpc('save_order_item', { p_order: orderId, p_id: id, p_kind: x.kind ?? 'service', p_catalog_item: x.catalog ?? null,
    p_description: x.description ?? 'Troca de óleo', p_unit: 'un', p_quantity: x.qty ?? 1, p_unit_price_cents: x.price ?? 10000, p_executor: x.executor ?? null });
  return { id, ...r };
};
const employee = async m => (await db.query('select id from employees where member_id=$1', [m.memberId])).rows[0].id;
const approve = async (c, id) => ok(c.owner.client.rpc('approve_order', { p_order: id, p_version: (await get(c, id)).version, p_customer_name: 'José', p_method: 'whatsapp' }));
const status = (client, id, to, note = null, v = null) => client.rpc('set_order_status', { p_order: id, p_version: v, p_to: to, p_note: note });

test('clientes: documento validado e único por oficina, busca sem acento', async () => {
  const cpf = '52998224725';
  await customer(a, 'João Conceição', { document: cpf });
  assert.equal((await a.owner.client.from('customers').insert({ company_id: a.id, name: 'Outro', document: cpf })).error.code, '23505');
  await customer(b, 'João em outra oficina', { document: cpf }); // mesmo CPF em outra oficina é permitido
  assert.equal((await a.owner.client.from('customers').insert({ company_id: a.id, name: 'Ruim', document: '52998224724' })).error.code, '23514');
  const found = await ok(a.owner.client.from('customers').select('name').like('search_text', '%conceicao%'));
  assert.deepEqual(found, [{ name: 'João Conceição' }]);
});

test('veículos: vários por cliente, placa única na oficina, sem cliente de outra', async () => {
  const c = await customer(a);
  await vehicle(a, c, { plate: 'ABC1D23' }); await vehicle(a, c, { plate: 'ABC1234' });
  assert.equal((await a.owner.client.from('vehicles').insert({ company_id: a.id, customer_id: c.id, brand: 'VW', model: 'Up', plate: 'ABC1D23' })).error.code, '23505');
  assert.equal((await a.owner.client.from('vehicles').insert({ company_id: a.id, customer_id: c.id, brand: 'VW', model: 'Up', plate: '1234' })).error.code, '23514');
  const other = await customer(b);
  assert.equal((await a.owner.client.from('vehicles').insert({ company_id: a.id, customer_id: other.id, brand: 'VW', model: 'Up' })).error.code, '23503');
  assert.equal((await a.owner.client.from('customers').delete().eq('id', c.id)).error.code, '23503'); // tem histórico
});

test('isolamento: nada da operação de B aparece, muda ou é usado por A', async () => {
  const cb = await customer(b, 'Cliente secreto'), vb = await vehicle(b, cb), ob = await order(b, cb, vb);
  const ib = await item(b.owner.client, ob); assert.equal(ib.error, null);
  const x = a.owner.client;
  for (const t of ['customers', 'vehicles', 'employees', 'catalog_items', 'service_orders', 'service_order_items', 'service_order_history', 'service_checks', 'service_order_photos', 'catalog_contributions'])
    assert.deepEqual(await ok(x.from(t).select('company_id').eq('company_id', b.id)), [], t);
  assert.deepEqual(await ok(x.rpc('list_service_orders', { p_company: b.id })), []);
  assert.deepEqual(await ok(x.rpc('service_order_counts', { p_company: b.id })), []);
  assert.deepEqual(await ok(x.from('customers').update({ name: 'Invadido' }).eq('id', cb.id).select()), []);
  const calls = [
    ['create_service_order', { p_company: b.id, p_id: uuid(), p_customer: cb.id, p_vehicle: null, p_odometer: null, p_promised_at: null, p_complaint: '' }],
    ['update_service_order', { p_order: ob, p_version: null, p_odometer: 1, p_promised_at: null, p_complaint: '', p_diagnosis: '', p_notes: '' }],
    ['set_order_discount', { p_order: ob, p_version: null, p_discount_cents: 1 }],
    ['approve_order', { p_order: ob, p_version: null, p_customer_name: 'X Y', p_method: 'phone' }],
    ['set_order_status', { p_order: ob, p_version: null, p_to: 'canceled', p_note: 'motivo' }],
    ['delete_order_item', { p_item: ib.id }], ['execute_service', { p_item: ib.id, p_done: true, p_notes: '' }],
    ['check_service', { p_item: ib.id, p_approved: true, p_notes: '', p_self_reason: 'motivo' }],
    ['add_order_photo', { p_order: ob, p_item: null, p_path: 'x', p_caption: '' }],
    ['import_master_items', { p_company: b.id, p_items: [uuid()] }]];
  for (const [fn, args] of calls) assert.equal(await hint(x.rpc(fn, args)), 'forbidden', fn);
  assert.equal((await item(x, ob)).error.hint, 'forbidden');
  assert.equal(await hint(x.rpc('create_service_order', { p_company: a.id, p_id: uuid(), p_customer: cb.id, p_vehicle: null, p_odometer: null, p_promised_at: null, p_complaint: '' })), 'not_found');
  const mine = await order(a, await customer(a));
  assert.equal((await item(x, mine, { id: ib.id })).error.hint, 'not_found');
  assert.equal((await item(x, mine, { executor: await employeeOfOwner(b) })).error.hint, 'not_found');
  assert.deepEqual(await ok(admin.client.from('customers').select('id')), []);
  assert.deepEqual(await ok(admin.client.from('service_orders').select('id')), []);
});
const employeeOfOwner = async c => (await db.query('select e.id from employees e join company_members m on m.id=e.member_id where m.company_id=$1 and m.user_id=$2', [c.id, c.owner.id])).rows[0].id;

test('OS: escrita direta recusada, numeração sem furo nem repetição em paralelo, reenvio não duplica', async () => {
  const c = await newCompany(admin), cust = await customer(c);
  for (const t of ['service_orders', 'service_order_items', 'service_checks', 'service_order_history'])
    assert.equal((await c.owner.client.from(t).insert({ company_id: c.id })).error.code, '42501', t);
  const ids = await Promise.all(Array.from({ length: 8 }, () => order(c, cust)));
  const nums = await ok(c.owner.client.from('service_orders').select('number').in('id', ids).order('number'));
  assert.deepEqual(nums.map(r => r.number), [1, 2, 3, 4, 5, 6, 7, 8]);
  await ok(c.owner.client.rpc('create_service_order', { p_company: c.id, p_id: ids[0], p_customer: cust.id, p_vehicle: null, p_odometer: 1, p_promised_at: null, p_complaint: 'reenvio' }));
  assert.equal((await ok(c.owner.client.from('service_orders').select('id'))).length, 8);
});

test('OS: totais, desconto autorizado, preço abaixo da tabela e conflito de versão', async () => {
  const cust = await customer(a), id = await order(a, cust), o = a.owner.client;
  const desk = await addMember(a, 'receptionist');
  const cat = await one(o.from('catalog_items').insert({ company_id: a.id, kind: 'part', name: `Peça ${uuid()}`, category_code: 'engine', price_cents: 5000 }));
  await ok(desk.client.rpc('save_order_item', { p_order: id, p_id: uuid(), p_kind: 'part', p_catalog_item: cat.id, p_description: 'Peça', p_unit: 'L', p_quantity: 2.5, p_unit_price_cents: 5000, p_executor: null }));
  assert.equal((await get(a, id)).total_cents, 12500);
  assert.equal((await item(desk.client, id, { kind: 'part', catalog: cat.id, price: 4999 })).error.hint, 'forbidden');
  assert.equal(await hint(desk.client.rpc('set_order_discount', { p_order: id, p_version: null, p_discount_cents: 100 })), 'forbidden');
  const v = (await get(a, id)).version;
  await ok(o.rpc('set_order_discount', { p_order: id, p_version: v, p_discount_cents: 2500 }));
  assert.equal((await get(a, id)).total_cents, 10000);
  assert.equal(await hint(o.rpc('set_order_discount', { p_order: id, p_version: v, p_discount_cents: 0 })), 'conflict');
  assert.equal(await hint(o.rpc('set_order_discount', { p_order: id, p_version: null, p_discount_cents: 99999 })), 'invalid');
  await ok(o.from('catalog_items').update({ price_cents: 9900 }).eq('id', cat.id)); // reajuste não muda OS antiga
  assert.equal((await get(a, id)).total_cents, 10000);
});

test('fluxo: aprovação, execução, conferência por outra pessoa, correção, finalização e entrega', async () => {
  const c = await newCompany(admin), cust = await customer(c), veh = await vehicle(c, cust), id = await order(c, cust, veh);
  const [mech, checker] = [await addMember(c, 'mechanic'), await addMember(c, 'checker')];
  const o = c.owner.client, emp = await employee(mech);
  const it = await item(o, id, { executor: emp }); assert.equal(it.error, null);
  const exec = (u, done) => u.client.rpc('execute_service', { p_item: it.id, p_done: done, p_notes: 'ok' });
  const check = (u, yes, notes = '', reason = null) => u.client.rpc('check_service', { p_item: it.id, p_approved: yes, p_notes: notes, p_self_reason: reason });
  assert.equal(await hint(exec(mech, true)), 'not_approved');
  assert.equal(await hint(mech.client.rpc('approve_order', { p_order: id, p_version: null, p_customer_name: 'Zé', p_method: 'phone' })), 'forbidden');
  await approve(c, id);
  assert.equal(await hint(exec(checker, true)), 'forbidden');              // serviço é de outro
  await ok(exec(mech, false)); assert.equal((await get(c, id)).status, 'in_progress');
  assert.equal(await hint(o.rpc('delete_order_item', { p_item: it.id })), 'already_started');
  await ok(exec(mech, true)); assert.equal((await get(c, id)).status, 'awaiting_check');
  assert.equal(await hint(check(mech, true)), 'forbidden');                // mecânico não confere
  assert.equal(await hint(status(o, id, 'finished')), 'check_required');
  assert.equal(await hint(check(checker, false)), 'invalid');              // devolução exige motivo
  await ok(check(checker, false, 'Vazamento')); assert.equal((await get(c, id)).status, 'in_progress');
  await ok(exec(mech, true)); await ok(check(checker, true));
  await item(o, id, { kind: 'part', price: 3000, description: 'Filtro' });
  assert.equal(await hint(status(o, id, 'finished')), 'approval_required'); // valor subiu
  await approve(c, id); await ok(status(o, id, 'finished'));
  assert.equal((await item(o, id)).error.hint, 'order_closed');
  assert.equal(await hint(status(mech.client, id, 'in_progress', 'motivo')), 'forbidden');
  assert.equal(await hint(status(o, id, 'quote')), 'invalid_transition');
  await ok(status(o, id, 'delivered'));
  const end = await get(c, id); assert.ok(end.finished_at && end.delivered_at);
  const checks = await ok(o.from('service_checks').select('result, checker_id, self_check_reason').order('created_at'));
  assert.deepEqual(checks.map(x => x.result), ['rejected', 'approved']);
  assert.equal(checks[1].checker_id, checker.memberId);
  const hist = (await ok(o.from('service_order_history').select('to_status').order('id'))).map(h => h.to_status);
  assert.deepEqual(hist, ['quote', 'approved', 'in_progress', 'awaiting_check', 'in_progress', 'awaiting_check', 'awaiting_check', 'finished', 'delivered']);
  assert.equal((await ok(o.from('vehicles').select('odometer_km').eq('id', veh.id).single())).odometer_km, 50000);
});

test('conferência do próprio serviço: proibida, sem contorno, exceção só com autorização e motivo', async () => {
  const c = await newCompany(admin), cust = await customer(c), id = await order(c, cust);
  const m = await addMember(c, 'checker'), emp = await employee(m);
  const it = await item(c.owner.client, id, { executor: emp });
  await approve(c, id);
  await ok(m.client.rpc('execute_service', { p_item: it.id, p_done: true, p_notes: '' }));
  const check = (u, r) => u.rpc('check_service', { p_item: it.id, p_approved: true, p_notes: '', p_self_reason: r });
  assert.equal(await hint(check(m.client, 'urgente demais')), 'self_check');
  await ok(c.owner.client.from('employees').update({ member_id: null }).eq('id', emp)); // desligar não contorna
  assert.equal(await hint(check(m.client, 'urgente demais')), 'self_check');
  await ok(c.owner.client.rpc('set_member_permission', { p_member: m.memberId, p_permission: 'service_orders.authorize_self_check', p_granted: true }));
  assert.equal(await hint(check(m.client, null)), 'self_check_reason');
  await ok(check(m.client, 'Único técnico no sábado'));
  const [row] = await ok(c.owner.client.from('service_checks').select('self_check_reason'));
  assert.equal(row.self_check_reason, 'Único técnico no sábado');
});

test('duas conferências simultâneas do mesmo serviço: só uma vale', async () => {
  const c = await newCompany(admin), id = await order(c, await customer(c));
  const [k1, k2, m] = [await addMember(c, 'checker'), await addMember(c, 'checker'), await addMember(c, 'mechanic')];
  const it = await item(c.owner.client, id, { executor: await employee(m) }); await approve(c, id);
  await ok(m.client.rpc('execute_service', { p_item: it.id, p_done: true, p_notes: '' }));
  const res = await Promise.all([k1, k2].map(k => k.client.rpc('check_service', { p_item: it.id, p_approved: true, p_notes: '', p_self_reason: null })));
  assert.equal(res.filter(r => !r.error).length, 1);
});

test('cancelamento exige permissão e motivo; assinatura vencida não cria OS, mas consulta', async () => {
  const c = await newCompany(admin), cust = await customer(c), id = await order(c, cust), desk = await addMember(c, 'receptionist');
  assert.equal(await hint(status(desk.client, id, 'canceled', 'desistiu')), 'forbidden');
  assert.equal(await hint(status(c.owner.client, id, 'canceled')), 'invalid');
  await ok(status(c.owner.client, id, 'canceled', 'Cliente desistiu'));
  await ok(admin.client.rpc('platform_set_subscription', { p_company: c.id, p_plan_code: 'PRO', p_status: 'trialing', p_billing_cycle: 'monthly', p_trial_ends_at: '2020-01-01', p_period_end: null }));
  await assert.rejects(order(c, cust), /forbidden/);
  assert.equal((await ok(c.owner.client.rpc('list_service_orders', { p_company: c.id, p_search: 'jose' }))).length, 1);
});

test('limites do plano: OS por mês e colaboradores', async () => {
  const c = await newCompany(admin), cust = await customer(c), base = uuid().slice(0, 8);
  await db.query(`insert into service_orders (id, company_id, number, customer_id) select gen_random_uuid(), $1, 1000 + g, $2 from generate_series(1, 499) g`, [c.id, cust.id]);
  await order(c, cust);
  await assert.rejects(order(c, cust), /plan_limit/);
  const s = await newCompany(admin, 'START'); // 5 colaboradores, um já é o dono
  const res = await Promise.all([1, 2, 3, 4, 5, 6].map(i => s.owner.client.from('employees').insert({ company_id: s.id, name: `Pessoa ${base} ${i}` })));
  assert.equal(res.filter(r => !r.error).length, 4);
});

test('catálogo: sugestão, duplicidade, ajuste, aprovação, importação e preço privado', async () => {
  const name = `Troca de rebimboca ${uuid().slice(0, 8)}`, x = a.owner.client;
  const send = (cl, co, id, n = name) => cl.rpc('submit_contribution', { p_company: co, p_id: id, p_kind: 'service', p_name: n, p_category: 'engine', p_description: 'd', p_application: '', p_unit: 'sv', p_procedure: '', p_minutes: 30 });
  const review = (cl, id, d, note = '', m = null) => cl.rpc('platform_review_contribution', { p_id: id, p_decision: d, p_note: note, p_master: m });
  assert.ok((await ok(x.rpc('find_similar_items', { p_name: 'troca de oleo e filtros' }))).some(r => r.name === 'Troca de óleo e filtro'));
  assert.equal(await hint(send(x, a.id, null, 'TROCA DE OLEO E FILTRO')), 'duplicate');
  const id = await ok(send(x, a.id, null));
  assert.equal(await hint(review(x, id, 'approved')), 'forbidden');
  assert.equal(await hint(review(admin.client, id, 'changes_requested')), 'invalid');
  await ok(review(admin.client, id, 'changes_requested', 'Detalhe melhor'));
  await ok(send(x, a.id, id));
  const master = await ok(review(admin.client, id, 'approved'));
  assert.equal(await hint(review(admin.client, id, 'rejected', 'tarde')), 'not_found');
  for (const c of [a, b]) assert.equal(await ok(c.owner.client.rpc('import_master_items', { p_company: c.id, p_items: [master] })), 1);
  assert.equal(await ok(x.rpc('import_master_items', { p_company: a.id, p_items: [master] })), 0);
  await ok(x.from('catalog_items').update({ price_cents: 12345 }).eq('master_item_id', master));
  const seenByB = await ok(b.owner.client.from('catalog_items').select('price_cents').eq('master_item_id', master));
  assert.deepEqual(seenByB, [{ price_cents: null }]);
  assert.deepEqual(await ok(admin.client.from('catalog_items').select('id')), []);
  const cols = (await db.query(`select column_name from information_schema.columns where table_name in ('master_items','catalog_contributions') and column_name ~ 'price|cost|margin|supplier'`)).rows;
  assert.deepEqual(cols, []);
  const m = await ok(admin.client.from('master_items').select('*').eq('id', master).single());
  const save = v => admin.client.rpc('platform_save_master_item', { p_id: master, p_version: v, p_kind: 'service', p_name: name, p_category: 'engine', p_description: 'nova', p_application: '', p_unit: 'sv', p_procedure: '', p_minutes: 45, p_status: 'active' });
  await ok(save(m.version)); assert.equal(await hint(save(m.version)), 'conflict');
  assert.equal((await ok(admin.client.from('master_item_versions').select('version').eq('item_id', master))).length, 2);
  assert.equal((await x.from('master_items').update({ name: 'x' }).eq('id', master)).error.code, '42501');
});

test('fotos: bucket privado, só da própria oficina, tipo restrito e limite do plano', async () => {
  const id = await order(a, await customer(a)), png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
  const bucket = u => u.client.storage.from('os-photos'), path = `${a.id}/${id}/${uuid()}.png`, opt = { contentType: 'image/png' };
  assert.ok((await bucket(b.owner).upload(path, png, opt)).error);
  assert.ok((await bucket(a.owner).upload(`${b.id}/${id}/x.png`, png, opt)).error);
  assert.ok((await bucket(a.owner).upload(path + '.html', Buffer.from('<script>'), { contentType: 'text/html' })).error);
  assert.equal((await bucket(a.owner).upload(path, png, opt)).error, null);
  const add = p => a.owner.client.rpc('add_order_photo', { p_order: id, p_item: null, p_path: p, p_caption: 'Antes' });
  assert.equal(await hint(add(`${a.id}/${id}/nao-existe.png`)), 'not_found');
  const pid = await ok(add(path));
  assert.equal((await bucket(a.owner).createSignedUrl(path, 60)).error, null);
  assert.ok((await bucket(b.owner).createSignedUrl(path, 60)).error);
  assert.ok((await bucket(b.owner).download(path)).error);
  await bucket(b.owner).remove([path]);
  assert.equal((await bucket(a.owner).download(path)).error, null);
  await ok(a.owner.client.rpc('delete_order_photo', { p_photo: pid }));
  assert.equal((await ok(bucket(a.owner).remove([path]))).length, 1);
  const s = await newCompany(admin, 'START');
  await db.query(`insert into storage.objects (bucket_id, name, metadata) values ('os-photos', $1, '{"size": 600000000}')`, [`${s.id}/cheio.png`]);
  assert.ok((await bucket(s.owner).upload(`${s.id}/${uuid()}/x.png`, png, opt)).error);
});
