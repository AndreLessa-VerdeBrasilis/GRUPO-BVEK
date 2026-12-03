-- =====================================================================
-- CRM Grupo BVEK — migração v99 — Sistema de Gestão (página /gestao)
-- Pedido do André (03/dez/2026), depois da reunião com a Greenlegis:
-- a Gestão sai do cantinho do CRM e vira um sistema próprio, com o mesmo
-- login, o mesmo banco e a mesma identidade visual. Por enquanto só
-- ISO 9001 e ISO 14001 (45001 e 37001 ficam preparadas como meta futura).
--
--  1. Temas e etiquetas nos requisitos legais
--     - iso_requisitos.tema: ambiental, qualidade, sst, trabalhista,
--       previdenciario, lgpd, compliance, bombeiros, outro
--     - iso_obrigacoes.tags: proibicao, acao, documento, equipe,
--       estrutura, terceirizacao, treinamento
--     Na primeira vez o banco sugere tema e etiquetas pelo texto (dá para
--     corrigir na tela). Depois não mexe mais.
--  2. Normas técnicas (ABNT/NBR/ISO): continuam em iso_requisitos (tipo
--     norma_tecnica), com campos novos: edição, situação da norma (em vigor,
--     cancelada, substituída, a conferir), data da conferência no catálogo
--     da ABNT e onde está a cópia comprada. O TEXTO da norma não fica no
--     sistema (é da ABNT/ISO): só o cadastro e o que a empresa precisa fazer.
--  3. Autoauditoria: gestao_clausulas (cada item da ISO 9001 e da 14001,
--     com o que a empresa precisa ter, escrito com as nossas palavras) +
--     gestao_clausulas_avaliacoes (histórico de cada autoavaliação).
--  4. LAIA — levantamento de aspectos e impactos ambientais: gestao_laia.
--     Entra um RASCUNHO por atividade da empresa, para revisar.
--  5. Documentos do auditor: gestao_documentos (link do SharePoint ligado
--     às cláusulas). Entra o levantamento feito no SharePoint em 03/dez/2026
--     e a lista do que ainda falta (situação "falta").
--  6. Agenda corporativa: gestao_agenda (compromissos lançados à mão:
--     auditoria externa, auditoria interna, análise crítica, simulado…).
--     O resto da agenda é montado sozinho na tela (prazos legais,
--     obrigações periódicas, documentos, certidões, tarefas ISO).
--
-- Permissões: administrador faz tudo; consultoria ISO lê, cadastra e
-- altera (não apaga) — igual às normas ISO do CRM.
-- Pode rodar mais de uma vez. Não apaga dados. Precisa da v97 rodada antes.
-- =====================================================================
begin;

-- 1. TEMA DO REQUISITO E ETIQUETAS DA OBRIGAÇÃO -------------------------------
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'iso_requisitos' and column_name = 'tema') then
    alter table public.iso_requisitos add column tema text;
    -- sugestão inicial pelo texto (só na primeira vez)
    update public.iso_requisitos set tema = case
        when tipo = 'nr' or titulo ~* '(^|\W)NR[ -]?\d' then 'sst'
        when titulo ~* '(bombeiro|COSCIP|extintor|incêndio|incendio|pânico|panico)' or orgao ~* 'CBMERJ|bombeiro' then 'bombeiros'
        when titulo ~* '(13\.709|LGPD|dados pessoais)' then 'lgpd'
        when titulo ~* '(12\.846|anticorrup|compliance|suborno)' then 'compliance'
        when titulo ~* '(previd|INSS|8\.212|8\.213|eSocial)' then 'previdenciario'
        when titulo ~* '(CLT|trabalh|5\.452|convenção coletiva|convencao coletiva|FGTS)' then 'trabalhista'
        when titulo ~* '(ISO 9001|\mART\M|\mCAU\M|\mCREA\M|16280|5674|consumidor|8\.078)' then 'qualidade'
        else 'ambiental' end
     where tema is null;
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'iso_obrigacoes' and column_name = 'tags') then
    alter table public.iso_obrigacoes add column tags text[] not null default '{}';
    update public.iso_obrigacoes set tags = array_remove(array[
        case when obrigacao ~* '(proib|vedad|não pode|nao pode|é vedado|não é permitido|nao e permitido)' then 'proibicao' end,
        case when obrigacao ~* '(treina|capacita|curso|orienta)' then 'treinamento' end,
        case when obrigacao ~* '(registr|document|laudo|licen|certific|cadastr|MTR|CDF|plano|programa|relatório|relatorio|\mART\M|\mRRT\M|autoriza|inventário|inventario|declara)' then 'documento' end,
        case when obrigacao ~* '(fornecedor|terceir|transportador|destinador|empresa licenciada|prestador|contratad)' then 'terceirizacao' end,
        case when obrigacao ~* '(equipamento|extintor|caixa|reservatório|reservatorio|máquina|maquina|instalaç|instalac|ferrament|veículo|veiculo|\mEPI\M|sinaliza)' then 'estrutura' end,
        case when obrigacao ~* '(CIPA|designad|responsável técnico|responsavel tecnico|equipe|SESMT|brigad|profissional habilitado)' then 'equipe' end,
        'acao'], null)
     where tags = '{}';
  end if;
end $$;
alter table public.iso_requisitos drop constraint if exists iso_requisitos_tema_chk;
alter table public.iso_requisitos add constraint iso_requisitos_tema_chk
  check (tema is null or tema in ('ambiental','qualidade','sst','trabalhista','previdenciario','lgpd','compliance','bombeiros','outro'));

-- 2. CAMPOS DAS NORMAS TÉCNICAS (em iso_requisitos, tipo norma_tecnica) -------
alter table public.iso_requisitos add column if not exists norma_codigo       text;    -- ex.: ABNT NBR 12962
alter table public.iso_requisitos add column if not exists norma_edicao       text;    -- ex.: 2016 · Emenda 1:2024
alter table public.iso_requisitos add column if not exists norma_situacao     text not null default 'a_conferir';
alter table public.iso_requisitos add column if not exists norma_conferida_em date;    -- última conferência no catálogo da ABNT
alter table public.iso_requisitos add column if not exists norma_substituta   text;    -- quando cancelada/substituída: por qual
alter table public.iso_requisitos add column if not exists copia_possui       boolean not null default false;  -- a empresa tem a norma comprada
alter table public.iso_requisitos add column if not exists copia_link         text;    -- onde está a cópia (SharePoint)
alter table public.iso_requisitos add column if not exists copia_adquirida_em date;
alter table public.iso_requisitos drop constraint if exists iso_requisitos_norma_sit_chk;
alter table public.iso_requisitos add constraint iso_requisitos_norma_sit_chk
  check (norma_situacao in ('em_vigor','cancelada','substituida','a_conferir'));

-- normas a acrescentar (entram "a conferir"; o texto não entra — só o cadastro)
insert into public.iso_requisitos (norma, tipo, esfera, titulo, orgao, ementa, origem, criado_por, tema, norma_codigo)
select v.norma, 'norma_tecnica', 'outro', v.titulo, 'ABNT', v.ementa, 'lista_inicial', 'migração v99', v.tema, v.codigo
  from (values
  ('9001', 'ABNT NBR ISO 9001:2026 — Sistemas de gestão da qualidade (nova edição)', 'ABNT NBR ISO 9001',
   'Nova edição da ISO 9001 (publicada pela ISO em set/2026; a versão em português da ABNT pode sair depois). Conferir com a certificadora qual edição será auditada e o prazo de transição.', 'qualidade'),
  ('ambas','ABNT NBR ISO 19011 — Diretrizes para auditoria de sistemas de gestão', 'ABNT NBR ISO 19011',
   'Referência para planejar e fazer a auditoria interna (não é requisito certificável).', 'qualidade'),
  ('14001','ABNT NBR 10004 — Resíduos sólidos: classificação', 'ABNT NBR 10004',
   'Classificação dos resíduos (perigosos / não perigosos) para armazenar, transportar e destinar corretamente.', 'ambiental'),
  ('14001','ABNT NBR 11174 — Armazenamento de resíduos não perigosos', 'ABNT NBR 11174',
   'Como armazenar resíduos não perigosos (área coberta, identificação, separação).', 'ambiental'),
  ('14001','ABNT NBR 12235 — Armazenamento de resíduos sólidos perigosos', 'ABNT NBR 12235',
   'Como armazenar resíduos perigosos (lâmpadas, pilhas, estopas contaminadas) até a coleta.', 'ambiental'),
  ('14001','ABNT NBR 16246-1 — Florestas urbanas: manejo de árvores — poda', 'ABNT NBR 16246-1',
   'Técnicas de poda de árvores urbanas (cortes corretos, épocas, segurança). Base técnica do serviço de poda.', 'ambiental'),
  ('ambas','ABNT NBR 14725 — Produtos químicos: informações de segurança (FDS / rotulagem)', 'ABNT NBR 14725',
   'Ficha com dados de segurança (FDS) e rotulagem dos produtos químicos usados (tintas, solventes, adubos).', 'sst'),
  ('ambas','ABNT NBR 12693 — Sistemas de proteção por extintores de incêndio', 'ABNT NBR 12693',
   'Quantidade, tipo e posição dos extintores nas instalações.', 'bombeiros'),
  ('ambas','ABNT NBR 13434 — Sinalização de segurança contra incêndio e pânico', 'ABNT NBR 13434',
   'Placas de rota de fuga, saída e equipamentos de incêndio.', 'bombeiros'),
  ('9001', 'ABNT NBR 5410 — Instalações elétricas de baixa tensão', 'ABNT NBR 5410',
   'Base técnica para serviços elétricos de baixa tensão em obras e manutenção predial.', 'qualidade')
  ) as v(norma, titulo, codigo, ementa, tema)
on conflict do nothing;

-- código das normas que já existiam (só onde está em branco)
update public.iso_requisitos
   set norma_codigo = btrim(regexp_replace(split_part(titulo, ' — ', 1), ':\d{4}.*$', ''))
 where tipo = 'norma_tecnica' and norma_codigo is null;

-- 3. AUTOAUDITORIA: CLÁUSULAS DAS NORMAS E HISTÓRICO --------------------------
create table if not exists public.gestao_clausulas (
  id                 uuid primary key default gen_random_uuid(),
  norma              text not null,                    -- 9001, 14001 (45001, 37001: meta futura)
  clausula           text not null,                    -- ex.: 6.1.2
  titulo             text not null,
  secao              text,                             -- 4 Contexto · 5 Liderança · 6 Planejamento · 7 Apoio · 8 Operação · 9 Avaliação · 10 Melhoria
  o_que_ter          text,                             -- o que a empresa precisa ter (com as nossas palavras)
  evidencia_sugerida text,                             -- o que mostrar ao auditor
  onde_no_sistema    text,                             -- onde isso já está no CRM / na Gestão
  ordem              integer not null default 0,
  situacao           text not null default 'avaliar',
  evidencia          text,                             -- evidência da última autoavaliação
  responsavel        text,
  observacao         text,
  ultima_avaliacao   date,
  proxima_avaliacao  date,
  ativo              boolean not null default true,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);
create unique index if not exists gestao_clausulas_uk on public.gestao_clausulas (norma, clausula);
alter table public.gestao_clausulas drop constraint if exists gestao_clausulas_norma_chk;
alter table public.gestao_clausulas add constraint gestao_clausulas_norma_chk check (norma in ('9001','14001','45001','37001'));
alter table public.gestao_clausulas drop constraint if exists gestao_clausulas_sit_chk;
alter table public.gestao_clausulas add constraint gestao_clausulas_sit_chk
  check (situacao in ('avaliar','atendido','parcial','nao_atendido','nao_aplicavel'));

create table if not exists public.gestao_clausulas_avaliacoes (
  id            uuid primary key default gen_random_uuid(),
  clausula_id   uuid not null references public.gestao_clausulas(id) on delete cascade,
  data          date not null default ((now() at time zone 'America/Sao_Paulo')::date),
  situacao      text not null,
  evidencia     text,
  observacao    text,
  avaliado_por  text,
  criado_em     timestamptz not null default now()
);
create index if not exists gestao_clausulas_aval_idx on public.gestao_clausulas_avaliacoes (clausula_id, data desc);
alter table public.gestao_clausulas_avaliacoes drop constraint if exists gestao_clausulas_aval_sit_chk;
alter table public.gestao_clausulas_avaliacoes add constraint gestao_clausulas_aval_sit_chk
  check (situacao in ('avaliar','atendido','parcial','nao_atendido','nao_aplicavel'));

create or replace function public.bvek_gestao_clausula_aval_antes() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.avaliado_por, '') = '' then
    new.avaliado_por := coalesce((select nullif(nome, '') from public.perfis where id = auth.uid()),
                                 auth.jwt() ->> 'email', 'Gestão');
  end if;
  return new;
end $$;
drop trigger if exists bvek_gestao_clausula_aval_antes on public.gestao_clausulas_avaliacoes;
create trigger bvek_gestao_clausula_aval_antes before insert on public.gestao_clausulas_avaliacoes
  for each row execute function public.bvek_gestao_clausula_aval_antes();

-- a cláusula passa a mostrar a avaliação mais recente; próxima autoavaliação em 12 meses
create or replace function public.bvek_gestao_clausula_aval_depois() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.gestao_clausulas
     set situacao          = new.situacao,
         evidencia         = coalesce(nullif(btrim(new.evidencia), ''), evidencia),
         ultima_avaliacao  = new.data,
         proxima_avaliacao = (new.data + interval '12 months')::date,
         atualizado_em     = now()
   where id = new.clausula_id
     and (ultima_avaliacao is null or ultima_avaliacao <= new.data);
  return new;
end $$;
drop trigger if exists bvek_gestao_clausula_aval_depois on public.gestao_clausulas_avaliacoes;
create trigger bvek_gestao_clausula_aval_depois after insert on public.gestao_clausulas_avaliacoes
  for each row execute function public.bvek_gestao_clausula_aval_depois();

-- carga das cláusulas (estrutura comum às duas normas; textos nossos, não o texto da ISO)
insert into public.gestao_clausulas (norma, clausula, titulo, secao, o_que_ter, evidencia_sugerida, onde_no_sistema, ordem)
select v.norma, v.clausula, v.titulo, v.secao, v.o_que_ter, v.evid, v.onde, v.ordem
  from (values
  -- ISO 9001 --------------------------------------------------------------
  ('9001','4.1','Contexto da organização','4 Contexto',
   'Saber e registrar o que, dentro e fora da empresa, ajuda ou atrapalha entregar serviço com qualidade (mercado, equipe, clientes, concorrência, clima). Revisar ao menos uma vez por ano.',
   'Análise de contexto (ex.: quadro de forças e fraquezas) datada e revisada na análise crítica.', null, 10),
  ('9001','4.2','Partes interessadas','4 Contexto',
   'Lista de quem é afetado pelo nosso serviço (clientes, funcionários, fornecedores, órgãos públicos, vizinhança) e o que cada um espera de nós.',
   'Lista de partes interessadas com as expectativas e como atendemos.', null, 20),
  ('9001','4.3','Escopo do sistema de gestão','4 Contexto',
   'Escrever o que o sistema de gestão cobre: empresa, endereço, serviços e o que não se aplica (com justificativa).',
   'Escopo documentado (no manual ou documento próprio).', null, 30),
  ('9001','4.4','Processos do sistema de gestão','4 Contexto',
   'Mapa dos processos (comercial, planejamento, execução, compras, RH, financeiro), com entradas, saídas, responsáveis e indicadores.',
   'Mapa / planilha de processos.', 'SharePoint: VB-GES-CTL-PROCESSOS_VERDE_BRASILIS.xlsx', 40),
  ('9001','5.1','Liderança e comprometimento','5 Liderança',
   'A direção participa: define política e objetivos, garante recursos, acompanha resultados e põe o cliente em primeiro lugar.',
   'Atas de reunião da direção, análise crítica, comunicados.', null, 50),
  ('9001','5.2','Política da qualidade','5 Liderança',
   'Política escrita, assinada pela direção, coerente com o negócio, divulgada aos funcionários e disponível a quem pedir.',
   'Política impressa/afixada e no site; registro de divulgação.', null, 60),
  ('9001','5.3','Papéis, responsabilidades e autoridades','5 Liderança',
   'Quem faz o quê: organograma e responsabilidades de cada função, incluindo quem responde pelo sistema de gestão.',
   'Organograma e descrição de cargos.', 'SharePoint: organograma; CRM: cadastro de funcionários e cargos', 70),
  ('9001','6.1','Riscos e oportunidades','6 Planejamento',
   'Levantar o que pode dar errado (e o que pode ser aproveitado) em cada processo e planejar ações.',
   'Matriz de riscos e oportunidades com ações e responsáveis.', null, 80),
  ('9001','6.2','Objetivos da qualidade','6 Planejamento',
   'Objetivos mensuráveis (ex.: prazo de entrega, satisfação do cliente, retrabalho) com meta, responsável, prazo e forma de medir.',
   'Quadro de objetivos e indicadores acompanhado mês a mês.', null, 90),
  ('9001','6.3','Planejamento de mudanças','6 Planejamento',
   'Mudanças no sistema (novo serviço, nova unidade, troca de sistema) são planejadas: motivo, riscos, recursos e responsáveis.',
   'Registro da mudança planejada (ata, plano).', null, 100),
  ('9001','7.1.3','Infraestrutura (equipamentos e veículos)','7 Apoio',
   'Equipamentos, ferramentas e veículos em condição de uso, com manutenção e inspeção registradas.',
   'Checklists de máquinas, inventário, registros de manutenção.', 'CRM: Inventário; SharePoint: 01.3.4_CHECKLISTS PREENCHIDOS', 110),
  ('9001','7.1.4','Ambiente para a operação dos processos','7 Apoio',
   'Condições de trabalho adequadas (segurança, saúde, ergonomia, clima de trabalho).',
   'PGR, PCMSO, avaliação de riscos psicossociais.', 'SharePoint: 01.3.2_PROGRAMAS PGR PCMSO', 120),
  ('9001','7.1.5','Recursos de monitoramento e medição','7 Apoio',
   'Instrumentos de medição usados para aceitar serviço (trena, nível, multímetro, medidor de aterramento) conferidos ou calibrados. Se não houver medição que dependa de calibração, justificar.',
   'Lista de instrumentos e certificados de calibração.', null, 130),
  ('9001','7.1.6','Conhecimento organizacional','7 Apoio',
   'O conhecimento para fazer os serviços está guardado (procedimentos, lições aprendidas) e não depende de uma pessoa só.',
   'POPs, padrão de nomenclatura, registros de lições aprendidas.', 'SharePoint: 00.1.1_POPS', 140),
  ('9001','7.2','Competência','7 Apoio',
   'Para cada função: formação, treinamento e experiência exigidos; registro de que cada pessoa atende e de que o treinamento funcionou.',
   'Matriz de competências, certificados de treinamento, avaliação de eficácia.', 'CRM: Documentos e certidões → Treinamentos (NR); Currículos', 150),
  ('9001','7.3','Conscientização','7 Apoio',
   'Funcionários sabem a política, os objetivos, a sua contribuição e o que acontece se não seguirem o sistema.',
   'Integração de novos funcionários, DDS, comunicados assinados.', 'CRM: Comunicados', 160),
  ('9001','7.4','Comunicação','7 Apoio',
   'Definir o que se comunica, quando, a quem, como e quem comunica (interna e externa).',
   'Plano / matriz de comunicação.', null, 170),
  ('9001','7.5','Informação documentada','7 Apoio',
   'Documentos com código, revisão e aprovação; registros guardados e protegidos; versões antigas fora de uso.',
   'Padrão de nomenclatura, lista mestra de documentos (aba Documentos do auditor), controle de revisões.', 'Gestão: Documentos do auditor; SharePoint: BVK-GES-MAN-PADRAO_DE_ORGANIZACAO_E_NOMENCLATURA', 180),
  ('9001','8.1','Planejamento e controle operacional','8 Operação',
   'Cada serviço é planejado antes de começar: escopo, recursos, critérios de aceite e registros.',
   'Ordem de serviço, cronograma, procedimento de execução.', 'CRM: Ordem de serviço detalhada; Cronograma', 190),
  ('9001','8.2','Requisitos do cliente (propostas e contratos)','8 Operação',
   'Entender o que o cliente pede, conferir se a empresa consegue entregar antes de propor, registrar revisões e mudanças de pedido.',
   'Propostas com revisões, contratos, pedidos do cliente.', 'CRM: Funil de propostas, Contratos, Pedidos do cliente', 200),
  ('9001','8.3','Projeto e desenvolvimento','8 Operação',
   'Se a empresa elabora projetos (ex.: projeto executivo, paisagismo), controlar entradas, revisões, verificação e validação. Se não elabora, justificar a não aplicação no escopo.',
   'Registros de projeto ou justificativa de não aplicação.', null, 210),
  ('9001','8.4','Fornecedores e serviços terceirizados','8 Operação',
   'Critérios para escolher, avaliar e reavaliar fornecedores e terceirizados; o que foi comprado é conferido no recebimento.',
   'Cadastro e avaliação de fornecedores, conferência de recebimento.', 'CRM: Fornecedores', 220),
  ('9001','8.5','Execução do serviço','8 Operação',
   'Serviço feito sob condições controladas: instruções, equipe capacitada, registro diário, cuidado com bens do cliente, controle de mudanças.',
   'Diário de obra, OS, fotos, relatórios ao cliente.', 'CRM: Diário de obra, Relatório de execução', 230),
  ('9001','8.6','Liberação do serviço','8 Operação',
   'Conferir o serviço antes de entregar e registrar quem aprovou (incluindo aceite do cliente).',
   'Termo de entrega / aceite, checklist de conclusão.', null, 240),
  ('9001','8.7','Serviço não conforme','8 Operação',
   'Quando algo sai errado: identificar, segurar, corrigir e registrar o que foi feito.',
   'Registros de não conformidade (RNC).', 'SharePoint: RNC E INCIDENTES', 250),
  ('9001','9.1','Monitoramento, medição e satisfação do cliente','9 Avaliação',
   'Medir os indicadores dos objetivos e a satisfação dos clientes, analisar os resultados.',
   'Indicadores, pesquisa de satisfação, análise dos dados.', 'CRM: Painel', 260),
  ('9001','9.2','Auditoria interna','9 Avaliação',
   'Auditoria interna planejada (programa anual), feita por quem não audita o próprio trabalho, com relatório e ações.',
   'Programa de auditoria, relatório, lista de auditores.', null, 270),
  ('9001','9.3','Análise crítica pela direção','9 Avaliação',
   'Reunião da direção, ao menos anual, olhando resultados, auditorias, clientes, fornecedores, riscos e decidindo melhorias.',
   'Ata de análise crítica com entradas e decisões.', null, 280),
  ('9001','10.2','Não conformidade e ação corretiva','10 Melhoria',
   'Para cada problema: corrigir, achar a causa, agir para não repetir e verificar se a ação funcionou.',
   'RNC com análise de causa e verificação de eficácia.', 'SharePoint: RNC E INCIDENTES', 290),
  ('9001','10.3','Melhoria contínua','10 Melhoria',
   'Mostrar que o sistema melhora com o tempo (indicadores, ações concluídas, sugestões).',
   'Histórico de indicadores e ações de melhoria.', null, 300),
  -- ISO 14001 -------------------------------------------------------------
  ('14001','4.1','Contexto e condições ambientais','4 Contexto',
   'Registrar o que afeta e é afetado pelo meio ambiente nas atividades (clima, áreas de preservação dos clientes, disponibilidade de destinadores de resíduos).',
   'Análise de contexto incluindo questões ambientais.', null, 10),
  ('14001','4.2','Partes interessadas e obrigações de conformidade','4 Contexto',
   'Lista das partes interessadas e quais das suas exigências viram obrigação (ex.: exigências ambientais de contrato de cliente).',
   'Lista de partes interessadas ligada à matriz de requisitos legais.', 'Gestão: Requisitos legais (tipo requisito de cliente)', 20),
  ('14001','4.3','Escopo do sistema de gestão ambiental','4 Contexto',
   'Escopo escrito: unidades (escritório e oficina), atividades e serviços cobertos.',
   'Escopo documentado.', 'CRM: Quadro para auditoria (escopo por atividade)', 30),
  ('14001','4.4','Sistema de gestão ambiental','4 Contexto',
   'Os processos do SGA estão definidos e integrados aos processos do negócio.',
   'Mapa de processos com os controles ambientais.', null, 40),
  ('14001','5.1','Liderança e comprometimento','5 Liderança',
   'A direção responde pelo desempenho ambiental, garante recursos e acompanha os resultados.',
   'Análise crítica, atas, recursos aprovados.', null, 50),
  ('14001','5.2','Política ambiental','5 Liderança',
   'Política assinada com o compromisso de proteger o meio ambiente, prevenir poluição, cumprir as leis e melhorar sempre; divulgada.',
   'Política ambiental (ou integrada qualidade e meio ambiente).', null, 60),
  ('14001','5.3','Papéis e responsabilidades ambientais','5 Liderança',
   'Quem responde pelo SGA e pelas atividades com impacto ambiental.',
   'Organograma e responsabilidades.', null, 70),
  ('14001','6.1.1','Riscos e oportunidades ambientais','6 Planejamento',
   'Riscos e oportunidades ligados aos aspectos ambientais, às leis e ao contexto, com ações planejadas.',
   'Matriz de riscos e oportunidades.', null, 80),
  ('14001','6.1.2','Aspectos ambientais (LAIA)','6 Planejamento',
   'Levantamento de aspectos e impactos de cada atividade (normal, anormal e emergência), com critério de significância e visão de ciclo de vida.',
   'LAIA revisada, critério de significância.', 'Gestão: Aspectos ambientais (LAIA)', 90),
  ('14001','6.1.3','Requisitos legais e outros requisitos','6 Planejamento',
   'Saber quais leis e exigências se aplicam, como se aplicam e manter a lista atualizada.',
   'Matriz de requisitos legais com obrigações por atividade.', 'Gestão: Requisitos legais', 100),
  ('14001','6.1.4','Planejamento de ações','6 Planejamento',
   'Ações para aspectos significativos, requisitos legais e riscos, com responsável e prazo.',
   'Planos de ação ligados às obrigações e à LAIA.', 'CRM: Tarefas das normas ISO', 110),
  ('14001','6.2','Objetivos ambientais','6 Planejamento',
   'Objetivos ambientais mensuráveis (ex.: reduzir resíduo sem destinação, consumo de água/energia) com plano.',
   'Quadro de objetivos e indicadores ambientais.', null, 120),
  ('14001','7.2','Competência ambiental','7 Apoio',
   'Quem executa atividades com impacto ambiental é capacitado (resíduos, poda, emergência).',
   'Treinamentos e certificados.', 'CRM: Treinamentos (NR)', 130),
  ('14001','7.3','Conscientização ambiental','7 Apoio',
   'Funcionários conhecem a política, os aspectos significativos da sua atividade e as consequências de não seguir.',
   'Integração, DDS ambiental, comunicados.', 'CRM: Comunicados', 140),
  ('14001','7.4','Comunicação interna e externa','7 Apoio',
   'O que comunicar sobre meio ambiente, a quem e como; responder a reclamações externas.',
   'Plano de comunicação; canal de ouvidoria.', 'CRM: Ouvidoria do site (RH → Denúncias)', 150),
  ('14001','7.5','Informação documentada','7 Apoio',
   'Mesmo controle de documentos e registros da ISO 9001.',
   'Lista mestra e padrão de nomes.', 'Gestão: Documentos do auditor', 160),
  ('14001','8.1','Controle operacional','8 Operação',
   'Controles para os aspectos significativos (resíduos, produtos químicos, poda, obras), inclusive o que é terceirizado, e exigências ambientais passadas aos fornecedores.',
   'PGRS, POPs, MTR/CDF, exigências a terceirizados.', 'Gestão: Requisitos legais (etiqueta terceirização)', 170),
  ('14001','8.2','Preparação e resposta a emergências','8 Operação',
   'Plano para emergências ambientais (vazamento de combustível, incêndio, queda de árvore), com kit de emergência, treinamento e simulado periódico.',
   'Plano de emergência e registro de simulado.', null, 180),
  ('14001','9.1.1','Monitoramento e medição ambiental','9 Avaliação',
   'Medir o que importa (resíduos gerados e destinados, consumos, indicadores dos objetivos).',
   'Planilhas de indicadores ambientais, MTRs.', null, 190),
  ('14001','9.1.2','Avaliação do atendimento aos requisitos legais','9 Avaliação',
   'Avaliar periodicamente se cada obrigação legal está sendo cumprida e registrar o resultado.',
   'Histórico de avaliações das obrigações.', 'Gestão: Requisitos legais (histórico de avaliações)', 200),
  ('14001','9.2','Auditoria interna','9 Avaliação',
   'Auditoria interna do SGA (pode ser junto com a da ISO 9001).',
   'Programa e relatório de auditoria.', null, 210),
  ('14001','9.3','Análise crítica pela direção','9 Avaliação',
   'Análise crítica incluindo desempenho ambiental, requisitos legais, comunicação das partes interessadas e riscos.',
   'Ata de análise crítica.', null, 220),
  ('14001','10.2','Não conformidade e ação corretiva','10 Melhoria',
   'Problemas ambientais tratados: corrigir, mitigar o impacto, achar a causa e evitar que se repita.',
   'RNC ambiental com causa e eficácia.', 'SharePoint: RNC E INCIDENTES', 230),
  ('14001','10.3','Melhoria contínua','10 Melhoria',
   'Mostrar melhoria do desempenho ambiental ao longo do tempo.',
   'Histórico de indicadores e ações.', null, 240)
  ) as v(norma, clausula, titulo, secao, o_que_ter, evid, onde, ordem)
on conflict (norma, clausula) do nothing;

-- 4. LAIA — ASPECTOS E IMPACTOS AMBIENTAIS ------------------------------------
create table if not exists public.gestao_laia (
  id               uuid primary key default gen_random_uuid(),
  atividade        text not null,             -- mesmas atividades das obrigações (escritorio, oficina, obras, areas_verdes, manejo_arboreo, capina, residuos)
  tarefa           text,                      -- ex.: roçada com roçadeira a combustão
  aspecto          text not null,             -- o que a atividade gera/consome
  impacto          text not null,             -- o efeito no meio ambiente
  condicao         text not null default 'normal',    -- normal · anormal · emergencia
  incidencia       text not null default 'direta',    -- direta (nós fazemos) · indireta (terceiro / cliente)
  classe           text not null default 'adverso',   -- adverso · benefico
  severidade       integer not null default 1,        -- 1 baixa · 2 média · 3 alta
  frequencia       integer not null default 1,        -- 1 rara · 2 ocasional · 3 frequente
  abrangencia      integer not null default 1,        -- 1 no local · 2 vizinhança · 3 região
  req_legal        boolean not null default false,    -- há requisito legal ligado (significativo sempre)
  parte_interessada boolean not null default false,   -- há cobrança de parte interessada (significativo sempre)
  pontuacao        integer generated always as (severidade + frequencia + abrangencia) stored,
  significativo    boolean generated always as (severidade + frequencia + abrangencia >= 7 or req_legal or parte_interessada) stored,
  controles        text,                      -- como controlamos hoje
  requisito_id     uuid references public.iso_requisitos(id) on delete set null,
  responsavel      text,
  revisado_em      date,
  origem           text not null default 'manual',    -- manual · rascunho
  ativo            boolean not null default true,
  criado_por       text,
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz not null default now()
);
alter table public.gestao_laia drop constraint if exists gestao_laia_chk;
alter table public.gestao_laia add constraint gestao_laia_chk check (
  condicao in ('normal','anormal','emergencia') and incidencia in ('direta','indireta') and classe in ('adverso','benefico')
  and severidade between 1 and 3 and frequencia between 1 and 3 and abrangencia between 1 and 3);

-- rascunho inicial (só se a tabela estiver vazia) — revisar com a equipe antes da auditoria
insert into public.gestao_laia (atividade, tarefa, aspecto, impacto, condicao, incidencia, severidade, frequencia, abrangencia, req_legal, controles, origem, criado_por)
select v.* , 'rascunho', 'migração v99'
  from (values
  ('escritorio','Uso do escritório','Consumo de energia elétrica','Uso de recursos naturais','normal','direta',1,3,2,false,'Desligar equipamentos e ar-condicionado ao sair.'),
  ('escritorio','Uso do escritório','Consumo de água','Uso de recursos naturais','normal','direta',1,3,1,false,'Manutenção de torneiras e descargas.'),
  ('escritorio','Uso do escritório','Geração de resíduos comuns e recicláveis (papel, plástico)','Ocupação de aterro','normal','direta',1,3,1,true,'Coleta seletiva (lei municipal do Rio).'),
  ('escritorio','Troca de equipamentos','Geração de resíduos eletroeletrônicos, pilhas e baterias','Contaminação do solo e da água','anormal','direta',2,1,2,true,'Entrega em ponto de logística reversa.'),
  ('escritorio','Manutenção predial','Geração de lâmpadas queimadas','Contaminação por mercúrio (fluorescentes)','anormal','direta',2,1,2,true,'Armazenar inteiras e entregar à logística reversa.'),
  ('escritorio','Uso do escritório','Princípio de incêndio','Emissões atmosféricas e resíduos','emergencia','direta',3,1,2,true,'Extintores inspecionados; plano de emergência.'),
  ('oficina','Ajustes em equipamentos e ferramentas','Geração de sucata metálica e peças','Ocupação de aterro','normal','direta',1,2,1,false,'Separar sucata para reciclagem.'),
  ('oficina','Ajustes em equipamentos','Ruído','Incômodo à vizinhança','normal','direta',1,2,2,false,'Horário comercial; equipamentos em bom estado.'),
  ('oficina','Manutenção de máquinas e veículos (feita por terceiros)','Geração de óleo usado e embalagens contaminadas','Contaminação do solo e da água','normal','indireta',3,2,2,true,'Exigir da oficina terceirizada a destinação correta (rerrefino / MTR).'),
  ('areas_verdes','Plantio e jardinagem','Geração de resíduos verdes (folhas, galhos, grama)','Ocupação de aterro','normal','direta',1,3,1,true,'Compostagem no cliente ou destinação licenciada.'),
  ('areas_verdes','Adubação e controle de pragas do jardim','Uso de adubos e produtos químicos','Contaminação do solo e da água','normal','direta',2,2,1,true,'Seguir a ficha do produto (FDS); dosagem correta; embalagem vazia com logística reversa.'),
  ('areas_verdes','Plantio','Plantio de espécies nativas / melhoria da área verde','Melhoria da paisagem e da biodiversidade','normal','direta',1,2,1,false,'Priorizar espécies nativas.'),
  ('areas_verdes','Irrigação','Consumo de água','Uso de recursos naturais','normal','direta',1,3,1,false,'Irrigar no início ou fim do dia.'),
  ('capina','Roçada com roçadeira a combustão','Emissão de gases de combustão','Poluição do ar','normal','direta',1,3,1,false,'Manutenção da roçadeira em dia.'),
  ('capina','Roçada com roçadeira a combustão','Ruído','Incômodo à vizinhança e à fauna','normal','direta',1,3,2,false,'Horários permitidos; protetor auricular.'),
  ('capina','Abastecimento da roçadeira em campo','Derramamento de combustível','Contaminação do solo e da água','emergencia','direta',2,1,1,true,'Abastecer sobre bandeja; kit de emergência (serragem/manta); recolher o solo contaminado.'),
  ('capina','Roçada e capina manual','Geração de resíduos verdes','Ocupação de aterro','normal','direta',1,3,1,true,'Destinação combinada com o cliente.'),
  ('manejo_arboreo','Poda e supressão de árvores','Geração de resíduos lenhosos (troncos e galhos)','Ocupação de aterro','normal','direta',2,2,1,true,'Trituração / destinação licenciada; MTR quando exigido.'),
  ('manejo_arboreo','Poda e supressão de árvores','Supressão sem autorização ambiental','Perda de vegetação e multa','anormal','direta',3,1,2,true,'Conferir a autorização do órgão antes de iniciar.'),
  ('manejo_arboreo','Poda de árvores','Afugentamento ou morte de fauna (ninhos)','Perda de biodiversidade','anormal','direta',2,1,1,true,'Vistoria prévia de ninhos; suspender e comunicar se houver.'),
  ('manejo_arboreo','Uso de motosserra','Emissão de gases e ruído','Poluição do ar e incômodo à vizinhança','normal','direta',1,2,2,true,'Motosserra registrada (licença de porte e uso); manutenção em dia.'),
  ('obras','Obras e reformas','Geração de resíduos da construção civil (entulho)','Ocupação de aterro / descarte irregular','normal','direta',2,3,2,true,'Separar por classe (CONAMA 307); caçamba licenciada; MTR/CDF.'),
  ('obras','Obras e reformas','Geração de poeira','Poluição do ar','normal','direta',1,3,1,false,'Umedecer, proteger e isolar a área.'),
  ('obras','Obras e reformas','Ruído','Incômodo à vizinhança','normal','direta',1,3,2,false,'Horários permitidos pela prefeitura.'),
  ('obras','Pintura','Uso de tintas e solventes; embalagens contaminadas','Contaminação do solo e da água','normal','direta',2,2,1,true,'Não lavar ferramentas no ralo; embalagens como resíduo perigoso.'),
  ('residuos','Transporte e destinação de resíduos','Destinação por empresa não licenciada','Descarte irregular e responsabilidade solidária','anormal','indireta',3,1,2,true,'Conferir licença do transportador e do destinador; guardar MTR e CDF.')
  ) as v(atividade, tarefa, aspecto, impacto, condicao, incidencia, severidade, frequencia, abrangencia, req_legal, controles)
 where not exists (select 1 from public.gestao_laia);

-- 5. DOCUMENTOS DO AUDITOR (lista mestra ligada ao SharePoint) ----------------
create table if not exists public.gestao_documentos (
  id             uuid primary key default gen_random_uuid(),
  codigo         text,                       -- código do padrão de nomes (ex.: BVK-GES-MAN-…)
  titulo         text not null,
  tipo           text not null default 'outro',  -- politica, manual, procedimento, pop, plano, programa, registro, ata, licenca, certidao, laudo, formulario, pasta, outro
  clausulas      text[] not null default '{}',   -- ex.: {9001:7.5,14001:7.5}
  url            text,                       -- link do SharePoint (arquivo ou pasta)
  caminho        text,                       -- caminho legível (site › pasta › arquivo)
  revisao        text,                       -- ex.: R01
  data_documento date,
  validade       date,
  situacao       text not null default 'vigente', -- vigente, em_elaboracao, falta, obsoleto
  responsavel    text,
  observacoes    text,
  origem         text not null default 'manual',  -- manual · levantamento
  ativo          boolean not null default true,
  criado_por     text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
create unique index if not exists gestao_documentos_titulo_uk on public.gestao_documentos (lower(titulo));
alter table public.gestao_documentos drop constraint if exists gestao_documentos_sit_chk;
alter table public.gestao_documentos add constraint gestao_documentos_sit_chk
  check (situacao in ('vigente','em_elaboracao','falta','obsoleto'));

-- levantamento no SharePoint (03/dez/2026) + o que ainda falta
insert into public.gestao_documentos (codigo, titulo, tipo, clausulas, url, caminho, situacao, observacoes, origem, criado_por)
select v.codigo, v.titulo, v.tipo, v.clausulas::text[], v.url, v.caminho, v.situacao, v.obs, 'levantamento', 'migração v99'
  from (values
  ('BVK-GES-MAN-PADRAO_DE_ORGANIZACAO_E_NOMENCLATURA','Padrão de organização e nomenclatura','manual','{9001:7.5,14001:7.5}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/BVK-GES-MAN-PADRAO_DE_ORGANIZACAO_E_NOMENCLATURA_20261013.pdf',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS','vigente','Versão de 13/10/2026.'),
  ('BVK-GES-MAN-CODIGO_DE_ETICA','Código de ética','manual','{9001:5.1,9001:7.3}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/BVK-GES-MAN-CODIGO_DE_ETICA_R01.pdf',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS','vigente','Há R01 em PDF e R02 editável na mesma pasta, e outras versões em 01.2.7.1_POLITICAS INTERNAS: conferir qual é a vigente.'),
  ('BVK-GES-APR-ORGANOGRAMA_VERDE_BRASILIS','Organograma Verde Brasilis','registro','{9001:5.3,14001:5.3}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/BVK-GES-APR-ORGANOGRAMA_VERDE_BRASILIS.pptx',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS','vigente',null),
  ('VB-GES-CTL-PROCESSOS_VERDE_BRASILIS','Mapa de processos Verde Brasilis','registro','{9001:4.4,14001:4.4}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/VB-GES-CTL-PROCESSOS_VERDE_BRASILIS.xlsx',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS','vigente','Conferir se tem entradas, saídas, responsáveis e indicadores.'),
  (null,'POPs — procedimentos operacionais (pasta)','pasta','{9001:7.1.6,9001:8.1,9001:8.5,14001:8.1}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/00.1.1_POPS',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS › 00.1.1_POPS','vigente','Drywall, corte de parede, elétrica, ferramentas, marteleteiro, obra civil, pintura. Há cópias repetidas (pintura 2 a 5): deixar só a vigente.'),
  ('BVK-GES-MAN-POP_UNICO_EXECUCAO_OBRAS_ISO','POP único de execução de obras (ISO)','pop','{9001:8.1,9001:8.5,14001:8.1}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.1_PADROES%20E%20MANUAIS/00.1.1_POPS/BVK-GES-MAN-POP_UNICO_EXECUCAO_OBRAS_ISO.docx',
   'Grupo BVEK › 00_GESTAO › 00.1_PADROES E MANUAIS › 00.1.1_POPS','em_elaboracao','O PDF da mesma pasta tem só 5 KB: provavelmente vazio. Conferir e gerar o PDF de novo.'),
  ('BVK-ADM-ATA-INT-003-2026','Ata 003-2026 — alinhamento ISO 9001 (06/11/2026)','ata','{9001:5.1}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.5_REGISTROS/00.5.1_ATAS%20DE%20REUNIAO/00.5.1.2_REUNIOES%20INTERNAS/BVK-ADM-ATA-INT-003-2026%20ALINHAMENTO%20ISO%209001_20261106.pdf',
   'Grupo BVEK › 00_GESTAO › 00.5_REGISTROS › 00.5.1_ATAS DE REUNIAO','vigente',null),
  ('BVK-GES-CTL-REGISTRO DE CLIENTES E PROJETOS','Registro de clientes e projetos','registro','{9001:8.2,9001:7.5}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/00_GESTAO/00.5_REGISTROS/BVK-GES-CTL-REGISTRO%20DE%20CLIENTES%20E%20PROJETOS%20EDITAVEL.xlsx',
   'Grupo BVEK › 00_GESTAO › 00.5_REGISTROS','vigente',null),
  ('BVK-SST-PGR-PGR_2025_2026','PGR — Programa de gerenciamento de riscos 2025-2026','programa','{9001:7.1.4,14001:8.2}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/01.3.2_PROGRAMAS%20PGR%20PCMSO/BVK-SST-PGR-PGR_2025_2026.pdf',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › 01.3.2_PROGRAMAS PGR PCMSO','vigente','Conferir a data de validade e lançar no campo Validade.'),
  ('BVK-SST-PCM-PCMSO_2025_2026','PCMSO 2025-2026','programa','{9001:7.1.4}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/01.3.2_PROGRAMAS%20PGR%20PCMSO/BVK-SST-PCM-PCMSO_2025_2026.pdf',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › 01.3.2_PROGRAMAS PGR PCMSO','vigente','Conferir a data de validade e lançar no campo Validade.'),
  (null,'Laudos LTCAT, LTP e riscos psicossociais (pastas)','pasta','{9001:7.1.4}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/01.3.2_PROGRAMAS%20PGR%20PCMSO',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › 01.3.2_PROGRAMAS PGR PCMSO','vigente',null),
  (null,'Treinamentos de SST (pasta)','pasta','{9001:7.2,14001:7.2}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/01.3.3_TREINAMENTOS',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › 01.3.3_TREINAMENTOS','vigente','Os certificados emitidos pelo CRM também ficam em Documentos e certidões.'),
  (null,'Checklists de máquinas e equipamentos (pasta)','pasta','{9001:7.1.3}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/01.3.4_CHECKLISTS%20PREENCHIDOS',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › 01.3.4_CHECKLISTS PREENCHIDOS','vigente',null),
  ('BVK-SST-CER-LT2651_MEDICAO_RESISTENCIA_ATERRAMENTO','Medição de resistência de aterramento (23/12/2025)','laudo','{9001:7.1.3}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/BVK-SST-CER-LT2651_MEDICAO_RESISTENCIA_ATERRAMENTO_20251223.pdf',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST','vigente','Há uma cópia "_2" na mesma pasta.'),
  (null,'Registros de não conformidade e incidentes — RNC (pasta)','pasta','{9001:8.7,9001:10.2,14001:10.2}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.3_SST/RNC%20E%20INCIDENTES',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.3_SST › RNC E INCIDENTES','vigente','RNC 01 a 04 de 2025. Faltam análise de causa e verificação de eficácia no modelo?'),
  (null,'Políticas internas (pasta)','pasta','{9001:5.1,9001:7.3}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.2_RH/01.2.7_POLITICAS%20E%20COMUNICADOS/01.2.7.1_POLITICAS%20INTERNAS',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.2_RH › 01.2.7_POLITICAS E COMUNICADOS','vigente','Assédio moral e sexual, banco de horas, código de ética (várias versões).'),
  (null,'Certidões da empresa (pasta)','pasta','{14001:9.1.2}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/GRUPOBVEK9/Shared%20Documents/01_ADMINISTRATIVO/01.1_INSTITUCIONAL/CERTIDOES',
   'Grupo BVEK › 01_ADMINISTRATIVO › 01.1_INSTITUCIONAL › CERTIDOES','vigente','Validades controladas no CRM (Documentos e certidões) e na agenda da Gestão.'),
  (null,'PGRS — Plano de gerenciamento de resíduos sólidos','plano','{14001:6.1.2,14001:8.1}',
   'https://andrelessaverdebrasiliscom.sharepoint.com/sites/Engekat/Documentos%20Compartilhados/10.3_ADMINISTRATIVO/10.3.2_MODELOS/EXEMPLO_PGRS.docx',
   'Engekat › 10.3_ADMINISTRATIVO › 10.3.2_MODELOS','em_elaboracao','Só existe o modelo (EXEMPLO_PGRS). Fazer o da empresa e guardar na pasta definitiva.'),
  -- o que ainda falta (sem link)
  (null,'Escopo do sistema de gestão','manual','{9001:4.3,14001:4.3}',null,null,'falta','Pode ir num manual do sistema de gestão junto com a política.'),
  (null,'Análise de contexto e partes interessadas','registro','{9001:4.1,9001:4.2,14001:4.1,14001:4.2}',null,null,'falta',null),
  (null,'Política integrada da qualidade e do meio ambiente','politica','{9001:5.2,14001:5.2}',null,null,'falta','Assinada pela direção, divulgada aos funcionários e publicada no site.'),
  (null,'Matriz de riscos e oportunidades','registro','{9001:6.1,14001:6.1.1}',null,null,'falta',null),
  (null,'Objetivos e indicadores da qualidade e ambientais','registro','{9001:6.2,9001:9.1,14001:6.2,14001:9.1.1}',null,null,'falta',null),
  (null,'Matriz de competências por função','registro','{9001:7.2,14001:7.2}',null,null,'falta','Formação, treinamentos e experiência exigidos por cargo.'),
  (null,'Plano de comunicação','plano','{9001:7.4,14001:7.4}',null,null,'falta',null),
  (null,'Lista de instrumentos de medição e calibração','registro','{9001:7.1.5}',null,null,'falta','Ou justificativa de não aplicação.'),
  (null,'Avaliação de fornecedores e terceirizados','registro','{9001:8.4,14001:8.1}',null,null,'falta','Critérios + avaliação periódica (pode ficar no cadastro de Fornecedores do CRM).'),
  (null,'Plano de atendimento a emergências e registro de simulado','plano','{14001:8.2}',null,null,'falta',null),
  (null,'Pesquisa de satisfação de clientes','registro','{9001:9.1}',null,null,'falta',null),
  (null,'Programa e relatório de auditoria interna','registro','{9001:9.2,14001:9.2}',null,null,'falta',null),
  (null,'Ata de análise crítica pela direção','ata','{9001:9.3,14001:9.3}',null,null,'falta',null),
  (null,'Normas ABNT NBR ISO 9001 e 14001 compradas (cópia oficial)','outro','{9001:7.5,14001:7.5}',null,null,'falta','Comprar no site da ABNT e guardar o PDF numa pasta restrita do SharePoint; marcar em Normas técnicas.')
  ) as v(codigo, titulo, tipo, clausulas, url, caminho, situacao, obs)
on conflict do nothing;

-- 6. AGENDA CORPORATIVA (compromissos lançados à mão) -------------------------
create table if not exists public.gestao_agenda (
  id            uuid primary key default gen_random_uuid(),
  titulo        text not null,
  data          date not null,
  tipo          text not null default 'compromisso', -- auditoria_externa, auditoria_interna, analise_critica, simulado, treinamento, reuniao, compromisso
  descricao     text,
  responsavel   text,
  concluido     boolean not null default false,
  concluido_em  date,
  criado_por    text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists gestao_agenda_data_idx on public.gestao_agenda (data);

-- 7. PERMISSÕES ---------------------------------------------------------------
-- administrador: tudo · consultoria ISO: lê, cadastra e altera (não apaga)
do $$
declare t text;
begin
  foreach t in array array['gestao_clausulas','gestao_clausulas_avaliacoes','gestao_laia','gestao_documentos','gestao_agenda'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format('create policy bvek_ler on public.%I for select to authenticated using (public.bvek_pode(''{administrador,consultoria_iso}''::text[]))', t);
    execute format('create policy bvek_inserir on public.%I for insert to authenticated with check (public.bvek_pode(''{administrador,consultoria_iso}''::text[]))', t);
    execute format('create policy bvek_alterar on public.%I for update to authenticated using (public.bvek_pode(''{administrador,consultoria_iso}''::text[])) with check (public.bvek_pode(''{administrador,consultoria_iso}''::text[]))', t);
    execute format('create policy bvek_apagar on public.%I for delete to authenticated using (public.bvek_pode(''{administrador}''::text[]))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;

commit;

-- CONFERÊNCIA -----------------------------------------------------------------
select 'cláusulas ISO 9001' as item, count(*)::text as valor from public.gestao_clausulas where norma = '9001'
union all select 'cláusulas ISO 14001', count(*)::text from public.gestao_clausulas where norma = '14001'
union all select 'LAIA (linhas)', count(*)::text from public.gestao_laia
union all select 'LAIA significativos', count(*)::text from public.gestao_laia where significativo
union all select 'documentos do auditor', count(*)::text from public.gestao_documentos
union all select 'documentos que faltam', count(*)::text from public.gestao_documentos where situacao = 'falta'
union all select 'normas técnicas cadastradas', count(*)::text from public.iso_requisitos where tipo = 'norma_tecnica'
union all select 'requisitos com tema', count(*)::text from public.iso_requisitos where tema is not null
union all select 'obrigações com etiquetas', count(*)::text from public.iso_obrigacoes where tags <> '{}';
