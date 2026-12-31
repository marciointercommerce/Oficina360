# Segurança

## Isolamento entre oficinas
1. **Negar por padrão.** O Supabase libera tabelas novas a todos; a primeira migração revoga isso.
2. **RLS em todas as tabelas.** A empresa vem de `auth.uid()` e do vínculo ativo, nunca de valor enviado pelo aplicativo.
3. **Chaves compostas** impedem ligar registros de empresas diferentes, mesmo por erro de programação.
4. **`company_id` imutável**, inclusive para quem trabalha em duas oficinas.
5. **Testes** com duas oficinas usando os mesmos identificadores (`tests/backend/isolation.test.js`).

## Acesso
- Senhas guardadas com hash pelo Supabase Auth; mínimo de 10 caracteres, com letras e números; e-mail confirmado.
- Convite com token de 256 bits, uso único, 7 dias, preso ao e-mail. O banco guarda só o hash.
- Ninguém concede permissão que não tem, altera quem pode mais ou muda o próprio acesso. Sempre resta um dono ativo.
- Vínculos, perfis, convites e assinaturas não aceitam escrita direta; só pelas funções validadas.
- Limite de usuários do plano conferido com trava, resistente a requisições simultâneas.

## Catálogo e fotos
- O catálogo mestre não tem coluna de preço, custo ou fornecedor; um teste confere. A sugestão mostra ao administrador central o nome da oficina, nunca às outras.
- Fotos em bucket privado, só JPEG, PNG e WebP, com leitura e envio limitados à própria empresa.

## Chaves
O aplicativo leva só a URL e a chave *publishable*. A chave secreta ignora o RLS: nunca no aplicativo, no repositório ou em conversas. As chaves que aparecem no ambiente local são as de demonstração, públicas, do próprio Supabase.

## Auditoria
Registra autor, data e campos alterados. Não aceita alteração nem exclusão, nem com a chave secreta. O administrador do banco (dono do Postgres) ainda pode desativar o gatilho: é um controle da aplicação, não uma prova forense.

## LGPD
Feito: coleta mínima, isolamento, trilha de alterações, fontes e scripts servidos pelo próprio domínio.

**Pendente, obrigatório antes de clientes reais:**
- Política de privacidade, termos e registro de consentimento (com revisão jurídica).
- Atendimento a pedidos de acesso, correção e exclusão.
- Clientes das oficinas: a trilha de auditoria guarda nome, documento e contato alterados.
- Prazo de retenção. A trilha contém dados pessoais e hoje cresce sem limite; definir prazo e anonimização.
- Contrato com as oficinas: elas controlam os dados dos clientes, a plataforma opera.

## Pendências técnicas antes de publicar
- [ ] Segundo fator para a administração central
- [ ] CAPTCHA no login e cadastro, e revisão dos limites de requisição
- [ ] SMTP próprio
- [ ] Backup automático e teste de restauração
- [ ] Armazenamento seguro da sessão no Android (Fase 7)
- [ ] Revisão de segurança independente

Falha encontrada? Não abra uma issue pública; avise o proprietário diretamente.
