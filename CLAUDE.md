# Oficina 360: guia para sessões de desenvolvimento

Comece por `docs/PROJECT_STATUS.md`. Textos de interface, comentários e documentação em português do Brasil; nomes de código em inglês.

- Toda tabela de oficina: `company_id`, RLS por `app.setup_tenant_table`, chaves estrangeiras compostas. Receita em `docs/DATABASE.md`.
- Regra de negócio e autorização ficam no banco. A interface só decide o que mostrar.
- Migrações já aplicadas em produção não são editadas: crie outra. (Até a primeira publicação, ainda podem ser.)
- Não mostre módulo, botão ou número que não funcione; `modules.is_released` controla a exibição.
- No Dart, use sempre `ascending: true` em `.order()` quando quiser ordem crescente: o padrão da biblioteca é decrescente.
- Testes: `tests/backend/run-local.sh`, `tests/e2e/run-local.sh`, e em `app/`: `flutter analyze && flutter test`.
- Ao terminar, atualize `docs/PROJECT_STATUS.md` e `docs/CHANGELOG.md`.
- Publicar, contratar, cobrar ou apagar dados reais exige autorização do proprietário.
