# Situação do projeto

Atualizado em 31/12/2026. **Fases 1 e 2 concluídas. Nada foi publicado; não há dados reais.**

## Funciona e está testado
- Login, cadastro por convite com confirmação de e-mail, recuperação de senha.
- Isolamento entre oficinas, permissões por perfil e por pessoa, suspensão imediata.
- Cadastro de oficinas pela administração central, planos com limite de usuários, assinatura e módulos por CNPJ.
- Auditoria.

| Suíte | Cobre | Resultado local |
|---|---|---|
| `tests/backend` | Auth, API e banco reais | 26 de 26 |
| `app/test` | CNPJ, senha, regras de navegação | 7 de 7 |
| `tests/e2e` | Fluxo no navegador, computador e celular | aprovado |

Os testes de segurança foram verificados por sabotagem: com três proteções removidas de propósito, 6 deles falharam, como deveriam.

## Existe no banco, mas ainda sem tela
- Módulo por oficina (`platform_set_module`), correção de CNPJ e razão social (`platform_update_company`), fuso horário da oficina.
- Limites de colaboradores, OS por mês e armazenamento: cadastrados, ainda **não aplicados** (os módulos não existem).
- Administradores centrais são incluídos por SQL.

## Não existe ainda
Todo o restante das Fases 3 a 9, inclusive clientes, OS, estoque, financeiro, agenda, uso offline e APK para instalar.

## Limitações conhecidas
- O convite não é enviado por e-mail: o sistema gera o link para copiar.
- Links de confirmação e de senha precisam ser abertos no mesmo navegador do pedido.

## Onde continuar
Fase 3, começando por clientes e veículos. Siga a receita de DATABASE.md e a ordem de ROADMAP.md.
