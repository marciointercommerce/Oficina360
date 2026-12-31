# Arquitetura

```
Painel web (Flutter)  ─┐                       ┌─ Auth (login, e-mails)
App Android (Flutter) ─┼─ HTTPS ─► Supabase ───┼─ API REST + funções (RPC)
Página pública (Fase 6)┘                       └─ PostgreSQL: dados, regras e RLS
```

## Decisões

| Decisão | Motivo | Alternativa descartada |
|---|---|---|
| **Supabase** | PostgreSQL padrão, com autenticação, API e RLS prontos. É código aberto: dá para sair levando o banco | Firebase: sem SQL relacional, ruim para financeiro e estoque. Servidor próprio: mais custo e manutenção desde o início |
| **Regras no banco** (RLS, restrições, funções) | Web, Android e página pública obedecem às mesmas regras, sem repetir código | Regras no aplicativo: contornáveis |
| **Um código Flutter para web e Android** | Uma interface e uma camada de dados para manter | React + Flutter: cada tela feita duas vezes |
| **Página pública separada do Flutter** (Fase 6) | O painel Flutter baixa vários MB na primeira visita; o cliente no celular precisa de página leve e indexável | Agendamento dentro do painel |
| **Banco compartilhado com `company_id`** | Uma migração e um custo para todas as oficinas | Um banco por oficina: inviável no plano gratuito e caro de atualizar |
| **Permissão consultada a cada requisição**, não gravada no token | Suspender alguém vale na hora, sem esperar 1 h de validade do token | Permissões no JWT |
| **CNPJ como cadastro, UUID como chave** | O CNPJ pode ser corrigido; e desde julho de 2026 pode ter letras | CNPJ numérico como chave |

### Pontos em que a proposta original foi ajustada
- **Oficina não se cadastra sozinha.** A administração central cria a empresa e gera o convite do dono. Evita cadastro com CNPJ de terceiros; um autoatendimento pode ser acrescentado depois.
- **Administrador central não lê dados internos das oficinas.** Enxerga cadastro, assinatura e contagem de usuários. Acesso de suporte, autorizado pela oficina e auditado, fica para a Fase 8.
- **Assinatura vencida vira somente leitura**, em vez de bloquear: a oficina continua consultando e exportando os próprios dados. Bloqueio total só por suspensão.

## Offline (Fase 7), já considerado no modelo
Identificadores UUID gerados no aparelho, `version` e `updated_at` em toda tabela. O aplicativo envia a versão que leu; se o servidor tiver outra, é conflito, e nada é sobrescrito em silêncio. Pagamentos, permissões, aprovações e reserva de horário só online.

## Custos (consultados em 31/12/2026)

| Serviço | Gratuito | Quando deixa de servir |
|---|---|---|
| Supabase | 500 MB de banco, 1 GB de arquivos, 5 GB de tráfego/mês, 50 mil usuários ativos/mês, 2 projetos | **Pausa após 1 semana sem uso e não tem backup.** Serve para desenvolver e demonstrar, não para clientes pagantes. O Pro parte de US$ 25/mês, com 8 GB, 100 GB de arquivos e backup diário de 7 dias |
| Cloudflare Pages | 500 compilações/mês, 20 mil arquivos, 25 MiB por arquivo | Folgado para o painel |
| E-mail | O envio embutido do Supabase é só para testes | Antes do primeiro cliente: um provedor SMTP próprio |

Fontes: [Supabase](https://supabase.com/pricing), [Cloudflare Pages](https://developers.cloudflare.com/pages/platform/limits/). Confirme antes de contratar.

O primeiro limite a estourar deve ser o de **arquivos** (fotos de OS). Mitigação na Fase 3: reduzir a foto no aparelho antes de enviar.

## Riscos

| Risco | Tratamento |
|---|---|
| Vazamento entre oficinas | RLS, chaves compostas e testes que quebram a CI |
| Tabela nova sem proteção | Privilégios negados por padrão; teste estrutural reprova tabela sem RLS |
| Perda de dados no plano gratuito | Plano Pro ou rotina de cópia antes de dados reais (Fase 9) |
| Primeira carga do painel em conexão lenta | Aceitável no uso diário (fica em cache); página pública será leve |
| Conta da administração central roubada | Segundo fator obrigatório antes da publicação (Fase 8) |

## Pastas

```
app/                    Flutter (web e Android)
  lib/app/              configuração, tema, rotas
  lib/core/             sessão, erros, validações, componentes comuns
  lib/data/             única camada que fala com o servidor
  lib/features/<área>/  telas, uma pasta por módulo
  web/_headers          cabeçalhos de segurança do Cloudflare Pages
supabase/migrations/    esquema, autorização, funções e dados de referência
tests/backend/          testes contra Auth, API e banco reais
tests/e2e/              fluxo completo no navegador
docs/                   documentação
```
