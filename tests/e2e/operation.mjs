// Dia a dia no navegador: catálogo, cliente, veículo, OS, execução pelo mecânico
// no celular, conferência por outra pessoa, foto, PDF, finalização e entrega.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { button, choose, fill, go, open, problems, run, shot, text, SHOTS } from './browser.mjs';
import { newPlatformAdmin, newCompany, addMember, db, PASSWORD } from '../backend/helpers.js';

const login = async (page, u) => { await fill(page, 'E-mail', u.email); await fill(page, 'Senha', PASSWORD); await button(page, 'Entrar').click(); await text(page, /Olá,/); };
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');

await run(async state => {
  const admin = await newPlatformAdmin(), shop = await newCompany(admin);
  const mech = await addMember(shop, 'mechanic');
  await db.query(`update companies set trade_name='Oficina Modelo' where id=$1`, [shop.id]);
  await db.query(`update employees set name='Carlos Mecânico' where member_id=$1`, [mech.memberId]);
  const desk = { width: 1280, height: 900 };
  const page = state.page = await open(desk);
  await login(page, shop.owner);

  await go(page, '/catalogo');
  await page.getByText('Mestre', { exact: true }).first().click();
  await fill(page, 'Buscar no catálogo mestre', 'oleo e filtro');
  await page.getByRole('checkbox', { name: /Troca de óleo e filtro/ }).click();
  await button(page, 'Importar 1').click();
  await text(page, /Itens importados sem preço/);
  await shot(page, 'f3-catalogo-mestre');
  await page.getByText('Da oficina', { exact: true }).first().click();
  await button(page, 'Editar item').click();
  await fill(page, 'Preço de venda (R$)', '150,00');
  await button(page, 'Salvar item').click();
  await text(page, /R\$ 150,00/);
  console.log('ok: importa do catálogo mestre e define preço próprio');

  await go(page, '/clientes');
  await button(page, 'Novo cliente').click();
  await fill(page, 'Nome ou razão social', 'Mariana Conceição');
  await fill(page, 'CPF ou CNPJ', '111.111.111-11'); await button(page, 'Salvar cliente').click();
  await text(page, 'CPF ou CNPJ inválido.');
  await fill(page, 'CPF ou CNPJ', '529.982.247-25'); await fill(page, 'WhatsApp', '(11) 98888-7777');
  await button(page, 'Salvar cliente').click();
  await button(page, 'Adicionar veículo').click();
  await fill(page, 'Placa', 'abc-1d23'); await fill(page, 'Marca', 'Volkswagen'); await fill(page, 'Modelo', 'Gol');
  await button(page, 'Salvar veículo').click();
  await text(page, /ABC1D23/);
  await shot(page, 'f3-cliente');
  await button(page, 'Abrir OS').click();
  await fill(page, 'Quilometragem', '85000'); await fill(page, 'O que o cliente pediu', 'Revisão antes de viajar');
  await button(page, 'Abrir OS').click();
  await text(page, 'Nenhum item ainda.');
  const orderUrl = page.url();
  console.log('ok: cadastra cliente e veículo e abre a OS');

  await button(page, 'Adicionar item').click();
  await page.getByRole('button', { name: /Troca de óleo e filtro/ }).click();
  await choose(page, 'Quem vai executar', 'Carlos Mecânico');
  await button(page, 'Salvar item').click();
  await text(page, 'Total R$ 150,00');
  await button(page, 'Adicionar item').click(); await button(page, 'Item avulso').click();
  await fill(page, 'Descrição', 'Óleo 5W30'); await choose(page, 'Tipo', 'Produto');
  await fill(page, 'Quantidade', '4,5'); await fill(page, 'Preço unitário (R$)', '40,00');
  await button(page, 'Salvar item').click();
  await text(page, 'Total R$ 330,00');
  await button(page, 'Registrar aprovação').click();
  await choose(page, 'Como aprovou', 'WhatsApp');
  await button(page, 'Aprovar R$ 330,00').click();
  await text(page, 'Aprovação registrada.');
  console.log('ok: monta o orçamento e registra a aprovação');

  const phone = state.page = await open({ width: 390, height: 844 });
  await login(phone, mech);
  await go(phone, new URL(orderUrl).pathname);
  await button(phone, 'Iniciar').click(); await button(phone, 'Concluir').click();
  await fill(phone, 'Observações da execução (opcional)', 'Filtro trocado'); await button(phone, 'Confirmar').click();
  await text(phone, 'Aguarda conferência');
  assert.equal(await phone.getByRole('button', { name: 'Conferir', exact: true }).count(), 0);
  assert.equal(await phone.getByRole('button', { name: 'Adicionar item', exact: true }).count(), 0);
  await shot(phone, 'f3-celular-mecanico');
  console.log('ok: mecânico executa pelo celular e não pode conferir');

  state.page = page;
  await go(page, orderUrl);
  await button(page, 'Conferir').click(); await button(page, 'Aprovar').click();
  await text(page, 'Conferido');
  const [chooser] = await Promise.all([page.waitForEvent('filechooser'), button(page, 'Adicionar foto').click()]);
  await chooser.setFiles({ name: 'foto.png', mimeType: 'image/png', buffer: png });
  await fill(page, 'Legenda (opcional)', 'Antes da troca'); await button(page, 'Confirmar').click();
  await text(page, 'Foto adicionada.');
  await page.getByRole('img', { name: 'Antes da troca' }).first().waitFor();
  const [pdf] = await Promise.all([page.waitForEvent('download'), button(page, 'Gerar PDF').click()]);
  assert.equal(pdf.suggestedFilename(), 'os-1.pdf');
  const bytes = await readFile(await pdf.path());
  assert.ok(bytes.subarray(0, 5).toString() === '%PDF-' && bytes.length > 5000);
  if (SHOTS) await pdf.saveAs(`${SHOTS}/os-1.pdf`);
  await shot(page, 'f3-os');
  await button(page, 'Finalizar').click(); await text(page, 'OS finalizada.');
  await button(page, 'Entregar veículo').click(); await text(page, 'Entrega registrada.');
  await go(page, '/os?situacao=delivered'); await text(page, /OS 1 · Mariana/); await shot(page, 'f3-os-lista');
  await go(page, '/'); await text(page, 'Aguardando conferência'); await shot(page, 'f3-inicio');
  const { rows } = await db.query('select o.status, o.total_cents::int t, k.result from service_orders o join service_checks k on k.order_id=o.id where o.company_id=$1', [shop.id]);
  assert.deepEqual(rows, [{ status: 'delivered', t: 33000, result: 'approved' }]);
  console.log('ok: conferência, foto, PDF, finalização e entrega');

  assert.deepEqual(problems, []);
}, () => db.end());
