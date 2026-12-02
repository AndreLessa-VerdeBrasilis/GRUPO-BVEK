-- =====================================================================
-- CRM Grupo BVEK — migração v95 — Gestão → Normas ISO: requisitos básicos
-- Pedido do André (dez/2026): a matriz precisa ter as legislações básicas e
-- específicas que o auditor olha no escritório, na oficina e nas obras —
-- caixa d'água, separação e destinação do lixo, ar-condicionado, controle de
-- pragas, incêndio, Política Nacional de Resíduos Sólidos e as NRs aplicáveis.
--
-- O que faz:
--  1. Cadastra as leis/normas que faltavam (federais, estaduais RJ e do
--     município do Rio), com o prazo legal quando a mudança é recente
--     (NR-24 alterada em set/2026; NR-10 com texto novo em vigor em jun/2027).
--  2. Cadastra as OBRIGAÇÕES de cada uma (o que a lei exige da empresa),
--     inclusive das que já estavam na lista sem obrigações (Lei 12.305/2010,
--     Decreto 10.936/2022, CONAMA 307, Código Florestal, Lei 9.605/1998,
--     NR-01, NR-06, NR-18, NR-35…).
--  3. ATIVIDADES (coluna iso_obrigacoes.atividades): cada obrigação diz a quais
--     atividades da empresa se aplica — escritório, oficina, obras, paisagismo e
--     áreas verdes, poda/supressão de árvores, roçada e capina, resíduos. Vazio =
--     todas. É a base do "Quadro para auditoria" (aplicabilidade por atividade).
--     Inclui as leis próprias de áreas verdes: Mata Atlântica, Código Florestal
--     (APP e motosserra), capina química (ANVISA/INEA), poda no Rio e nos demais
--     municípios, mudas (RENASEM) e resíduos de poda.
--
-- Tudo entra como "A avaliar" e SEM validação: é ponto de partida. Cada
-- obrigação precisa ser conferida (se se aplica e se o texto é o vigente) e
-- validada pelo especialista ou advogado, como combinado na v79.
-- Leis do município do Rio valem para o escritório/oficina SE estiverem no Rio;
-- nos outros municípios há leis próprias (a cadastrar).
--
-- Pode rodar mais de uma vez: não duplica leis (procura pelo nome) nem
-- obrigações (mesma lei + mesmo texto). Não apaga nem altera o que existe.
-- Precisa da v79 rodada antes.
-- =====================================================================
begin;

-- 0. ATIVIDADES DA OBRIGAÇÃO --------------------------------------------------------
alter table public.iso_obrigacoes add column if not exists atividades text[] not null default '{}';
-- escritorio, oficina, obras, areas_verdes, manejo_arboreo, capina, residuos (vazio = todas)

-- 1. LEIS / NORMAS NOVAS -------------------------------------------------------------
insert into public.iso_requisitos (norma, tipo, esfera, uf, municipio, titulo, orgao, ementa, link,
                                   data_publicacao, prazo_atender, prazo_obs, origem, criado_por)
select v.norma, v.tipo, v.esfera, v.uf, v.municipio, v.titulo, v.orgao,
       v.ementa || ' Ponto de partida (v95): confirmar se se aplica e se o texto é o vigente.',
       v.link, v.pub, v.prazo, v.prazo_obs, 'lista_inicial', 'migração v95'
  from (values
  -- água para consumo
  ('ambas','lei','estadual','RJ',null,'Lei Estadual RJ 1.893/1991 e Decreto 20.356/1994 — Limpeza de reservatórios de água (caixa d''água)','ALERJ / INEA',
   'Obriga quem tem reservatório de água para consumo humano a manter a potabilidade, com limpeza e higienização semestral por empresa registrada no INEA (CRH).', null, null::date, null::date, null, 'Lei Estadual RJ 1.893/1991%'),
  ('ambas','lei','municipal','RJ','Rio de Janeiro','Lei Municipal Rio 3.697/2003 — Limpeza e higienização de reservatórios de água','Câmara Municipal do Rio',
   'Obrigatoriedade de limpeza e higienização dos reservatórios de água dos estabelecimentos no município do Rio.', null, null, null, null, 'Lei Municipal Rio 3.697/2003%'),
  ('ambas','portaria','federal',null,null,'Portaria de Consolidação GM/MS 5/2017, Anexo XX (Portaria GM/MS 888/2021) — Potabilidade da água','Ministério da Saúde',
   'Padrão de potabilidade e controle da qualidade da água para consumo humano.', null, null, null, null, 'Portaria de Consolidação GM/MS 5/2017%'),
  -- ar-condicionado
  ('ambas','lei','federal',null,null,'Lei 13.589/2018 — Manutenção de sistemas de climatização (PMOC)','Congresso Nacional',
   'Edifícios de uso público e coletivo com ar climatizado devem ter Plano de Manutenção, Operação e Controle (PMOC).', 'https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13589.htm', null, null, null, 'Lei 13.589/2018%'),
  ('ambas','portaria','federal',null,null,'Portaria MS 3.523/1998 — Qualidade do ar em ambientes climatizados','Ministério da Saúde',
   'Limpeza e manutenção dos sistemas de climatização; PMOC com responsável técnico para sistemas acima de 5 TR (60.000 BTU/h).', null, null, null, null, 'Portaria MS 3.523/1998%'),
  ('ambas','norma_tecnica','outro',null,null,'ABNT NBR 17037:2023 — Qualidade do ar interior em ambientes climatizados (substitui a RE ANVISA 9/2003)','ABNT',
   'Padrões referenciais de qualidade do ar interior; desde 25/07/2024 substitui a Resolução ANVISA RE 9/2003.', null, null, null, null, 'ABNT NBR 17037%'),
  -- lixo / resíduos
  ('14001','lei','municipal','RJ','Rio de Janeiro','Lei Municipal Rio 3.273/2001 — Gestão do sistema de limpeza urbana (Comlurb, grande gerador)','Câmara Municipal do Rio / Comlurb',
   'Acondicionamento do lixo e regras do grande gerador (mais de 120 litros ou 60 kg por dia), que deve contratar coleta credenciada pela Comlurb.', null, null, null, null, 'Lei Municipal Rio 3.273/2001%'),
  ('14001','lei','municipal','RJ','Rio de Janeiro','Lei Municipal Rio 5.538/2012 (alterada pela Lei 6.843/2020) — Coleta seletiva nos geradores de lixo extraordinário','Câmara Municipal do Rio',
   'Gerador de lixo extraordinário separa no mínimo recicláveis (saco incolor) e não recicláveis (saco preto ou verde) e mantém contêineres específicos.', null, null, null, null, 'Lei Municipal Rio 5.538/2012%'),
  ('14001','lei','estadual','RJ',null,'Lei Estadual RJ 7.634/2017 e Resolução Conjunta SEAS/INEA 43/2021 — Recicláveis do grande gerador para catadores','ALERJ / SEAS / INEA',
   'Grandes geradores destinam os recicláveis prioritariamente a associações e cooperativas de catadores cadastradas.', null, null, null, null, 'Lei Estadual RJ 7.634/2017%'),
  ('14001','resolucao','federal',null,null,'Resolução CONAMA 275/2001 — Código de cores da coleta seletiva','CONAMA',
   'Cores dos coletores (azul papel, vermelho plástico, verde vidro, amarelo metal, laranja perigosos, cinza não reciclável…); obrigatória no setor público e recomendada às empresas.', null, null, null, null, 'Resolução CONAMA 275/2001%'),
  ('14001','resolucao','estadual','RJ',null,'Resolução CONEMA 79/2018 (NOP-INEA-35) — Sistema MTR online do INEA','CONEMA / INEA',
   'Todo transporte de resíduos no estado do RJ deve ser declarado no Sistema MTR do INEA (gerador, transportador e destinador).', 'https://mtr.inea.rj.gov.br', null, null, null, 'Resolução CONEMA 79/2018%'),
  ('14001','portaria','federal',null,null,'Portaria MMA 280/2020 — MTR nacional, DMR e CDF (SINIR)','Ministério do Meio Ambiente',
   'Manifesto de Transporte de Resíduos, Declaração de Movimentação de Resíduos e Certificado de Destinação Final. Em revisão pelo MMA: acompanhar a portaria que vier a substituí-la.', null, null, null, null, 'Portaria MMA 280/2020%'),
  ('14001','resolucao','federal',null,null,'Resolução CONAMA 401/2008 — Pilhas e baterias','CONAMA',
   'Pilhas e baterias usadas não vão para o lixo comum: retornam ao sistema de recebimento (logística reversa).', null, null, null, null, 'Resolução CONAMA 401/2008%'),
  ('14001','decreto','federal',null,null,'Decreto 10.240/2020 — Logística reversa de eletroeletrônicos','Presidência da República',
   'Sistema de logística reversa de produtos eletroeletrônicos e seus componentes.', 'https://www.planalto.gov.br/ccivil_03/_ato2019-2022/2020/decreto/d10240.htm', null, null, null, 'Decreto 10.240/2020%'),
  ('14001','outro','federal',null,null,'Acordo setorial de lâmpadas fluorescentes, de vapor de sódio e mercúrio e de luz mista (logística reversa)','MMA / Reciclus',
   'Lâmpadas com mercúrio são resíduo perigoso e voltam pela logística reversa (pontos de entrega).', null, null, null, null, 'Acordo setorial de lâmpadas%'),
  -- pragas
  ('ambas','lei','municipal','RJ','Rio de Janeiro','Lei Municipal Rio 1.353/1988 e Decreto 8.738/1989 — Desinsetização e desratização obrigatórias','Câmara Municipal do Rio / Vigilância Sanitária',
   'Estabelecimentos listados (inclui condomínios de edifícios comerciais) devem desinsetizar e desratizar por empresa especializada e guardar o comprovante.', null, null, null, null, 'Lei Municipal Rio 1.353/1988%'),
  ('ambas','lei','estadual','RJ',null,'Lei Estadual RJ 7.806/2017 — Controle de vetores e pragas urbanas','ALERJ',
   'Diretrizes para prestadores de controle de pragas; os estabelecimentos do art. 3º devem providenciar desinsetização e desratização conforme a ANVISA.', null, null, null, null, 'Lei Estadual RJ 7.806/2017%'),
  ('ambas','resolucao','federal',null,null,'RDC ANVISA 622/2022 — Empresas de controle de vetores e pragas urbanas','ANVISA',
   'Regras para as empresas controladoras de pragas; o cliente deve receber o comprovante de execução do serviço.', null, null, null, null, 'RDC ANVISA 622/2022%'),
  -- incêndio
  ('ambas','decreto','estadual','RJ',null,'Decreto Estadual RJ 42/2018 — Código de Segurança contra Incêndio e Pânico (COSCIP)','Governo do RJ / CBMERJ',
   'Medidas de segurança contra incêndio e pânico, Certificado de Aprovação do Corpo de Bombeiros e manutenção das medidas.', null, null, null, null, 'Decreto Estadual RJ 42/2018%'),
  ('ambas','norma_tecnica','outro',null,null,'ABNT NBR 12962 — Inspeção, manutenção e recarga de extintores','ABNT',
   'Inspeção periódica, manutenção e recarga dos extintores por empresa certificada.', null, null, null, null, 'ABNT NBR 12962%'),
  -- jardinagem / defensivos (Verde Brasilis)
  ('14001','portaria','estadual','RJ',null,'Normas INEA de jardinagem profissional e capina química (NOP-INEA-16, 17 e 20)','INEA',
   'Comprovante de execução de serviço, autorização ambiental para capina química e relatório de acompanhamento (RAAE) das empresas de jardinagem profissional e capina química.', null, null, null, null, 'Normas INEA de jardinagem%'),
  ('14001','lei','federal',null,null,'Lei 14.785/2023 — Agrotóxicos (produtos de controle ambiental e defensivos)','Congresso Nacional',
   'Uso, armazenamento, transporte e devolução de embalagens de agrotóxicos e produtos de controle ambiental.', null, null, null, null, 'Lei 14.785/2023%'),
  -- NRs que faltavam
  ('9001','nr','federal',null,null,'NR-04 — Serviços especializados em segurança e medicina do trabalho (SESMT)','Ministério do Trabalho',
   'Dimensionamento do SESMT pelo grau de risco e número de empregados.', null, null, null, null, 'NR-04%'),
  ('9001','nr','federal',null,null,'NR-05 — CIPA (comissão interna de prevenção de acidentes e assédio)','Ministério do Trabalho',
   'CIPA ou designado de segurança, conforme o número de empregados e o grau de risco.', null, null, null, null, 'NR-05%'),
  ('9001','nr','federal',null,null,'NR-07 — PCMSO (programa de controle médico de saúde ocupacional)','Ministério do Trabalho',
   'PCMSO e exames ocupacionais (ASO admissional, periódico, retorno, mudança de risco e demissional).', null, null, null, null, 'NR-07%'),
  ('9001','nr','federal',null,null,'NR-10 — Segurança em instalações e serviços em eletricidade','Ministério do Trabalho',
   'Serviços em eletricidade: trabalhador autorizado, treinamento e medidas de controle. Texto novo publicado em 01/06/2026, em vigor em 01/06/2027.', null, '2026-06-01', '2027-06-01', 'texto novo da NR-10: vigência 01/06/2027 (confirmar na portaria)', 'NR-10%'),
  ('9001','nr','federal',null,null,'NR-12 — Segurança no trabalho em máquinas e equipamentos','Ministério do Trabalho',
   'Proteções, manutenção e capacitação para máquinas e equipamentos (oficina, roçadeiras, motosserras, ferramentas).', null, null, null, null, 'NR-12%'),
  ('9001','nr','federal',null,null,'NR-15 — Atividades e operações insalubres','Ministério do Trabalho',
   'Limites de tolerância (ruído, calor, agentes químicos) e adicional de insalubridade.', null, null, null, null, 'NR-15%'),
  ('9001','nr','federal',null,null,'NR-17 — Ergonomia','Ministério do Trabalho',
   'Avaliação ergonômica, mobiliário e organização do trabalho (escritório e campo).', null, null, null, null, 'NR-17%'),
  ('9001','nr','federal',null,null,'NR-21 — Trabalho a céu aberto','Ministério do Trabalho',
   'Proteção contra sol, chuva e intempéries para quem trabalha ao ar livre (obras, paisagismo).', null, null, null, null, 'NR-21%'),
  ('ambas','nr','federal',null,null,'NR-23 — Proteção contra incêndios','Ministério do Trabalho',
   'Medidas de prevenção de incêndio, saídas de emergência e informação aos trabalhadores.', null, null, null, null, 'NR-23%'),
  ('9001','nr','federal',null,null,'NR-24 — Condições sanitárias e de conforto nos locais de trabalho','Ministério do Trabalho',
   'Instalações sanitárias, vestiários, refeições e água potável. Alterada pelas Portarias MTE 1.590/2026 e 1.591/2026 (DOU 14/09/2026): banheiros móveis, água potável e contêineres.',
   null, '2026-09-14', '2027-01-12', 'Portaria MTE 1.590/2026: vigência 120 dias após 14/09/2026 (Anexo IV de contêineres: 60 dias)', 'NR-24%'),
  ('ambas','nr','federal',null,null,'NR-26 — Sinalização de segurança e rotulagem de produtos químicos (GHS)','Ministério do Trabalho',
   'Rotulagem e ficha com dados de segurança (FDS) dos produtos químicos usados (limpeza, tintas, solventes, defensivos).', null, null, null, null, 'NR-26%'),
  ('9001','nr','federal',null,null,'NR-33 — Espaços confinados','Ministério do Trabalho',
   'Entrada em espaço confinado (cisternas, caixas d''água grandes, galerias, poços): permissão de entrada, vigia e treinamento.', null, null, null, null, 'NR-33%'),
  -- áreas verdes, poda e capina (atividades da Verde Brasilis)
  ('14001','lei','federal',null,null,'Lei 11.428/2006 e Decreto 6.660/2008 — Mata Atlântica (corte e supressão de vegetação nativa)','Congresso Nacional / IBAMA / INEA',
   'Todo o estado do RJ está no bioma Mata Atlântica: corte ou supressão de vegetação nativa depende do estágio de regeneração, de autorização do órgão competente e de compensação ambiental.', 'https://www.planalto.gov.br/ccivil_03/_ato2004-2006/2006/lei/l11428.htm', null, null, null, 'Lei 11.428/2006%'),
  ('14001','outro','federal',null,null,'Notas Técnicas ANVISA sobre capina química em área urbana (2010 e 04/2016)','ANVISA',
   'A ANVISA não autoriza capina química em área urbana de livre circulação (nota de 2010); a NT 04/2016 esclarece casos de ambiente urbano com acesso restrito e modalidade jardinagem. Interpretação delicada: exige parecer.', 'https://www.gov.br/anvisa/pt-br/centraisdeconteudo/publicacoes/agrotoxicos/notas-tecnicas/nota-tecnica-04-2016.pdf', null, null, null, 'Notas Técnicas ANVISA sobre capina%'),
  ('14001','licenca','outro',null,null,'Autorização municipal para poda, supressão e transplante de árvores (demais municípios de atuação)','Secretarias municipais de meio ambiente',
   'Cada município de atuação tem seu órgão e suas regras para poda, corte e transplante de árvores (Duque de Caxias, Niterói, Nova Iguaçu, Petrópolis…).', null, null, null, null, 'Autorização municipal para poda%'),
  ('14001','lei','federal',null,null,'Lei 10.711/2003 — Sistema Nacional de Sementes e Mudas (RENASEM)','Congresso Nacional / MAPA',
   'Quem produz, reembala ou comercializa sementes e mudas deve estar inscrito no RENASEM; quem compra deve exigir mudas de fornecedor inscrito.', 'https://www.planalto.gov.br/ccivil_03/leis/2003/l10.711.htm', null, null, null, 'Lei 10.711/2003%')
  ) as v(norma, tipo, esfera, uf, municipio, titulo, orgao, ementa, link, pub, prazo, prazo_obs, chave)
 where not exists (select 1 from public.iso_requisitos r where r.titulo ilike v.chave);

-- 2. OBRIGAÇÕES DE CADA LEI (novas e as que já estavam sem obrigação) ----------------
insert into public.iso_obrigacoes (requisito_id, ordem, artigo, obrigacao, aplicavel_a, frequencia, precisa_parecer, criado_por)
select r.id, v.ordem, v.artigo, v.obrigacao, v.aplica, v.freq, v.parecer, 'migração v95'
  from (values
  -- Lei 12.305/2010 — PNRS
  ('%12.305/2010%',1,'Arts. 20 a 22','Elaborar e manter atualizado o Plano de Gerenciamento de Resíduos Sólidos (PGRS) com responsável técnico habilitado (gerador de resíduos da construção civil e de resíduos não equiparados aos domiciliares).','Obras e escritório/oficina','atualizar quando mudar a atividade', false),
  ('%12.305/2010%',2,'Art. 9º','Seguir a ordem de prioridade: não geração, redução, reutilização, reciclagem, tratamento e, por último, disposição final adequada dos rejeitos.','Todas as atividades','contínua', false),
  ('%12.305/2010%',3,'Art. 27, § 1º','Contratar só transportadores e destinadores licenciados: contratar terceiros não tira a responsabilidade da empresa pelos resíduos.','Coleta, transporte e destinação de resíduos','a cada contratação', false),
  ('%12.305/2010%',4,'Art. 33','Devolver pela logística reversa os resíduos com sistema próprio (pilhas, baterias, lâmpadas, eletroeletrônicos, pneus, óleo lubrificante e embalagens de agrotóxicos).','Escritório, oficina e obras','a cada descarte', false),
  ('%12.305/2010%',5,'Art. 47','Não lançar resíduos em praias, rios, lotes vagos ou a céu aberto e não queimar resíduos a céu aberto.','Obras e paisagismo','contínua', false),
  ('%12.305/2010%',6,'Art. 23','Informar ao órgão competente os dados do PGRS (declarações anuais / inventário, quando exigido).','Gerador sujeito a PGRS','anual', false),
  -- Decreto 10.936/2022
  ('%10.936/2022%',1,null,'Emitir o MTR antes de cada transporte de resíduo e guardar o CDF (certificado de destinação final) emitido pelo destinador.','Resíduos de obras, oficina e escritório (quando não for coleta pública)','a cada transporte', false),
  ('%10.936/2022%',2,null,'Manter o PGRS no sistema SINIR quando exigido e as declarações de movimentação em dia.','Gerador sujeito a PGRS','conforme o sistema', false),
  -- CONAMA 307/2002
  ('%CONAMA 307%',1,'Art. 3º','Separar os resíduos de obra por classe (A: reutilizáveis/agregados; B: recicláveis como plástico, papel, metal, vidro, madeira e gesso; C: sem reciclagem viável; D: perigosos como tintas e solventes).','Obras','em cada obra', false),
  ('%CONAMA 307%',2,'Art. 4º','Não dispor resíduos de obra em aterros de resíduos domiciliares, encostas, corpos d''água, lotes vagos ou áreas protegidas.','Obras','contínua', false),
  ('%CONAMA 307%',3,'Art. 10','Dar a cada classe o destino previsto (classe A para reutilização ou aterro de RCC; classe D conforme normas de resíduos perigosos).','Obras','a cada destinação', false),
  -- CONAMA 362/2005
  ('%CONAMA 362%',1,null,'Não descartar óleo lubrificante usado: recolher e entregar a coletor autorizado pela ANP, guardando o certificado de coleta (inclui óleo de roçadeiras e motosserras, se trocado pela empresa).','Oficina e equipamentos','a cada troca de óleo', false),
  -- Lei RJ 4.191/2003
  ('%4.191/2003%',1,null,'Cumprir as regras estaduais de gerenciamento de resíduos (plano do gerador, logística reversa estadual e destinação licenciada).','Todas as unidades no RJ','contínua', false),
  -- Lei Rio 4.969/2008
  ('%4.969/2008%',1,null,'Cumprir as responsabilidades do gerador no município do Rio (grandes geradores e entulho de obra com destinação licenciada).','Escritório/obras no município do Rio','contínua', false),
  -- caixa d'água (RJ)
  ('Lei Estadual RJ 1.893/1991%',1,'Decreto 20.356/1994, art. 3º','Limpar e higienizar as caixas d''água e cisternas a cada 6 meses.','Escritório e oficina com reservatório de água','semestral', false),
  ('Lei Estadual RJ 1.893/1991%',2,'Art. 3º','Contratar só empresa com Certificado de Registro de Higienização (CRH) do INEA e guardar o comprovante de execução do serviço (NOP-INEA-16/18).','Escritório e oficina com reservatório de água','a cada limpeza', false),
  ('Lei Estadual RJ 1.893/1991%',3,'Art. 1º','Manter a água nos padrões de potabilidade: análise em laboratório credenciado após a limpeza.','Escritório e oficina com reservatório de água','semestral', false),
  ('Lei Municipal Rio 3.697/2003%',1,null,'Limpar e higienizar os reservatórios de água do estabelecimento no prazo da lei municipal e guardar o certificado (conferir a periodicidade no texto).','Escritório/oficina no município do Rio','conferir no texto', false),
  ('Portaria de Consolidação GM/MS 5/2017%',1,'Anexo XX','Garantir que a água para beber e preparar alimentos esteja no padrão de potabilidade (laudo de análise e manutenção de filtros/bebedouros).','Escritório, oficina e frentes de obra','conforme a limpeza dos reservatórios', false),
  -- ar-condicionado
  ('Lei 13.589/2018%',1,'Art. 1º','Ter o PMOC (Plano de Manutenção, Operação e Controle) dos aparelhos de ar-condicionado, com responsável técnico habilitado e ART.','Escritório climatizado','manter atualizado', false),
  ('Lei 13.589/2018%',2,'Art. 3º','Executar as manutenções previstas no PMOC e guardar os registros (limpeza de filtros, bandejas e componentes).','Escritório climatizado','conforme o PMOC (em geral mensal)', false),
  ('Portaria MS 3.523/1998%',1,'Art. 6º','Para sistemas acima de 5 TR (60.000 BTU/h): manter responsável técnico pelo PMOC.','Escritório climatizado','contínua', false),
  ('Portaria MS 3.523/1998%',2,'Art. 5º','Manter os sistemas de climatização limpos e em boas condições de operação e controle.','Escritório climatizado','conforme o PMOC', false),
  ('ABNT NBR 17037%',1,null,'Fazer a análise da qualidade do ar interior conforme a norma (parâmetros e frequência) quando o ambiente for de uso coletivo.','Escritório climatizado','semestral (conferir)', false),
  -- lixo no Rio
  ('Lei Municipal Rio 3.273/2001%',1,'Art. 7º, IX','Medir a geração diária de lixo: acima de 120 litros ou 60 kg por dia a empresa é grande gerador.','Escritório/oficina no município do Rio','anual ou quando mudar', false),
  ('Lei Municipal Rio 3.273/2001%',2,'Lei 3.273/2001 e Decreto 21.305/2002','Sendo grande gerador: contratar coleta por empresa credenciada pela Comlurb e guardar contrato e comprovantes.','Escritório/oficina no município do Rio','contínua', false),
  ('Lei Municipal Rio 3.273/2001%',3,'Art. 32','Acondicionar o lixo em sacos plásticos de 40 a 100 litros conforme a norma ABNT.','Escritório/oficina no município do Rio','contínua', false),
  ('Lei Municipal Rio 5.538/2012%',1,'Art. 2º','Separar o lixo em pelo menos dois tipos: recicláveis (saco incolor) e não recicláveis (saco preto ou verde).','Gerador de lixo extraordinário no Rio','contínua', false),
  ('Lei Municipal Rio 5.538/2012%',2,'Art. 3º','Ter contêineres específicos para armazenar os recicláveis e dar destino adequado.','Gerador de lixo extraordinário no Rio','contínua', false),
  ('Lei Estadual RJ 7.634/2017%',1,'Res. Conjunta SEAS/INEA 43/2021, art. 1º e 6º','Sendo grande gerador: oferecer os recicláveis primeiro às cooperativas de catadores cadastradas no portal do estado.','Grande gerador no RJ','a cada destinação', false),
  ('Resolução CONAMA 275/2001%',1,'Anexo','Identificar os coletores com o código de cores (azul papel, vermelho plástico, verde vidro, amarelo metal, laranja perigosos, cinza não reciclável) e treinar a equipe.','Escritório, oficina e canteiros','contínua', false),
  ('Resolução CONEMA 79/2018%',1,'NOP-INEA-35, item 2.2','Cadastrar a empresa no Sistema MTR do INEA e emitir MTR em todo transporte de resíduos no estado.','Obras, oficina e escritório no RJ','a cada transporte', false),
  ('Resolução CONEMA 79/2018%',2,'NOP-INEA-35','Conferir o recebimento (CDF) e enviar as declarações/inventário pedidos pelo sistema.','Gerador no RJ','conforme o sistema', false),
  ('Portaria MMA 280/2020%',1,null,'Acompanhar a revisão da portaria do MTR nacional e manter as declarações (DMR) quando aplicável.','Gerador sujeito a PGRS','anual', false),
  ('Resolução CONAMA 401/2008%',1,null,'Separar pilhas e baterias usadas e entregá-las em ponto de recebimento (comércio ou sistema de logística reversa), nunca no lixo comum.','Escritório e oficina','a cada descarte', false),
  ('Decreto 10.240/2020%',1,null,'Destinar eletroeletrônicos e seus componentes (computadores, impressoras, celulares) por logística reversa ou empresa licenciada, com comprovante.','Escritório','a cada descarte', false),
  ('Acordo setorial de lâmpadas%',1,null,'Guardar as lâmpadas com mercúrio inteiras, em local protegido, e entregá-las em ponto de logística reversa ou empresa licenciada.','Escritório, oficina e obras de manutenção','a cada descarte', false),
  -- pragas
  ('Lei Municipal Rio 1.353/1988%',1,'Art. 1º','Desinsetizar e desratizar as instalações por empresa especializada (conferir se o tipo de imóvel está na lista do art. 1º e a periodicidade do Decreto 8.738/1989).','Escritório/oficina no município do Rio','conferir no decreto', false),
  ('Lei Municipal Rio 1.353/1988%',2,'Decreto 8.738/1989, art. 3º','Guardar o documento que comprova a desinsetização e desratização do período.','Escritório/oficina no município do Rio','a cada serviço', false),
  ('Lei Estadual RJ 7.806/2017%',1,'Art. 5º','Conferir se o estabelecimento está no art. 3º; se estiver, providenciar desinsetização e desratização conforme as normas da ANVISA.','Escritório e oficina no RJ','conferir', false),
  ('RDC ANVISA 622/2022%',1,'Art. 6º e comprovante','Contratar controle de pragas só de empresa especializada licenciada, que use produtos registrados na ANVISA, e exigir o comprovante de execução do serviço.','Escritório e oficina','a cada serviço', false),
  -- incêndio
  ('Decreto Estadual RJ 42/2018%',1,null,'Ter o Certificado de Aprovação do Corpo de Bombeiros (ou o documento exigido para a ocupação) do imóvel do escritório/oficina.','Escritório e oficina','conferir validade', false),
  ('Decreto Estadual RJ 42/2018%',2,'Art. 17','Manter as medidas de segurança contra incêndio (extintores, sinalização, iluminação de emergência e saídas) em funcionamento, com manutenção registrada.','Escritório e oficina','contínua', false),
  ('ABNT NBR 12962%',1,null,'Inspecionar os extintores periodicamente e fazer manutenção e recarga por empresa certificada pelo Inmetro, guardando os comprovantes.','Escritório, oficina e veículos','inspeção mensal, recarga anual (conferir)', false),
  ('NR-23%',1,null,'Ter medidas de prevenção de incêndio, saídas de emergência desobstruídas e informar os trabalhadores sobre uso dos equipamentos e evacuação.','Escritório, oficina e obras','contínua', false),
  -- jardinagem / defensivos
  ('Normas INEA de jardinagem%',1,null,'Verificar se a Verde Brasilis precisa de registro, licença ou autorização no INEA para jardinagem profissional e capina química.','Serviços de paisagismo e controle de vegetação','antes de prestar o serviço', true),
  ('Normas INEA de jardinagem%',2,'NOP-INEA-16','Se aplicar produtos: emitir ao cliente o comprovante de execução de serviço no modelo do INEA.','Serviços com aplicação de produtos','a cada serviço', false),
  ('Normas INEA de jardinagem%',3,'NOP-INEA-17','Capina química só com autorização ambiental do INEA para a área específica.','Controle de vegetação com herbicida','a cada área', false),
  ('Normas INEA de jardinagem%',4,'NOP-INEA-20','Enviar ao INEA o relatório de acompanhamento das atividades (RAAE) quando exigido.','Empresas licenciadas para essas atividades','conforme o INEA', false),
  ('Lei 14.785/2023%',1,null,'Usar só produtos registrados, com receituário agronômico quando exigido, aplicados por pessoal treinado e com EPI.','Paisagismo e controle de vegetação com defensivos','a cada aplicação', true),
  ('Lei 14.785/2023%',2,null,'Fazer a tríplice lavagem e devolver as embalagens vazias no local indicado na nota fiscal, guardando o comprovante.','Paisagismo e controle de vegetação com defensivos','a cada compra', false),
  -- NRs que já estavam na lista
  ('NR-01%',1,'1.5','Manter o Programa de Gerenciamento de Riscos (PGR): inventário de riscos e plano de ação, por estabelecimento e por obra.','Escritório, oficina e obras','revisão a cada 2 anos ou quando mudar', false),
  ('NR-01%',2,'1.5','Incluir os fatores de risco psicossociais (assédio, sobrecarga, metas) no gerenciamento de riscos — capítulo em vigor desde maio/2026.','Todos os empregados','na revisão do PGR', false),
  ('NR-01%',3,'1.7','Dar treinamentos com registro (conteúdo, carga horária, instrutor e assinatura dos participantes).','Todos os empregados','conforme cada NR', false),
  ('NR-06%',1,null,'Fornecer gratuitamente o EPI adequado ao risco, com CA válido, e registrar a entrega (ficha de EPI).','Empregados de obras, oficina e paisagismo','a cada entrega', false),
  ('NR-06%',2,null,'Treinar sobre uso, guarda e conservação do EPI e substituí-lo quando danificado.','Empregados de obras, oficina e paisagismo','na admissão e quando necessário', false),
  ('NR-18%',1,null,'Ter o PGR da obra elaborado por profissional habilitado, com inventário de riscos de cada etapa.','Obras','em cada obra', false),
  ('NR-18%',2,null,'Garantir áreas de vivência no canteiro (sanitários, local para refeição, água potável, vestiário quando exigido).','Obras','em cada obra', false),
  ('NR-18%',3,null,'Dar o treinamento admissional e periódico da NR-18 e manter proteções coletivas (guarda-corpo, sinalização, andaimes conforme a norma).','Obras','admissão e periódico', false),
  ('NR-35%',1,null,'Fazer análise de risco e permissão de trabalho para atividades acima de 2 metros.','Obras e manutenção','a cada atividade', false),
  ('NR-35%',2,null,'Treinar os trabalhadores em altura (treinamento presencial desde jul/2026) e reciclar a cada 2 anos, com aptidão no ASO.','Obras e manutenção','a cada 2 anos', false),
  -- NRs novas
  ('NR-04%',1,null,'Verificar o dimensionamento do SESMT (grau de risco do CNAE e número de empregados) e contratar ou registrar o serviço quando exigido.','Empresa','anual ou quando mudar o quadro', false),
  ('NR-05%',1,null,'Constituir CIPA ou indicar o designado de segurança, conforme o número de empregados, com treinamento.','Empresa','mandato anual', false),
  ('NR-07%',1,null,'Manter o PCMSO elaborado por médico do trabalho, coerente com o PGR.','Todos os empregados','anual', false),
  ('NR-07%',2,null,'Fazer e guardar os ASO admissional, periódico, de retorno, de mudança de risco e demissional.','Todos os empregados','conforme o PCMSO', false),
  ('NR-10%',1,null,'Só trabalhadores autorizados e treinados executam serviços em eletricidade; adequar-se ao texto novo até 01/06/2027.','Obras e manutenção com eletricidade','treinamento e reciclagem', false),
  ('NR-12%',1,null,'Manter máquinas e ferramentas com proteções e manutenção registrada, e capacitar os operadores (inclui roçadeiras e motosserras).','Oficina, paisagismo e obras','contínua', false),
  ('NR-15%',1,null,'Avaliar ruído, calor e agentes químicos das atividades e pagar insalubridade quando houver (laudo técnico).','Obras, oficina e paisagismo','na revisão do PGR', false),
  ('NR-17%',1,null,'Fazer a avaliação ergonômica preliminar e adequar mobiliário, pausas e organização do trabalho.','Escritório e campo','na revisão do PGR', false),
  ('NR-21%',1,null,'Proteger quem trabalha ao ar livre contra sol, chuva e calor (abrigo, água, protetor e uniforme adequados).','Obras e paisagismo','contínua', false),
  ('NR-24%',1,null,'Manter instalações sanitárias, local de refeição e vestiário (quando exigido) limpos e em condições de uso.','Escritório, oficina e frentes de obra','contínua', false),
  ('NR-24%',2,'Portaria MTE 1.590/2026','Fornecer água potável, filtrada e fresca, sem copos coletivos (bebedouro de jato inclinado ou copos individuais), com limpeza e troca de filtros registradas.','Escritório, oficina e frentes de obra','contínua', false),
  ('NR-24%',3,'Portaria MTE 1.590/2026','Banheiro móvel só quando não houver outra solução, com higienização diária e registro dos esvaziamentos; adequar até o prazo de vigência.','Frentes de obra','diária', false),
  ('NR-26%',1,null,'Manter a FDS (ficha com dados de segurança) e rótulo de todo produto químico usado e treinar quem manuseia.','Escritório (limpeza), oficina, obras e paisagismo','a cada produto novo', false),
  ('NR-33%',1,null,'Se a equipe entrar em espaço confinado: permissão de entrada, vigia, medição de gases e treinamento específico.','Obras e manutenção (cisternas, reservatórios, galerias)','a cada entrada', false),
  -- resíduos de poda e jardinagem (PNRS)
  ('%12.305/2010%',7,'Arts. 9º e 47','Destinar os resíduos de poda, roçada e jardinagem (galhos, folhas, grama, terra) para compostagem, trituração ou destino licenciado, com MTR; nunca queimar nem deixar em terreno ou via pública.','Paisagismo, poda e roçada','a cada serviço', false),
  -- Código Florestal
  ('%12.651/2012%',1,'Arts. 7º e 8º','Não intervir em Área de Preservação Permanente (margens de rios e lagoas, encostas, topos de morro, nascentes) sem a autorização do órgão ambiental, mesmo em área urbana.','Paisagismo, roçada e manejo de vegetação','antes de cada serviço', true),
  ('%12.651/2012%',2,'Art. 69','Registrar as motosserras da empresa no IBAMA (CTF/APP) e manter a Licença de Porte e Uso (LPU) de cada uma, renovada a cada 2 anos, com cópia junto ao equipamento.','Poda e supressão de árvores','a cada 2 anos', false),
  ('%12.651/2012%',3,null,'Supressão de vegetação nativa só com autorização do órgão competente e cumprimento das condicionantes (reposição, compensação).','Manejo de vegetação','a cada serviço', false),
  -- Lei 9.605/1998
  ('%9.605/1998%',1,'Art. 49','Não destruir nem danificar plantas ornamentais em logradouros ou propriedade alheia: todo corte ou poda em área de terceiros só com autorização do dono e do órgão competente.','Paisagismo, poda e roçada','a cada serviço', false),
  ('%9.605/1998%',2,'Art. 29','Antes de podar ou suprimir, verificar ninhos e abrigos de fauna silvestre; havendo, parar e consultar o órgão ambiental.','Poda e supressão de árvores','a cada serviço', false),
  ('%9.605/1998%',3,'Art. 60','Não executar atividade que exija licença ou autorização ambiental sem tê-la (capina química, supressão, transporte de resíduos).','Todas as atividades com licença','contínua', false),
  -- Mata Atlântica
  ('Lei 11.428/2006%',1,'Art. 14','Antes de cortar ou suprimir vegetação nativa, identificar o estágio de regeneração (laudo de profissional habilitado) e obter a autorização do órgão competente (INEA; em área urbana, estágio médio pode ser o município com conselho e plano diretor).','Manejo de vegetação, limpeza de terreno e obras','a cada serviço', true),
  ('Lei 11.428/2006%',2,'Art. 17','Cumprir a compensação ambiental exigida na autorização (área equivalente ou reposição) e guardar a comprovação.','Manejo de vegetação','a cada autorização', false),
  ('Lei 11.428/2006%',3,'Decreto 6.660/2008','Transportar produto florestal nativo (lenha, toras) só com a autorização de transporte exigida.','Supressão de vegetação','a cada transporte', false),
  -- capina química
  ('Notas Técnicas ANVISA sobre capina%',1,'Nota ANVISA de 15/01/2010','Não fazer capina química em área urbana de livre circulação de pessoas (praças, calçadas, canteiros, vias); usar roçada e capina manual ou mecânica.','Roçada e capina','a cada serviço', true),
  ('Notas Técnicas ANVISA sobre capina%',2,'NT 04/2016','Capina química só em área de acesso restrito e isolável, com produto registrado para aquele uso, autorização do INEA (NOP-INEA-17) e parecer técnico/jurídico antes do contrato.','Roçada e capina (áreas industriais e privadas)','antes de cada contrato', true),
  -- Rio: poda e Fundação Parques e Jardins
  ('%Fundação Parques e Jardins%',1,null,'Poda, remoção e transplante de árvores em área pública no Rio só com autorização prévia da Fundação Parques e Jardins/SMAC; em área particular, conferir quando a prefeitura exige autorização.','Poda e supressão de árvores no município do Rio','a cada serviço', false),
  ('%Fundação Parques e Jardins%',2,null,'Manter a empresa e o responsável técnico (engenheiro agrônomo, florestal ou biólogo com CREA/CRBio) credenciados na Fundação Parques e Jardins quando exigido.','Poda e supressão de árvores no município do Rio','conferir validade', false),
  ('Autorização municipal para poda%',1,null,'Antes de podar, cortar ou transplantar árvore fora do Rio, consultar a regra do município (órgão, autorização, profissional habilitado) e guardar a autorização.','Poda e supressão de árvores nos demais municípios','a cada serviço', false),
  -- mudas
  ('Lei 10.711/2003%',1,null,'Comprar mudas e sementes só de fornecedor inscrito no RENASEM e guardar a nota com a identificação.','Paisagismo e plantio','a cada compra', false),
  ('Lei 10.711/2003%',2,null,'Se a empresa produzir ou vender mudas (viveiro próprio), inscrever-se no RENASEM.','Viveiro / produção de mudas','conferir', false),
  -- leis que já estavam na lista sem obrigação
  ('%5.194/1966%',1,null,'Manter a empresa registrada no CREA com responsável técnico e emitir ART de cada obra ou serviço de engenharia (inclui laudos de vegetação e projetos de paisagismo feitos por engenheiro).','Obras, paisagismo e manejo de árvores','a cada contrato', false),
  ('%12.378/2010%',1,null,'Manter o registro da empresa no CAU com responsável técnico e emitir RRT de cada serviço de arquitetura e paisagismo assinado por arquiteto.','Obras e paisagismo','a cada contrato', false),
  ('%13.709/2018%',1,'Arts. 7º, 37, 41 e 46','Tratar dados de clientes, funcionários e candidatos só com base legal, registrar as operações, indicar o encarregado e manter medidas de segurança.','Escritório','contínua', false),
  ('%8.078/1990%',1,'Arts. 30, 31 e 40','Entregar orçamento prévio discriminado e informação clara sobre o serviço, prazos e garantia, e cumprir o que foi ofertado.','Obras e paisagismo (clientes pessoa física)','a cada proposta', false),
  ('%6.938/1981%',1,'Art. 17, II','Verificar se alguma atividade da empresa exige inscrição no Cadastro Técnico Federal (CTF/APP) do IBAMA (ex.: uso de motosserra, transporte de resíduos) e manter o certificado de regularidade.','Empresa','anual', true),
  ('%Complementar 140/2011%',1,null,'Identificar, para cada serviço, qual órgão licencia ou autoriza (União, estado ou município) antes de executar.','Obras, manejo de vegetação e resíduos','a cada contrato', false),
  ('%CONAMA 237/1997%',1,null,'Verificar se a atividade da empresa ou do serviço contratado está sujeita a licenciamento ambiental e guardar a licença ou a declaração de inexigibilidade.','Empresa e obras','a cada novo tipo de serviço', true),
  ('%46.890/2019%',1,null,'Seguir o SELCA no RJ: licença, autorização ou certidão ambiental do INEA quando o serviço exigir (ex.: capina química, supressão de vegetação).','Obras, manejo de vegetação e capina','a cada serviço', false),
  ('%NBR 16280%',1,null,'Antes de obra em edificação, entregar ao síndico ou responsável o plano de reforma com responsável técnico (ART/RRT) e seguir as condições aprovadas.','Obras em edifícios','a cada obra', false),
  ('%NBR 5674%',1,null,'Nos contratos de manutenção predial, seguir o programa de manutenção do edifício e registrar os serviços executados.','Obras de manutenção predial','a cada contrato', false)
  ) as v(padrao, ordem, artigo, obrigacao, aplica, freq, parecer)
  cross join lateral (select x.id from public.iso_requisitos x where x.titulo ilike v.padrao order by x.criado_em limit 1) r
 where not exists (select 1 from public.iso_obrigacoes o where o.requisito_id = r.id and lower(o.obrigacao) = lower(v.obrigacao));

-- 3. ATIVIDADES DE CADA OBRIGAÇÃO (só nas criadas por esta migração e ainda sem atividade)
update public.iso_obrigacoes o
   set atividades = array_remove(array[
         case when o.aplicavel_a ~* 'escrit'                                     then 'escritorio' end,
         case when o.aplicavel_a ~* 'oficina|equipamento|veícul'                  then 'oficina' end,
         case when o.aplicavel_a ~* 'obra|canteiro|manuten|limpeza de terreno'    then 'obras' end,
         case when o.aplicavel_a ~* 'paisag|jardin|plantio|viveiro|vegeta'        then 'areas_verdes' end,
         case when o.aplicavel_a ~* 'poda|árvore|supress|motosserra|florestal'   then 'manejo_arboreo' end,
         case when o.aplicavel_a ~* 'capina|roçad|herbicid|defensiv'              then 'capina' end,
         case when o.aplicavel_a ~* 'resíduo|transporte|gerador|descarte|coleta'  then 'residuos' end
       ]::text[], null),
       atualizado_em = now()
 where o.criado_por = 'migração v95' and o.atividades = '{}';

commit;

-- Conferência: cada lei com quantas obrigações tem
select r.esfera, coalesce(r.municipio, r.uf, '') as local, r.titulo,
       count(o.id) filter (where o.ativo) as obrigacoes,
       (select string_agg(distinct a, ', ') from public.iso_obrigacoes o2, unnest(o2.atividades) a where o2.requisito_id = r.id) as atividades,
       r.prazo_atender
  from public.iso_requisitos r
  left join public.iso_obrigacoes o on o.requisito_id = r.id
 where r.ativo
 group by r.id, r.esfera, r.municipio, r.uf, r.titulo, r.prazo_atender
 order by (count(o.id) filter (where o.ativo)) = 0 desc, r.esfera, r.titulo;
