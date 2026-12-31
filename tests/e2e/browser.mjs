// Apoio comum aos testes de navegador.
import { createRequire } from 'node:module';
import { serve } from './serve.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');
export const SHOTS = process.env.SHOTS;
export const BASE = 'http://127.0.0.1:8080';
export const problems = [];
const server = await serve();
const browser = await chromium.launch();

export async function go(page, url) {
  await page.goto(new URL(url, BASE).href);
  // Liga a árvore de acessibilidade do Flutter, a mesma usada por leitores de tela.
  await page.locator('flt-semantics-placeholder').dispatchEvent('click');
}
export async function open(viewport, url = '/') {
  const ctx = await browser.newContext({ viewport, deviceScaleFactor: SHOTS ? 2 : 1, locale: 'pt-BR' });
  await ctx.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: BASE });
  const page = await ctx.newPage();
  page.on('console', m => m.type() === 'error' && problems.push(m.text()));
  page.on('pageerror', e => problems.push(String(e)));
  page.setDefaultTimeout(12000);
  await go(page, url);
  return page;
}
export const button = (p, name) => p.getByRole('button', { name, exact: true }).last();
export const fill = async (p, label, v) => {
  const f = p.getByLabel(label, { exact: true }).last(); await f.click(); await p.waitForTimeout(80);
  await p.keyboard.press('ControlOrMeta+a'); await p.keyboard.insertText(v); await p.waitForTimeout(40);
};
export const choose = async (p, field, option) => {
  await p.getByRole('button', { name: field }).last().click(); // o nome inclui o valor atual
  await p.getByRole('menuitem', { name: option }).or(p.getByRole('button', { name: option, exact: true })).last().click();
};
export const text = (p, t) => p.getByText(t).or(p.getByLabel(t)).first().waitFor();
export const shot = async (p, name) => { if (SHOTS) { await p.waitForTimeout(500); await p.screenshot({ path: `${SHOTS}/${name}.png` }); } };

export async function run(fn, cleanup) {
  const state = {};
  try { await fn(state); } catch (e) {
    if (state.page) {
      if (SHOTS) await state.page.screenshot({ path: `${SHOTS}/erro.png` }).catch(() => {});
      console.error(await state.page.locator('flt-semantics-host').ariaSnapshot().catch(() => ''));
    }
    console.error('Erros do navegador:', problems); console.error(e); process.exitCode = 1;
  } finally { await browser.close(); server.close(); await cleanup(); }
}
