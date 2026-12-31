# Situação do projeto

Atualizado em 31/12/2026. **Fases 1 a 3 concluídas. Nada foi publicado; não há dados reais.**

## Funciona e está testado
- Login, cadastro por convite com confirmação de e-mail, recuperação de senha.
- Isolamento entre oficinas, permissões por perfil e por pessoa, suspensão imediata.
- Cadastro de oficinas pela administração central, planos com limite de usuários, assinatura e módulos por CNPJ.
- Auditoria.
- Colaboradores, clientes e veículos, com histórico.
- Catálogo mestre, sugestões, importação e catálogo próprio com preço privado.
- OS do orçamento à entrega, com execução, conferência, fotos e PDF.

| Suíte | Cobre | Resultado local |
|---|---|---|
| `tests/backend` | Auth, API e banco reais | 38 de 38 |
| `app/test` | Documentos, dinheiro, senha, navegação | 10 de 10 |
| `tests/e2e` | Dois fluxos no navegador: entrada na oficina e OS completa | aprovado |

Os testes de segurança foram verificados por sabotagem: com três proteções removidas de propósito, 6 deles falharam, como deveriam. Na Fase 3, com o isolamento das OS e o limite de fotos enfraquecidos, 3 falharam.

## Existe no banco, mas ainda sem tela
- Módulo por oficina (`platform_set_module`), correção de CNPJ e razão social (`platform_update_company`), fuso horário da oficina.
- Edição de planos e limites: só por SQL até a Fase 8.
- Administradores centrais são incluídos por SQL.

## Não existe ainda
As Fases 4 a 9: estoque, custos, financeiro, comissões, kits, agenda, agendamento público, relatórios, uso offline e APK para instalar.

## Limitações conhecidas
- O convite não é enviado por e-mail: o sistema gera o link para copiar.
- Links de confirmação e de senha precisam ser abertos no mesmo navegador do pedido.
- A OS ainda não tem custo nem margem (Fase 4).
- Foto entra pela galeria ou por arquivo; câmera e uso sem internet ficam para a Fase 7.
- Colaborador é quem trabalha na oficina; usuário é quem tem acesso ao sistema. O colaborador pode existir sem acesso.

## Onde continuar
Fase 4, começando pelo estoque. Siga a receita de DATABASE.md e a ordem de ROADMAP.md.
