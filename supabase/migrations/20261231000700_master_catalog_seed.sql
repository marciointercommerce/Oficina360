-- Catálogo mestre inicial: serviços e itens comuns, sem preço. Tempos são estimativas editáveis.
insert into public.master_items (kind, name, category_code, unit, estimated_minutes)
select 'service', x.name, x.cat, 'sv', x.min from (values
  ('Troca de óleo e filtro','maintenance',40),('Revisão preventiva','maintenance',120),('Troca de filtro de ar','maintenance',15),
  ('Troca de filtro de cabine','maintenance',20),('Troca de filtro de combustível','maintenance',30),('Troca de velas','maintenance',45),
  ('Troca de correia dentada e tensor','engine',240),('Troca de correia de acessórios','engine',60),('Troca de junta do cabeçote','engine',720),
  ('Retífica de motor','engine',2400),('Troca de coxins do motor','engine',120),('Regulagem de válvulas','engine',180),
  ('Troca de amortecedores (par)','suspension',120),('Troca de bandeja de suspensão','suspension',90),('Troca de bucha de bandeja','suspension',120),
  ('Troca de pivô de suspensão','suspension',60),('Troca de terminal de direção','suspension',45),('Alinhamento de direção','suspension',40),
  ('Balanceamento de rodas','suspension',40),('Troca de pastilhas de freio','brakes',60),('Troca de discos e pastilhas de freio','brakes',90),
  ('Troca de lonas de freio','brakes',90),('Troca de fluido de freio e sangria','brakes',60),('Troca de cilindro mestre','brakes',90),
  ('Troca de bateria','electrical',20),('Revisão de alternador','electrical',120),('Revisão de motor de partida','electrical',120),
  ('Reparo em chicote elétrico','electrical',120),('Troca de kit de embreagem','transmission',300),('Troca de óleo do câmbio','transmission',60),
  ('Troca de junta homocinética','transmission',120),('Revisão de câmbio manual','transmission',600),('Limpeza de bicos injetores','injection',120),
  ('Limpeza de corpo de borboleta','injection',60),('Troca de bomba de combustível','injection',90),('Troca de sonda lambda','injection',45),
  ('Limpeza do sistema de arrefecimento','cooling',90),('Troca de bomba de água','cooling',150),('Troca de radiador','cooling',120),
  ('Higienização do ar-condicionado','air_conditioning',40),('Recarga de gás do ar-condicionado','air_conditioning',60),
  ('Troca de silencioso','exhaust',60),('Diagnóstico com scanner','diagnostics',40),('Teste de compressão do motor','diagnostics',60),
  ('Teste de estanqueidade','diagnostics',60),('Instalação de kit turbo','performance',1440),('Instalação de intercooler','performance',360),
  ('Instalação de injeção programável','performance',960),('Acerto em dinamômetro','performance',240)
) x(name, cat, min);
insert into public.master_items (kind, name, category_code, unit) 
select x.kind, x.name, x.cat, x.unit from (values
  ('part','Filtro de óleo','maintenance','un'),('part','Filtro de ar','maintenance','un'),('part','Filtro de cabine','maintenance','un'),
  ('part','Filtro de combustível','maintenance','un'),('part','Jogo de velas de ignição','maintenance','jg'),('part','Correia dentada','engine','un'),
  ('part','Tensor da correia dentada','engine','un'),('part','Bomba de água','cooling','un'),('part','Amortecedor dianteiro','suspension','un'),
  ('part','Amortecedor traseiro','suspension','un'),('part','Pastilha de freio dianteira','brakes','jg'),('part','Disco de freio dianteiro','brakes','un'),
  ('part','Kit de embreagem','transmission','kit'),('part','Bateria 60 Ah','electrical','un'),('part','Sonda lambda','injection','un'),
  ('product','Óleo de motor 5W30','fluids','L'),('product','Óleo de motor 10W40','fluids','L'),('product','Fluido de freio DOT 4','fluids','un'),
  ('product','Aditivo de radiador','fluids','L'),('product','Óleo de câmbio 75W80','fluids','L')
) x(kind, name, cat, unit);
