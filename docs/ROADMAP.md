# Roteiro

| Fase | Conteúdo | Situação |
|---|---|---|
| 1. Arquitetura | Diagnóstico, decisões, estrutura | Concluída |
| 2. Fundação | Banco, login, isolamento, usuários, permissões | Concluída |
| 3. Operação | Clientes, veículos, catálogo mestre e local, OS, conferência, fotos, PDF | **Próxima** |
| 4. Gestão | Estoque, financeiro, comissões, kits | |
| 5. Agenda | Recursos, jornadas, conflitos (restrição de exclusão no banco), lista de espera | |
| 6. Agendamento público | Página leve por oficina, ativação por CNPJ, antispam | |
| 7. Android | Banco local, fila, sincronização, conflitos, APK | |
| 8. Administração SaaS | Edição de planos, módulos por oficina na tela, pagamentos, acesso de suporte autorizado, segundo fator | |
| 9. Implantação | Backup, revisão de segurança, LGPD, publicação | |

## Ordem sugerida na Fase 3
1. Clientes e veículos (primeiro uso real de `setup_tenant_table`).
2. Catálogo: mestre, contribuição, aprovação e importação. Preços só na tabela da oficina.
3. OS: numeração por oficina, itens com preço copiado no momento, mudança de status por função.
4. Execução e conferência, com executor diferente do conferente garantido no banco.
5. Fotos (armazenamento com caminho iniciado por `company_id` e políticas próprias) e PDF.

## Decisões do proprietário
- Preços dos planos, hoje vazios, e confirmação dos limites propostos (START 3 usuários, PRO 10, PREMIUM ilimitado).
- Domínio e provedor de e-mail.
- Repositório privado ou público.
