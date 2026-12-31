# Roteiro

| Fase | Conteúdo | Situação |
|---|---|---|
| 1. Arquitetura | Diagnóstico, decisões, estrutura | Concluída |
| 2. Fundação | Banco, login, isolamento, usuários, permissões | Concluída |
| 3. Operação | Clientes, veículos, catálogo mestre e local, OS, conferência, fotos, PDF | Concluída |
| 4. Gestão | Estoque, financeiro, comissões, kits | **Próxima** |
| 5. Agenda | Recursos, jornadas, conflitos (restrição de exclusão no banco), lista de espera | |
| 6. Agendamento público | Página leve por oficina, ativação por CNPJ, antispam | |
| 7. Android | Banco local, fila, sincronização, conflitos, APK | |
| 8. Administração SaaS | Edição de planos, módulos por oficina na tela, pagamentos, acesso de suporte autorizado, segundo fator | |
| 9. Implantação | Backup, revisão de segurança, LGPD, publicação | |

## Ordem sugerida na Fase 4
1. **Estoque**, sobre as peças e produtos de `catalog_items`: fornecedores, movimentações imutáveis, custo médio, reserva ao aprovar a OS e baixa ao finalizar. O custo entra aqui, em tabela com permissão própria, para que o mecânico não veja margem.
2. **Financeiro**: contas a receber geradas pela OS, caixa e conciliação que trava alteração.
3. **Comissões**: regras por colaborador, serviço e categoria, calculadas a partir do executor do item e liberadas pela conferência. Um lançamento único por item e regra evita duplicidade.
4. **Kits**: composição de itens do catálogo, com o tipo de kit como dado, não como código.

## Pendências pequenas da Fase 3
- Avisar a oficina quando um item importado tiver versão nova no catálogo mestre.
- Relacionar a foto a um serviço específico na tela (o banco já aceita).
- Limpar arquivos de foto que ficaram sem registro.

## Decisões do proprietário
- Preços dos planos, hoje vazios, e confirmação dos limites propostos (START 3 usuários, PRO 10, PREMIUM ilimitado).
- Domínio e provedor de e-mail.
- Repositório privado ou público.
