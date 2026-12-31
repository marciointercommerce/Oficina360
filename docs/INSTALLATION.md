# Instalação

## Requisitos
Docker, Node.js 22, [Supabase CLI](https://supabase.com/docs/guides/local-development) 3.8 e Flutter 3.50.4.

## Rodar no computador

```bash
supabase start                 # banco, autenticação e API; aplica as migrações
supabase status                # mostra a Publishable key

cd app
cp config.example.json config.local.json   # cole a Publishable key
flutter run -d chrome --web-port 8080 --dart-define-from-file=config.local.json
```

Os e-mails locais (confirmação, senha) aparecem em http://127.0.0.1:54324.

## Primeiro administrador central
Crie a conta pela tela "Criar conta", confirme o e-mail e rode no SQL:

```sql
insert into public.platform_admins (user_id, role)
select id, 'owner' from auth.users where email = 'SEU_EMAIL';
```

Saia e entre de novo. A partir daí, cadastre oficinas em **Plataforma**; o sistema gera o link de convite do dono.

## Testes

```bash
npm ci --prefix tests/backend && tests/backend/run-local.sh
(cd app && flutter analyze && flutter test)

# Navegador
(cd app && flutter build web --release --no-web-resources-cdn --dart-define-from-file=config.local.json)
npm ci --prefix tests/e2e && npx --prefix tests/e2e playwright install chromium
tests/e2e/run-local.sh
```

Os testes criam dados e recusam endereço que não seja local. `supabase db reset` limpa tudo **no ambiente local**.

## Publicação (ainda não realizada; exige autorização)
1. Criar o projeto no Supabase, de preferência em São Paulo (`sa-east-1`).
2. `supabase link` e `supabase db push`.
3. No painel: endereço do site, redirecionamentos, confirmação de e-mail, senha mínima de 10 e SMTP próprio. `config.jsonc` vale só para o ambiente local.
4. No Cloudflare Pages, ligar o repositório com o comando `bash tools/build-web-cloudflare.sh` e a saída `app/build/web`. Variáveis: `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` (públicas) e, no ambiente de testes, `NOINDEX=1`. O arquivo `_headers` já leva a política de segurança.
5. Concluir as pendências de SECURITY.md.

## Android
O projeto Android existe e a CI verifica se ele compila. O APK para testes em aparelho faz parte da Fase 7. Identificador definitivo: `br.com.oficina360.app`.
