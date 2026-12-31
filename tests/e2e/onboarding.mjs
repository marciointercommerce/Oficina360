// Fluxo completo no navegador: admin central cadastra a oficina, o dono cria a
// conta pelo convite, confirma o e-mail e administra a equipe.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { serve } from './serve.mjs';
import { newPlatformAdmin, newCnpj, db, PASSWORD } from '../backend/helpers.js';

const { chromium } = createRequire(import.meta.url)('playwright');
const SHOTS = process.env.SHOTS;
const BASE = 'http://127.0.0.1:8080', MAIL = 'http://127.0.0.1:54324/api/v1';
const server = await serve();
const browser = await chromium.launch();
const problems = [];

async function open(viewport, url = '/') {
  const ctx = await browser.newContext({ viewport, deviceScaleFactor: SHOTS ? 2 : 1, locale: 'pt-BR' });
  await ctx.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: BASE });
  const page = await ctx.newPage();
  page.on('console', m => m.type() === 'error' && problems.push(m.text()));
  page.on('pageerror', e => problems.push(String(e)));
  page.setDefaultTimeout(12000);
  await go(page, url);
  return page;
}
async function go(page, url) {
  await page.goto(new URL(url, BASE).href);
  // Liga a árvore de acessibilidade do Flutter, a mesma usada por leitores de tela.
  await page.locator('flt-semantics-placeholder').dispatchEvent('click');
}
const button = (p, name) => p.getByRole('button', { name, exact: true });
const fill = async (p, label, v) => { const f = p.getByLabel(label, { exact: true }).last(); await f.click(); await p.waitForTimeout(80);
  await p.keyboard.press('ControlOrMeta+a'); await p.keyboard.insertText(v); await p.waitForTimeout(40); };
const shot = async (p, name) => { if (SHOTS) { await p.waitForTimeout(500); await p.screenshot({ path: `${SHOTS}/${name}.png` }); } };
const text = (p, t) => p.getByText(t).first().waitFor();
const link = async p => { await button(p, 'Copiar link').click(); await text(p, 'Link copiado.'); return p.evaluate(() => navigator.clipboard.readText()); };
async function mailLink(to) {
  for (let i = 0; i < 40; i++) {
    const list = await (await fetch(`${MAIL}/search?query=${encodeURIComponent(`to:${to}`)}`)).json();
    if (list.messages?.length) {
      const m = await (await fetch(`${MAIL}/message/${list.messages[0].ID}`)).json();
      return m.HTML.match(/href="([^"]+)"/)[1].replaceAll('&amp;', '&');
    }
    await new Promise(r => setTimeout(r, 150));
  }
  throw new Error('e-mail não chegou');
}

let page;
try {
  const admin = await newPlatformAdmin();
  const desktop = { width: 1280, height: 800 };
  const id = Date.now(), owner = `dono${id}@teste.local`, shop = `Oficina Teste ${id}`;

  page = await open(desktop);
  await shot(page, '1-login');
  await fill(page, 'E-mail', admin.email); await fill(page, 'Senha', 'errada12345');
  await button(page, 'Entrar').click();
  await text(page, 'E-mail ou senha incorretos.');
  await fill(page, 'Senha', PASSWORD); await button(page, 'Entrar').click();
  await button(page, 'Cadastrar oficina').click();
  await fill(page, 'CNPJ', '11222333000182'); await button(page, 'Cadastrar').click();
  await text(page, 'Informe um CNPJ válido.');
  await fill(page, 'CNPJ', newCnpj()); await fill(page, 'Razão social', `${shop} Ltda`); await fill(page, 'Nome fantasia', shop);
  await fill(page, 'Nome do proprietário', 'Dono Teste'); await fill(page, 'E-mail do proprietário', owner);
  await button(page, 'Cadastrar').click();
  await text(page, 'Convite criado');
  const invite = await link(page);
  await button(page, 'Fechar').click();
  await shot(page, '2-plataforma');
  await page.context().close();
  console.log('ok: administração cadastra oficina e recebe o convite');

  page = await open(desktop, invite);
  await text(page, shop);
  await fill(page, 'Nome completo', 'Dono Teste'); await fill(page, 'Crie uma senha', PASSWORD);
  await shot(page, '3-convite');
  await button(page, 'Criar conta').click();
  await text(page, /Enviamos um link de confirmação/);
  await go(page, await mailLink(owner));
  await button(page, 'Aceitar convite').click();
  await text(page, 'Olá, Dono');
  await text(page, 'Usuários ativos');
  await shot(page, '4-inicio');
  console.log('ok: dono cria conta, confirma o e-mail e aceita o convite');

  await go(page, '/usuarios');
  await button(page, 'Convidar').click();
  await fill(page, 'E-mail', `mecanico${id}@teste.local`);
  await button(page, 'Perfil de acesso').click();
  await page.getByRole('menuitem', { name: 'Mecânico' }).or(button(page, 'Mecânico')).last().click();
  await button(page, 'Criar convite').click();
  await text(page, 'Convite criado'); await button(page, 'Fechar').click();
  await text(page, 'Convites pendentes');
  await shot(page, '5-usuarios');
  await go(page, '/oficina');
  await fill(page, 'Cidade', 'Campinas'); await fill(page, 'UF', 'sp');
  await button(page, 'Salvar dados').click(); await text(page, 'Dados salvos.');
  await shot(page, '6-oficina');
  await go(page, '/perfis'); await button(page, 'Novo perfil').waitFor(); await shot(page, '7-perfis');
  await go(page, '/auditoria'); await text(page, /Dados da oficina: alterado/); await shot(page, '8-auditoria');
  await go(page, '/plataforma'); await text(page, 'Olá, Dono'); // página restrita devolve ao início
  const { rows } = await db.query('select city, state from companies where trade_name = $1', [shop]);
  assert.deepEqual(rows, [{ city: 'Campinas', state: 'SP' }]);
  await page.context().close();
  console.log('ok: dono convida, edita dados, vê auditoria e não entra na área central');

  page = await open({ width: 390, height: 844 }, '/recuperar-senha');
  await fill(page, 'E-mail', owner); await button(page, 'Enviar link').click(); await text(page, /Se houver uma conta/);
  await go(page, await mailLink(owner));
  await text(page, 'Nova senha'); await fill(page, 'Nova senha', 'OutraSenha456'); await button(page, 'Salvar nova senha').click();
  await text(page, 'Olá, Dono'); await shot(page, '9-celular');
  await go(page, '/usuarios'); await text(page, 'Convites pendentes'); await shot(page, '10-celular-usuarios');
  console.log('ok: recuperação de senha no celular');
  const unexpected = problems.filter(p => !/status of 400/.test(p)); // 400 = senha errada proposital
  assert.deepEqual(unexpected, []);
} catch (e) {
  if (page && SHOTS) await page.screenshot({ path: `${SHOTS}/erro.png` }).catch(() => {});
  console.error('Erros do navegador:', problems); console.error(e); process.exitCode = 1;
} finally {
  await browser.close(); server.close(); await db.end();
}
