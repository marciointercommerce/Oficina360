// Testes de integração contra a pilha local real do Supabase (Auth + API + Postgres).
// As chaves padrão são as chaves públicas de demonstração do Supabase local.
import { createClient } from '@supabase/supabase-js';
import pg from 'pg';
import { randomBytes, randomInt } from 'node:crypto';

const URL = process.env.SUPABASE_URL ?? 'http://127.0.0.1:54321';
const ANON = process.env.SUPABASE_ANON_KEY;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY;
const DB = process.env.SUPABASE_DB_URL ?? 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
if (!ANON || !SERVICE) throw new Error('Defina SUPABASE_ANON_KEY e SUPABASE_SERVICE_ROLE_KEY (veja INSTALLATION.md).');
if (!/127\.0\.0\.1|localhost/.test(URL) || !/127\.0\.0\.1|localhost/.test(DB))
  throw new Error('Estes testes criam dados: só podem rodar contra o ambiente local.');

const opts = { auth: { persistSession: false, autoRefreshToken: false } };
export const db = new pg.Pool({ connectionString: DB, max: 5 });
export const service = createClient(URL, SERVICE, opts);
export const anon = () => createClient(URL, ANON, opts);
export const PASSWORD = 'SenhaForte123';

const uid = () => randomBytes(6).toString('hex');

export function checkDigits(base) {
  const w = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
  let s = base;
  for (const n of [12, 13]) {
    const r = [...s].reduce((a, c, i) => a + (c.charCodeAt(0) - 48) * w[13 - n + i], 0) % 11;
    s += r < 2 ? 0 : 11 - r;
  }
  return s;
}
export const newCnpj = () => checkDigits(String(randomInt(1e7, 1e8)) + '0001');

export async function newUser(name = 'Pessoa') {
  const email = `${uid()}@teste.local`;
  const { data, error } = await service.auth.admin.createUser({
    email, password: PASSWORD, email_confirm: true, user_metadata: { full_name: name } });
  if (error) throw error;
  const client = anon();
  const login = await client.auth.signInWithPassword({ email, password: PASSWORD });
  if (login.error) throw login.error;
  return { id: data.user.id, email, client };
}

export async function newPlatformAdmin(role = 'admin') {
  const u = await newUser('Admin da plataforma');
  await db.query('insert into platform_admins (user_id, role) values ($1, $2)', [u.id, role]);
  return u;
}

export async function ok(promise) {
  const { data, error } = await promise;
  if (error) throw new Error(`${error.code} ${error.hint}: ${error.message}`);
  return data;
}

// Cria uma oficina completa pelo caminho real: admin central -> convite -> aceite.
export async function newCompany(admin, plan = 'PRO') {
  const owner = await newUser('Dono');
  const cnpj = newCnpj();
  const [row] = await ok(admin.client.rpc('platform_create_company', {
    p_cnpj: cnpj, p_legal_name: `Oficina ${cnpj} Ltda`, p_trade_name: `Oficina ${cnpj}`,
    p_owner_name: 'Dono', p_owner_email: owner.email, p_plan_code: plan }));
  await ok(owner.client.rpc('accept_invitation', { p_token: row.invitation_token }));
  const roles = Object.fromEntries((await db.query(
    'select template_code, id from roles where company_id = $1', [row.company_id])).rows.map(r => [r.template_code, r.id]));
  return { id: row.company_id, cnpj, owner, roles };
}

export async function addMember(company, role) {
  const user = await newUser(role);
  const token = await ok(company.owner.client.rpc('create_invitation', {
    p_company: company.id, p_email: user.email, p_role: company.roles[role] }));
  await ok(user.client.rpc('accept_invitation', { p_token: token }));
  const { rows } = await db.query('select id from company_members where company_id=$1 and user_id=$2', [company.id, user.id]);
  return { ...user, memberId: rows[0].id };
}
