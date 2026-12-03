-- =====================================================================
-- CRM Grupo BVEK — migração v101 — Sistema de Gestão: o funcionamento da
-- Greenlegis (demonstração de 03/dez/2026, não contratada) trazido para o
-- nosso sistema. Decisões do André (03/dez/2026):
--   • planilha de requisitos por obrigação (uma linha por requisito, com as
--     leis e NBRs que pedem a mesma coisa agrupadas);
--   • diagnóstico "vivo" da empresa: perguntas sim/não que puxam ou tiram
--     obrigações (resolve as atividades do CNPJ que a empresa não exerce);
--   • ocorrências / não conformidades; riscos e oportunidades; mudanças;
--   • indicadores e planos de ação completos (tipo, custo, área, subtarefas,
--     justificativa de adiamento);
--   • áreas da empresa (lista inicial aprovada, editável);
--   • validação do gestor (aprovar / mandar refazer) só por administradores.
--
--  1. gestao_areas ............ áreas da empresa
--  2. gestao_diagnostico ...... perguntas do diagnóstico (sim / não / pendente)
--  3. iso_obrigacoes .......... condições do diagnóstico, área, sugestão de
--                               evidência, orientação, leis relacionadas,
--                               validação do gestor, "lei alterada"
--  4. diagnóstico → obrigações  (gatilho: "não" em tudo que puxa a obrigação
--                               = não se aplica, com registro no histórico)
--  5. lei alterada ............ nova versão da lei marca as obrigações para
--                               reavaliar; nova avaliação tira a marca e pede
--                               nova validação do gestor
--  6. gestao_ocorrencias ...... desvios e não conformidades
--  7. gestao_riscos ........... riscos e oportunidades (ISO 6.1)
--  8. gestao_mudancas ......... gestão de mudanças (ISO 6.3)
--  9. atividades (tarefas) .... planos de ação: tipo, custo, área, plano pai,
--                               ligação com ocorrência / risco / mudança / LAIA,
--                               histórico de adiamentos
-- 10. gestao_laia e gestao_documentos: área, processo, vários requisitos,
--                               documentos ligados às obrigações e protocolo
--                               de renovação
-- Permissões: administrador faz tudo; consultoria ISO lê, cadastra e altera
-- (não apaga, não faz a validação do gestor).
-- Pode rodar mais de uma vez. Não apaga dados. Precisa da v99 rodada antes (a v100 não teve migração).
-- =====================================================================
begin;

-- 1. ÁREAS DA EMPRESA ---------------------------------------------------------
create table if not exists public.gestao_areas (
  id         uuid primary key default gen_random_uuid(),
  nome       text not null,
  ordem      integer not null default 0,
  ativo      boolean not null default true,
  criado_em  timestamptz not null default now()
);
create unique index if not exists gestao_areas_nome_uk on public.gestao_areas (lower(nome));
insert into public.gestao_areas (nome, ordem) values
  ('Diretoria',10),('Administrativo / RH',20),('Segurança do trabalho',30),('Comercial',40),('Obras',50),
  ('Áreas verdes',60),('Oficina',70),('Financeiro',80),('Qualidade e meio ambiente',90)
on conflict do nothing;

-- 2. DIAGNÓSTICO DA EMPRESA ---------------------------------------------------
create table if not exists public.gestao_diagnostico (
  id             uuid primary key default gen_random_uuid(),
  chave          text not null,                     -- ex.: estr:refeitorio · ativ:obras
  grupo          text not null,
  pergunta       text not null,
  saiba_mais     text,
  resposta       text not null default 'pendente',  -- pendente · sim · nao
  justificativa  text,                              -- por que não (sai na declaração para o auditor)
  respondido_por text,
  respondido_em  timestamptz,
  ordem          integer not null default 0,
  ativo          boolean not null default true,
  criado_em      timestamptz not null default now()
);
create unique index if not exists gestao_diagnostico_chave_uk on public.gestao_diagnostico (chave);
alter table public.gestao_diagnostico drop constraint if exists gestao_diagnostico_resp_chk;
alter table public.gestao_diagnostico add constraint gestao_diagnostico_resp_chk check (resposta in ('pendente','sim','nao'));

-- perguntas iniciais. Já respondidas só as que o André informou; o resto fica pendente.
insert into public.gestao_diagnostico (chave, grupo, ordem, pergunta, saiba_mais, resposta, justificativa, respondido_por, respondido_em)
select v.chave, v.grupo, v.ordem, v.pergunta, v.saiba, v.resp, v.just, case when v.resp <> 'pendente' then 'André (informado em dez/2026)' end, case when v.resp <> 'pendente' then now() end
  from (values
  -- atividades (as mesmas das obrigações)
  ('ativ:escritorio','Atividades exercidas',10,'Escritório administrativo','Atendimento, propostas, gestão de pessoas e documentos.','sim',null),
  ('ativ:oficina','Atividades exercidas',20,'Oficina de apoio','Pequenos ajustes em equipamentos e ferramentas.','sim',null),
  ('ativ:obras','Atividades exercidas',30,'Obras e manutenção predial','Obras, reformas e manutenção predial nos clientes.','sim',null),
  ('ativ:areas_verdes','Atividades exercidas',40,'Paisagismo e áreas verdes','Implantação e manutenção de áreas verdes, plantio, jardinagem, irrigação.','sim',null),
  ('ativ:manejo_arboreo','Atividades exercidas',50,'Poda, supressão e transplante de árvores','Inclui medida compensatória e legalização.','sim',null),
  ('ativ:capina','Atividades exercidas',60,'Roçada e capina manual e mecânica','Roçadeira, enxada. Não inclui capina química.','sim',null),
  ('ativ:residuos','Atividades exercidas',70,'Gestão dos resíduos gerados','Separação, armazenamento, transporte e destinação.','sim',null),
  -- atividades do contrato social que a empresa não exerce hoje
  ('ativ:capina_quimica','Atividades do contrato social não exercidas',110,'Capina química (uso de herbicidas)','Está no contrato social, mas a empresa não realiza.','nao','A empresa não realiza capina química; só roçada e capina manual e mecânica (decisão registrada em dez/2026).'),
  ('ativ:limpeza_conservacao','Atividades do contrato social não exercidas',120,'Limpeza e conservação','Divisão existente no CNPJ.','nao','Divisão de limpeza e conservação parada no momento (sem contratos ativos).'),
  ('ativ:limpeza_cisterna','Atividades do contrato social não exercidas',130,'Limpeza de cisternas e reservatórios para clientes',null,'nao','A empresa não presta serviço de limpeza de cisternas.'),
  ('ativ:controle_pragas','Atividades do contrato social não exercidas',140,'Controle de pragas (dedetização)',null,'nao','A empresa não atua com controle de pragas.'),
  ('ativ:producao_mudas','Atividades do contrato social não exercidas',150,'Produção ou comércio de sementes e mudas',null,'nao','A empresa não é produtora rural nem comercializa sementes e mudas (RENASEM não se aplica).'),
  -- localização da sede
  ('loc:zona_urbana','Localização da sede',210,'A sede fica em zona urbana?',null,'pendente',null),
  ('loc:zona_costeira','Localização da sede',220,'A sede fica em zona costeira?','Faixa de terra e mar sujeita a regras próprias de uso.','pendente',null),
  ('loc:area_protegida','Localização da sede',230,'Algum serviço é feito em área protegida (APA, APP, unidade de conservação)?','Ex.: contratos em áreas de proteção ambiental.','pendente',null),
  -- equipe
  ('equipe:mais_20','Equipe e profissionais',310,'A empresa tem mais de 20 empregados?','Muda regras de CIPA e outras.','pendente',null),
  ('equipe:mais_50','Equipe e profissionais',320,'A empresa tem mais de 50 empregados?',null,'pendente',null),
  ('equipe:tecnico_sst','Equipe e profissionais',330,'Tem técnico de segurança do trabalho?',null,'sim',null),
  ('equipe:intermitentes','Equipe e profissionais',340,'Tem empregados com contrato intermitente?',null,'sim',null),
  ('equipe:estagiarios','Equipe e profissionais',350,'Tem estagiários?',null,'pendente',null),
  ('equipe:aprendizes','Equipe e profissionais',360,'Tem menores aprendizes?','Cota de aprendizagem.','pendente',null),
  ('equipe:motoristas','Equipe e profissionais',370,'Empregados dirigem veículos da empresa?',null,'pendente',null),
  ('equipe:motociclistas','Equipe e profissionais',380,'Empregados usam motocicleta no trabalho?',null,'pendente',null),
  -- riscos das atividades
  ('risco:altura','Riscos das atividades',410,'Há trabalho em altura (acima de 2 m)?','NR-35.','pendente',null),
  ('risco:eletricidade','Riscos das atividades',420,'Há serviços em instalações elétricas?','NR-10.','pendente',null),
  ('risco:confinado','Riscos das atividades',430,'Há trabalho em espaço confinado?','NR-33.','pendente',null),
  ('risco:maquinas','Riscos das atividades',440,'Usam máquinas e equipamentos com risco (roçadeira, motosserra, betoneira, serra)?','NR-12.','pendente',null),
  ('risco:quimicos','Riscos das atividades',450,'Usam produtos químicos (tintas, solventes, adubos, combustíveis)?','FDS e rotulagem.','pendente',null),
  -- estruturas da sede
  ('estr:refeitorio','Estruturas da sede',510,'Há refeitório ou local para refeições?','NR-24: condições de conforto e higiene para as refeições.','pendente',null),
  ('estr:manipulacao_alimentos','Estruturas da sede',520,'A empresa fornece ou prepara alimentos?','Vigilância sanitária.','pendente',null),
  ('estr:vestiario','Estruturas da sede',530,'Há vestiário?',null,'pendente',null),
  ('estr:chuveiro','Estruturas da sede',540,'O vestiário tem chuveiro?',null,'pendente',null),
  ('estr:oficina_veiculos','Estruturas da sede',550,'Há oficina de veículos (troca de óleo, lavagem)?',null,'pendente',null),
  ('estr:combustivel','Estruturas da sede',560,'Armazena combustível na sede?','Gasolina para roçadeiras, diesel, etc.','pendente',null),
  ('estr:caixa_dagua','Estruturas da sede',570,'Há caixa d''água ou reservatório na sede?','Limpeza semestral obrigatória no Rio.','pendente',null),
  ('estr:ar_central','Estruturas da sede',580,'Há ar-condicionado central de uso coletivo?','PMOC (Lei 13.589/2018).','nao','O escritório é de uso particular; não há sistema central de uso coletivo (PMOC não se aplica).'),
  ('estr:gerador','Estruturas da sede',590,'Há gerador de energia?',null,'pendente',null),
  ('estr:frota','Estruturas da sede',600,'A empresa tem veículos próprios (frota)?',null,'pendente',null),
  -- resíduos
  ('res:perigosos','Resíduos',710,'Gera resíduos perigosos (óleo, estopa suja, embalagem de produto químico, lâmpada)?',null,'pendente',null),
  ('res:rcc','Resíduos',720,'Gera resíduos da construção civil (entulho)?','CONAMA 307.','pendente',null),
  ('res:verdes','Resíduos',730,'Gera resíduos verdes (galhos, folhas, troncos)?',null,'pendente',null),
  ('res:eletronicos','Resíduos',740,'Descarta eletrônicos, pilhas e baterias?','Logística reversa.','pendente',null),
  ('res:grande_gerador','Resíduos',750,'É grande gerador de resíduos (mais de 120 litros por dia no Rio)?',null,'pendente',null)
  ) as v(chave, grupo, ordem, pergunta, saiba, resp, just)
on conflict (chave) do nothing;

-- 3. CAMPOS NOVOS NAS OBRIGAÇÕES ----------------------------------------------
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'iso_obrigacoes' and column_name = 'condicoes') then
    alter table public.iso_obrigacoes add column condicoes text[] not null default '{}';
    -- ligação inicial pelo texto (só na primeira vez; corrija na tela)
    update public.iso_obrigacoes o set condicoes = array_remove(array[
        case when o.obrigacao ~* 'refeit|refeiç' then 'estr:refeitorio' end,
        case when o.obrigacao ~* 'vestiári|vestiari' then 'estr:vestiario' end,
        case when o.obrigacao ~* 'chuveiro' then 'estr:chuveiro' end,
        case when o.obrigacao ~* 'caixa d|reservatório|reservatorio' then 'estr:caixa_dagua' end,
        case when o.obrigacao ~* 'PMOC|climatiza' then 'estr:ar_central' end,
        case when o.obrigacao ~* 'motosserra' then 'risco:maquinas' end,
        case when o.obrigacao ~* 'altura' then 'risco:altura' end,
        case when o.obrigacao ~* 'espaço confinado|espaco confinado' then 'risco:confinado' end,
        case when o.obrigacao ~* 'eletricidade|instalações elétricas|instalacoes eletricas' then 'risco:eletricidade' end,
        case when o.obrigacao ~* 'agrotóx|agrotox|herbicid|capina química|capina quimica' then 'ativ:capina_quimica' end,
        case when o.obrigacao ~* 'pragas|dedetiz' then 'ativ:controle_pragas' end,
        case when o.obrigacao ~* 'RENASEM|sementes e mudas' then 'ativ:producao_mudas' end,
        case when o.obrigacao ~* 'grande gerador' then 'res:grande_gerador' end,
        null], null)
      from public.iso_requisitos r
     where r.id = o.requisito_id;
  end if;
end $$;
alter table public.iso_obrigacoes add column if not exists area_id             uuid references public.gestao_areas(id) on delete set null;
alter table public.iso_obrigacoes add column if not exists evidencia_sugerida  text;   -- o que o auditor quer ver
alter table public.iso_obrigacoes add column if not exists orientacao          text;   -- passo a passo para cumprir
alter table public.iso_obrigacoes add column if not exists normas_relacionadas uuid[] not null default '{}';  -- outras leis/NBRs que pedem o mesmo
alter table public.iso_obrigacoes add column if not exists na_diagnostico      boolean not null default false; -- "não se aplica" vindo do diagnóstico
alter table public.iso_obrigacoes add column if not exists alterada_lei        boolean not null default false; -- a lei mudou: reavaliar
alter table public.iso_obrigacoes add column if not exists conferencia         text;   -- validação do gestor: pendente · ok · refazer
alter table public.iso_obrigacoes add column if not exists conferencia_por     text;
alter table public.iso_obrigacoes add column if not exists conferencia_em      timestamptz;
alter table public.iso_obrigacoes add column if not exists conferencia_obs     text;
alter table public.iso_obrigacoes drop constraint if exists iso_obrigacoes_conf_chk;
alter table public.iso_obrigacoes add constraint iso_obrigacoes_conf_chk check (conferencia is null or conferencia in ('pendente','ok','refazer'));

-- a validação do gestor só pode ser feita por administrador
create or replace function public.bvek_iso_conferencia_gestor() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.conferencia is distinct from old.conferencia and new.conferencia in ('ok','refazer')
     and not public.bvek_pode('{administrador}'::text[]) then
    raise exception 'Só o administrador faz a validação do gestor.';
  end if;
  if new.conferencia is distinct from old.conferencia and new.conferencia in ('ok','refazer') then
    new.conferencia_em := now();
    new.conferencia_por := coalesce(new.conferencia_por, (select nullif(nome,'') from public.perfis where id = auth.uid()), auth.jwt() ->> 'email');
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_conferencia_gestor on public.iso_obrigacoes;
create trigger bvek_iso_conferencia_gestor before update on public.iso_obrigacoes
  for each row execute function public.bvek_iso_conferencia_gestor();

-- 4. DIAGNÓSTICO → OBRIGAÇÕES -------------------------------------------------
alter table public.iso_avaliacoes drop constraint if exists iso_avaliacoes_origem_chk;
alter table public.iso_avaliacoes add constraint iso_avaliacoes_origem_chk check (origem in ('manual','tarefa','migracao','diagnostico'));

-- regra (diagnóstico → obrigação):
--  • atividades da obrigação (vale se a empresa exerce QUALQUER uma): todas com "não" → não se aplica
--  • condições da obrigação (estruturas, equipe, riscos…; TODAS precisam valer): alguma com "não" → não se aplica
--  • deixou de ter motivo e estava "não se aplica" pelo diagnóstico → volta para "a avaliar"
--  • pergunta pendente nunca tira nem devolve nada
create or replace function public.bvek_gestao_aplicar_diagnostico() returns integer
language plpgsql security definer set search_path = public as $$
declare o record; v_ativ text[]; v_cond text[]; v_nao_ativ int; v_na boolean; v_n int := 0; v_txt text;
begin
  for o in select ob.* from public.iso_obrigacoes ob where ob.ativo loop
    v_ativ := coalesce((select array_agg(distinct 'ativ:' || a) from unnest(coalesce(o.atividades,'{}'::text[])) a), '{}');
    v_cond := coalesce(o.condicoes, '{}');
    if coalesce(array_length(v_ativ, 1), 0) = 0 and coalesce(array_length(v_cond, 1), 0) = 0 then continue; end if;
    v_na := false;
    if coalesce(array_length(v_ativ, 1), 0) > 0 then
      select count(*) into v_nao_ativ from public.gestao_diagnostico d where d.ativo and d.resposta = 'nao' and d.chave = any(v_ativ);
      if v_nao_ativ = array_length(v_ativ, 1) then v_na := true; end if;
    end if;
    if exists (select 1 from public.gestao_diagnostico d where d.ativo and d.resposta = 'nao' and d.chave = any(v_cond)) then v_na := true; end if;
    if v_na and o.situacao <> 'nao_aplicavel' then
      select string_agg(d.pergunta || ': não' || coalesce(' (' || d.justificativa || ')', ''), '; ') into v_txt
        from public.gestao_diagnostico d where d.ativo and d.resposta = 'nao' and (d.chave = any(v_cond) or d.chave = any(v_ativ));
      update public.iso_obrigacoes set na_diagnostico = true where id = o.id;
      insert into public.iso_avaliacoes (obrigacao_id, requisito_id, tipo, situacao, observacao, avaliado_por, origem)
        values (o.id, o.requisito_id, 'avaliacao', 'nao_aplicavel', 'Diagnóstico da empresa — ' || coalesce(v_txt, ''), 'Diagnóstico', 'diagnostico');
      v_n := v_n + 1;
    elsif not v_na and o.na_diagnostico and o.situacao = 'nao_aplicavel' then
      update public.iso_obrigacoes set na_diagnostico = false where id = o.id;
      insert into public.iso_avaliacoes (obrigacao_id, requisito_id, tipo, situacao, observacao, avaliado_por, origem)
        values (o.id, o.requisito_id, 'avaliacao', 'avaliar', 'O diagnóstico da empresa mudou: a obrigação volta a se aplicar e precisa ser avaliada.', 'Diagnóstico', 'diagnostico');
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;
grant execute on function public.bvek_gestao_aplicar_diagnostico() to authenticated;

create or replace function public.bvek_gestao_diagnostico_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform public.bvek_gestao_aplicar_diagnostico(); return null; end $$;
drop trigger if exists bvek_gestao_diagnostico_mudou on public.gestao_diagnostico;
create trigger bvek_gestao_diagnostico_mudou after insert or update on public.gestao_diagnostico
  for each statement execute function public.bvek_gestao_diagnostico_mudou();

-- 5. LEI ALTERADA E NOVA AVALIAÇÃO --------------------------------------------
create or replace function public.bvek_iso_versao_nova() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.versao > 1 then
    update public.iso_obrigacoes set alterada_lei = true, atualizado_em = now()
     where requisito_id = new.requisito_id and ativo and situacao <> 'nao_aplicavel';
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_versao_nova on public.iso_requisitos_versoes;
create trigger bvek_iso_versao_nova after insert on public.iso_requisitos_versoes
  for each row execute function public.bvek_iso_versao_nova();

create or replace function public.bvek_iso_avaliacao_gestao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'avaliacao' and new.origem <> 'diagnostico' then
    update public.iso_obrigacoes
       set alterada_lei = false,
           conferencia = case when public.bvek_pode('{administrador}'::text[]) then conferencia else 'pendente' end
     where id = new.obrigacao_id;
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_avaliacao_gestao on public.iso_avaliacoes;
create trigger bvek_iso_avaliacao_gestao after insert on public.iso_avaliacoes
  for each row execute function public.bvek_iso_avaliacao_gestao();

-- 6. OCORRÊNCIAS / NÃO CONFORMIDADES ------------------------------------------
create table if not exists public.gestao_ocorrencias (
  id                 uuid primary key default gen_random_uuid(),
  numero             integer generated by default as identity,
  titulo             text not null,
  descricao          text,
  data               date not null default ((now() at time zone 'America/Sao_Paulo')::date),
  tipo               text not null default 'nao_conformidade', -- nao_conformidade · observacao · melhoria · acidente · incidente · reclamacao
  origem             text not null default 'outro',            -- fiscalizacao · auditoria_interna · auditoria_externa · cliente · acidente · caminhada_cipa · inspecao · reclamacao · outro
  norma              text,                                     -- 9001 · 14001 · ambas
  area_id            uuid references public.gestao_areas(id) on delete set null,
  local              text,
  contrato_id        uuid references public.projetos(id) on delete set null,
  requisito_id       uuid references public.iso_requisitos(id) on delete set null,
  obrigacao_id       uuid references public.iso_obrigacoes(id) on delete set null,
  clausula           text,                                     -- ex.: 9001:8.7
  procede            boolean not null default true,            -- aplicabilidade: segue ou não com o tratamento
  procede_obs        text,
  acao_imediata      text,
  acao_imediata_resp text,
  acao_imediata_em   date,
  analise_metodo     text,                                     -- porques · ishikawa · arvore
  analise            jsonb not null default '{}'::jsonb,
  causa_raiz         text,
  eficacia           text not null default 'pendente',         -- pendente · eficaz · nao_eficaz
  eficacia_obs       text,
  eficacia_em        date,
  situacao           text not null default 'aberta',           -- aberta · em_tratamento · verificar_eficacia · encerrada · cancelada
  responsavel        text,
  encerrada_em       date,
  criado_por         text,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);
alter table public.gestao_ocorrencias drop constraint if exists gestao_ocorrencias_chk;
alter table public.gestao_ocorrencias add constraint gestao_ocorrencias_chk check (
  tipo in ('nao_conformidade','observacao','melhoria','acidente','incidente','reclamacao')
  and origem in ('fiscalizacao','auditoria_interna','auditoria_externa','cliente','acidente','caminhada_cipa','inspecao','reclamacao','outro')
  and eficacia in ('pendente','eficaz','nao_eficaz')
  and situacao in ('aberta','em_tratamento','verificar_eficacia','encerrada','cancelada')
  and (analise_metodo is null or analise_metodo in ('porques','ishikawa','arvore')));

-- 7. RISCOS E OPORTUNIDADES ---------------------------------------------------
create table if not exists public.gestao_riscos (
  id            uuid primary key default gen_random_uuid(),
  tipo          text not null default 'risco',      -- risco · oportunidade
  norma         text not null default 'ambas',      -- 9001 · 14001 · ambas
  area_id       uuid references public.gestao_areas(id) on delete set null,
  processo      text,
  descricao     text not null,
  causa         text,
  consequencia  text,
  probabilidade integer not null default 1,         -- 1 baixa · 2 média · 3 alta
  impacto       integer not null default 1,         -- 1 baixo · 2 médio · 3 alto
  nivel         integer generated always as (probabilidade * impacto) stored,
  tratamento    text,                               -- mitigar · eliminar · transferir · aceitar · aproveitar
  acoes         text,
  responsavel   text,
  revisar_em    date,
  situacao      text not null default 'aberto',     -- aberto · em_tratamento · monitorando · encerrado
  ativo         boolean not null default true,
  criado_por    text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
alter table public.gestao_riscos drop constraint if exists gestao_riscos_chk;
alter table public.gestao_riscos add constraint gestao_riscos_chk check (
  tipo in ('risco','oportunidade') and norma in ('9001','14001','ambas')
  and probabilidade between 1 and 3 and impacto between 1 and 3
  and (tratamento is null or tratamento in ('mitigar','eliminar','transferir','aceitar','aproveitar'))
  and situacao in ('aberto','em_tratamento','monitorando','encerrado'));

-- 8. MUDANÇAS -------------------------------------------------------------------
create table if not exists public.gestao_mudancas (
  id            uuid primary key default gen_random_uuid(),
  titulo        text not null,
  tipo          text not null default 'outro',      -- processo · equipamento · estrutura_organizacional · pessoal · servico · instalacao · legislacao · outro
  descricao     text,
  motivo        text,
  inicio        date,
  fim           date,
  riscos        text,                               -- o que pode dar errado e como controlar
  recursos      text,
  responsavel   text,
  area_id       uuid references public.gestao_areas(id) on delete set null,
  situacao      text not null default 'planejada',  -- planejada · em_andamento · concluida · cancelada
  resultado     text,                               -- avaliação depois da mudança
  criado_por    text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
alter table public.gestao_mudancas drop constraint if exists gestao_mudancas_chk;
alter table public.gestao_mudancas add constraint gestao_mudancas_chk check (
  tipo in ('processo','equipamento','estrutura_organizacional','pessoal','servico','instalacao','legislacao','outro')
  and situacao in ('planejada','em_andamento','concluida','cancelada'));

-- 9. PLANOS DE AÇÃO (tarefas) ---------------------------------------------------
alter table public.atividades add column if not exists plano_tipo     text;     -- corretiva · preventiva · melhoria · risco_oportunidade · mudanca
alter table public.atividades add column if not exists custo          numeric(14,2);
alter table public.atividades add column if not exists area_id        uuid references public.gestao_areas(id) on delete set null;
alter table public.atividades add column if not exists plano_pai_id   uuid references public.atividades(id) on delete cascade;
alter table public.atividades add column if not exists ocorrencia_id  uuid references public.gestao_ocorrencias(id) on delete set null;
alter table public.atividades add column if not exists risco_id       uuid references public.gestao_riscos(id) on delete set null;
alter table public.atividades add column if not exists mudanca_id     uuid references public.gestao_mudancas(id) on delete set null;
alter table public.atividades add column if not exists laia_id        uuid references public.gestao_laia(id) on delete set null;
alter table public.atividades add column if not exists adiamentos     jsonb not null default '[]'::jsonb;  -- [{de, para, motivo, por, em}]
alter table public.atividades drop constraint if exists atividades_plano_tipo_chk;
alter table public.atividades add constraint atividades_plano_tipo_chk
  check (plano_tipo is null or plano_tipo in ('corretiva','preventiva','melhoria','risco_oportunidade','mudanca'));
create index if not exists atividades_plano_pai_idx on public.atividades (plano_pai_id) where plano_pai_id is not null;

-- 10. LAIA E DOCUMENTOS -----------------------------------------------------------
alter table public.gestao_laia add column if not exists area_id    uuid references public.gestao_areas(id) on delete set null;
alter table public.gestao_laia add column if not exists processo   text;
alter table public.gestao_laia add column if not exists requisitos uuid[] not null default '{}';
update public.gestao_laia set requisitos = array[requisito_id] where requisito_id is not null and requisitos = '{}';

alter table public.gestao_documentos add column if not exists obrigacoes     uuid[] not null default '{}';  -- requisitos que o documento comprova
alter table public.gestao_documentos add column if not exists numero         text;
alter table public.gestao_documentos add column if not exists acompanhantes  text;
alter table public.gestao_documentos add column if not exists protocolo_dias integer;  -- renovar X dias antes do vencimento
alter table public.gestao_documentos add column if not exists protocolo_em   date;     -- protocolo de renovação feito em
alter table public.gestao_documentos add column if not exists protocolo_num  text;
alter table public.gestao_documentos add column if not exists protocolo_obs  text;     -- contatos no órgão, custo, andamento

-- 11. PERMISSÕES ------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['gestao_areas','gestao_diagnostico','gestao_ocorrencias','gestao_riscos','gestao_mudancas'] loop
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

-- aplica o diagnóstico já respondido (atividades não exercidas, PMOC)
select public.bvek_gestao_aplicar_diagnostico();

commit;

-- CONFERÊNCIA -----------------------------------------------------------------
select 'áreas da empresa' as item, count(*)::text as valor from public.gestao_areas
union all select 'perguntas do diagnóstico', count(*)::text from public.gestao_diagnostico
union all select 'perguntas já respondidas', count(*)::text from public.gestao_diagnostico where resposta <> 'pendente'
union all select 'obrigações ligadas ao diagnóstico (atividades ou condições)', count(*)::text from public.iso_obrigacoes where condicoes <> '{}' or coalesce(atividades,'{}') <> '{}'
union all select 'obrigações "não se aplica" pelo diagnóstico', count(*)::text from public.iso_obrigacoes where na_diagnostico
union all select 'tabelas de ocorrências, riscos e mudanças', (select count(*)::text from information_schema.tables where table_schema='public' and table_name in ('gestao_ocorrencias','gestao_riscos','gestao_mudancas')) || ' de 3'
union all select 'campos novos dos planos de ação', (select count(*)::text from information_schema.columns where table_schema='public' and table_name='atividades' and column_name in ('plano_tipo','custo','area_id','plano_pai_id','adiamentos')) || ' de 5';
