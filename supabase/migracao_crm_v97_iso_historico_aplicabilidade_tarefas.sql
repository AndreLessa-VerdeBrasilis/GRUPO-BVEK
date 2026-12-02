-- =====================================================================
-- CRM Grupo BVEK — migração v97 — Normas ISO: histórico de avaliações,
-- classificação da aplicabilidade e obrigações ligadas às Tarefas
-- Pedido do André (02/dez/2026), a partir das propostas de consultoria
-- recebidas (não contratadas — só as boas ideias trazidas para o CRM):
--
--  1. Histórico de avaliações: cada avaliação de atendimento de uma
--     obrigação fica registrada (data, situação, evidência, observação,
--     quem avaliou) na tabela nova iso_avaliacoes. O auditor vê a
--     sequência, não só a última data. As avaliações já gravadas entram
--     como primeiro registro do histórico.
--  2. Aplicabilidade da obrigação: direta (a lei obriga a própria empresa),
--     indireta (a obrigação é de terceiro — fornecedor, destinador,
--     fabricante — e a empresa controla/exige) ou informativa (referência,
--     sem obrigação; não conta na situação nem nas pendências).
--  3. Obrigações periódicas: "repetir a cada N meses". O CRM calcula o
--     próximo vencimento e mantém UMA tarefa aberta na aba Tarefas para
--     cada obrigação periódica já avaliada (atendida, em parte ou não
--     atendida). Concluir a tarefa registra a execução no histórico e cria
--     a próxima tarefa sozinho — vale para qualquer perfil que conclua.
--  4. Planos de ação: tarefas ligadas à obrigação ou à lei (atividades.
--     iso_tipo 'acao'; 'avaliacao' para avaliar/validar). O CRM sugere as
--     tarefas em Gestão → Normas ISO. Concluir um plano de ação registra no
--     histórico e a obrigação fica sugerida para reavaliação.
--  5. Decisões do André: não se aplicam (com justificativa, sem apagar)
--     - controle de pragas (Lei Municipal Rio 1.353/1988 e Decreto
--       8.738/1989, Lei Estadual RJ 7.806/2017, RDC ANVISA 622/2022);
--     - PMOC e qualidade do ar (Lei 13.589/2018, Portaria MS 3.523/1998,
--       ABNT NBR 17037): o escritório é de uso particular;
--     - RENASEM (Lei 10.711/2003): a empresa não é produtora rural.
--
-- Pode rodar mais de uma vez. Não apaga dados. Precisa das migrações v79,
-- v95 e v96 rodadas antes.
-- =====================================================================
begin;

-- 1. COLUNAS NOVAS NAS OBRIGAÇÕES (com a classificação e a periodicidade iniciais)
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'iso_obrigacoes' and column_name = 'aplicabilidade') then
    alter table public.iso_obrigacoes add column aplicabilidade text not null default 'direta';
    -- classificação inicial (só na primeira vez; depois vale o que for ajustado no CRM)
    update public.iso_obrigacoes o set aplicabilidade = 'informativa'
      from public.iso_requisitos r
     where r.id = o.requisito_id and r.titulo ilike 'Resolução CONAMA 275/2001%';
    update public.iso_obrigacoes o set aplicabilidade = 'indireta'
      from public.iso_requisitos r
     where r.id = o.requisito_id and r.titulo ilike 'Acordo setorial de lâmpadas%';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'iso_obrigacoes' and column_name = 'periodicidade_meses') then
    alter table public.iso_obrigacoes add column periodicidade_meses integer;
    -- periodicidade inicial tirada da frequência escrita (só na primeira vez)
    update public.iso_obrigacoes set periodicidade_meses = case
        when frequencia ~* 'mensal'    then 1
        when frequencia ~* 'semestral' then 6
        when frequencia ~* '2 anos'    then 24
        when frequencia ~* 'anual'     then 12 end
     where frequencia ~* '(mensal|semestral|2 anos|anual)';
  end if;
end $$;
alter table public.iso_obrigacoes add column if not exists proximo_vencimento date;
alter table public.iso_obrigacoes drop constraint if exists iso_obrigacoes_aplicabilidade_chk;
alter table public.iso_obrigacoes add constraint iso_obrigacoes_aplicabilidade_chk check (aplicabilidade in ('direta','indireta','informativa'));
alter table public.iso_obrigacoes drop constraint if exists iso_obrigacoes_periodicidade_chk;
alter table public.iso_obrigacoes add constraint iso_obrigacoes_periodicidade_chk check (periodicidade_meses is null or periodicidade_meses between 1 and 120);

-- 2. TAREFAS LIGADAS ÀS NORMAS ISO
alter table public.atividades add column if not exists iso_obrigacao_id uuid references public.iso_obrigacoes(id) on delete set null;
alter table public.atividades add column if not exists iso_requisito_id uuid references public.iso_requisitos(id) on delete set null;
alter table public.atividades add column if not exists iso_tipo text;
alter table public.atividades drop constraint if exists atividades_iso_tipo_chk;
alter table public.atividades add constraint atividades_iso_tipo_chk check (iso_tipo is null or iso_tipo in ('periodica','acao','avaliacao'));
create index if not exists atividades_iso_obrig_idx on public.atividades (iso_obrigacao_id) where iso_obrigacao_id is not null;
create index if not exists atividades_iso_req_idx on public.atividades (iso_requisito_id) where iso_requisito_id is not null;

-- 3. HISTÓRICO DE AVALIAÇÕES
create table if not exists public.iso_avaliacoes (
  id            uuid primary key default gen_random_uuid(),
  obrigacao_id  uuid not null references public.iso_obrigacoes(id) on delete cascade,
  requisito_id  uuid references public.iso_requisitos(id) on delete cascade,
  data          date not null default ((now() at time zone 'America/Sao_Paulo')::date),
  tipo          text not null default 'avaliacao',   -- avaliacao · execucao (obrigação periódica cumprida) · acao (plano de ação concluído)
  situacao      text,                                 -- situação avaliada (só no tipo avaliacao)
  evidencia     text,
  observacao    text,
  avaliado_por  text,
  origem        text not null default 'manual',       -- manual · tarefa · migracao
  tarefa_id     uuid references public.atividades(id) on delete set null,
  criado_em     timestamptz not null default now()
);
alter table public.iso_avaliacoes drop constraint if exists iso_avaliacoes_tipo_chk;
alter table public.iso_avaliacoes add constraint iso_avaliacoes_tipo_chk check (tipo in ('avaliacao','execucao','acao'));
alter table public.iso_avaliacoes drop constraint if exists iso_avaliacoes_sit_chk;
alter table public.iso_avaliacoes add constraint iso_avaliacoes_sit_chk check (situacao is null or situacao in ('avaliar','atendido','parcial','nao_atendido','nao_aplicavel'));
alter table public.iso_avaliacoes drop constraint if exists iso_avaliacoes_origem_chk;
alter table public.iso_avaliacoes add constraint iso_avaliacoes_origem_chk check (origem in ('manual','tarefa','migracao'));
create index if not exists iso_avaliacoes_obrig_idx on public.iso_avaliacoes (obrigacao_id, data desc);
create unique index if not exists iso_avaliacoes_tarefa_uk on public.iso_avaliacoes (tarefa_id) where tarefa_id is not null;

-- antes de gravar: lei e quem avaliou
create or replace function public.bvek_iso_avaliacao_antes() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.requisito_id is null then
    select requisito_id into new.requisito_id from public.iso_obrigacoes where id = new.obrigacao_id;
  end if;
  if coalesce(new.avaliado_por, '') = '' then
    new.avaliado_por := coalesce((select nullif(nome, '') from public.perfis where id = auth.uid()),
                                 auth.jwt() ->> 'email', 'CRM');
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_avaliacao_antes on public.iso_avaliacoes;
create trigger bvek_iso_avaliacao_antes before insert on public.iso_avaliacoes
  for each row execute function public.bvek_iso_avaliacao_antes();

-- depois de gravar: a obrigação passa a mostrar a avaliação mais recente
create or replace function public.bvek_iso_avaliacao_depois() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo in ('avaliacao','execucao') then
    update public.iso_obrigacoes
       set ultima_avaliacao = new.data,
           situacao  = case when new.tipo = 'avaliacao' and new.situacao is not null then new.situacao else situacao end,
           evidencia = coalesce(nullif(btrim(new.evidencia), ''), evidencia),
           atualizado_em = now()
     where id = new.obrigacao_id
       and (ultima_avaliacao is null or ultima_avaliacao <= new.data);
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_avaliacao_depois on public.iso_avaliacoes;
create trigger bvek_iso_avaliacao_depois after insert on public.iso_avaliacoes
  for each row execute function public.bvek_iso_avaliacao_depois();

-- 4. PRÓXIMO VENCIMENTO (calculado: última avaliação/execução + N meses; sem avaliação = hoje)
create or replace function public.bvek_iso_obrigacao_vencimento() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.periodicidade_meses is null then
    new.proximo_vencimento := null;
  elsif new.ultima_avaliacao is not null then
    new.proximo_vencimento := (new.ultima_avaliacao + make_interval(months => new.periodicidade_meses))::date;
  elsif new.proximo_vencimento is null then
    new.proximo_vencimento := (now() at time zone 'America/Sao_Paulo')::date;
  end if;
  return new;
end $$;
drop trigger if exists bvek_iso_obrigacao_vencimento on public.iso_obrigacoes;
create trigger bvek_iso_obrigacao_vencimento before insert or update on public.iso_obrigacoes
  for each row execute function public.bvek_iso_obrigacao_vencimento();

-- 5. SINCRONIZAÇÃO OBRIGAÇÃO PERIÓDICA ↔ TAREFA
-- Mantém uma tarefa aberta (iso_tipo 'periodica') para cada obrigação periódica
-- ativa, já avaliada como aplicável. Se deixar de precisar, a tarefa aberta que
-- ainda não começou ("A fazer") sai do quadro; as que já começaram ficam.
create or replace function public.bvek_iso_tarefa_sync(p_obrigacao uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  o public.iso_obrigacoes%rowtype;
  r public.iso_requisitos%rowtype;
  v_tarefa uuid; v_precisa boolean; v_desc text; v_det text; v_prazo timestamptz; v_lei text;
begin
  -- chamada direta pelo CRM: só administrador (os gatilhos chamam sem login de admin)
  if auth.uid() is not null and pg_trigger_depth() = 0 and not public.bvek_pode('{administrador}'::text[]) then
    raise exception 'Só o administrador sincroniza as tarefas das normas ISO.';
  end if;
  select * into o from public.iso_obrigacoes where id = p_obrigacao;
  if not found then return null; end if;
  select * into r from public.iso_requisitos where id = o.requisito_id;
  v_precisa := o.ativo and coalesce(r.ativo, true) and o.periodicidade_meses is not null
               and o.proximo_vencimento is not null and o.aplicabilidade <> 'informativa'
               and o.situacao in ('atendido','parcial','nao_atendido');
  select id into v_tarefa from public.atividades
   where iso_obrigacao_id = o.id and iso_tipo = 'periodica' and status <> 'feito'
   order by criado_em limit 1;
  if not v_precisa then
    delete from public.atividades
     where iso_obrigacao_id = o.id and iso_tipo = 'periodica' and status = 'a_fazer';
    return null;
  end if;
  v_lei   := split_part(coalesce(r.titulo, ''), ' — ', 1);
  v_desc  := 'ISO: ' || left(regexp_replace(o.obrigacao, '\s+', ' ', 'g'), 110)
             || case when length(o.obrigacao) > 110 then '…' else '' end
             || case when v_lei <> '' then ' (' || v_lei || ')' else '' end;
  v_det   := concat_ws(E'\n',
               'Requisito legal: ' || r.titulo,
               'Artigo: ' || nullif(o.artigo, ''),
               'O que exige: ' || o.obrigacao,
               'Como cumprimos: ' || nullif(o.como_atende, ''),
               'Evidência: ' || nullif(o.evidencia, ''),
               'Repete a cada ' || o.periodicidade_meses || case when o.periodicidade_meses = 1 then ' mês.' else ' meses.' end,
               'Ao concluir esta tarefa, o CRM registra a execução no histórico da obrigação (Gestão → Normas ISO) e cria a próxima tarefa. Guarde o comprovante no local da evidência.');
  v_prazo := (o.proximo_vencimento + time '09:00') at time zone 'America/Sao_Paulo';
  if v_tarefa is null then
    insert into public.atividades (tipo, descricao, detalhes, status, prioridade, responsavel, data_prevista,
                                   visibilidade, etiquetas, criado_por, ordem, iso_obrigacao_id, iso_requisito_id, iso_tipo)
    values ('tarefa', v_desc, v_det, 'a_fazer', 'normal', nullif(o.responsavel, ''), v_prazo,
            'equipe', array['ISO'], 'CRM (Normas ISO)', extract(epoch from now()), o.id, o.requisito_id, 'periodica')
    returning id into v_tarefa;
  else
    update public.atividades
       set descricao = v_desc, detalhes = v_det, data_prevista = v_prazo,
           responsavel = coalesce(nullif(o.responsavel, ''), responsavel), iso_requisito_id = o.requisito_id
     where id = v_tarefa
       and (descricao, coalesce(detalhes, ''), data_prevista, coalesce(responsavel, ''))
           is distinct from (v_desc, v_det, v_prazo, coalesce(nullif(o.responsavel, ''), responsavel, ''));
  end if;
  return v_tarefa;
end $$;
revoke all on function public.bvek_iso_tarefa_sync(uuid) from public;
grant execute on function public.bvek_iso_tarefa_sync(uuid) to authenticated;

-- a obrigação mudou em algo que importa para a tarefa → sincroniza
create or replace function public.bvek_iso_obrigacao_tarefa() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT'
     or (new.situacao, new.ativo, new.aplicabilidade, new.periodicidade_meses, new.proximo_vencimento,
         coalesce(new.responsavel, ''), new.obrigacao, coalesce(new.artigo, ''), coalesce(new.como_atende, ''), coalesce(new.evidencia, ''))
        is distinct from
        (old.situacao, old.ativo, old.aplicabilidade, old.periodicidade_meses, old.proximo_vencimento,
         coalesce(old.responsavel, ''), old.obrigacao, coalesce(old.artigo, ''), coalesce(old.como_atende, ''), coalesce(old.evidencia, '')) then
    perform public.bvek_iso_tarefa_sync(new.id);
  end if;
  return null;
end $$;
drop trigger if exists bvek_iso_obrigacao_tarefa on public.iso_obrigacoes;
create trigger bvek_iso_obrigacao_tarefa after insert or update on public.iso_obrigacoes
  for each row execute function public.bvek_iso_obrigacao_tarefa();

-- a lei foi desativada/reativada → sincroniza as obrigações dela
create or replace function public.bvek_iso_requisito_tarefa() returns trigger
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if new.ativo is distinct from old.ativo or new.titulo is distinct from old.titulo then
    for v in select id from public.iso_obrigacoes where requisito_id = new.id loop
      perform public.bvek_iso_tarefa_sync(v);
    end loop;
  end if;
  return null;
end $$;
drop trigger if exists bvek_iso_requisito_tarefa on public.iso_requisitos;
create trigger bvek_iso_requisito_tarefa after update on public.iso_requisitos
  for each row execute function public.bvek_iso_requisito_tarefa();

-- tarefa ligada a uma obrigação foi concluída → registra no histórico
-- (vale para qualquer perfil que conclua a tarefa: estagiário, funcionário do escritório…)
create or replace function public.bvek_iso_tarefa_concluida() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- só tarefa periódica e plano de ação; a tarefa de avaliação é registrada ao avaliar a obrigação
  if new.iso_obrigacao_id is not null and new.iso_tipo in ('periodica','acao') and new.status = 'feito'
     and (tg_op = 'INSERT' or old.status is distinct from 'feito') then
    insert into public.iso_avaliacoes (obrigacao_id, data, tipo, observacao, avaliado_por, origem, tarefa_id)
    values (new.iso_obrigacao_id,
            (coalesce(new.concluida_em, now()) at time zone 'America/Sao_Paulo')::date,
            case when new.iso_tipo = 'periodica' then 'execucao' else 'acao' end,
            'Tarefa: ' || new.descricao,
            coalesce((select nullif(nome, '') from public.perfis where id = auth.uid()), nullif(new.responsavel, ''), 'CRM'),
            'tarefa', new.id)
    on conflict (tarefa_id) where tarefa_id is not null do nothing;
  end if;
  return null;
end $$;
drop trigger if exists bvek_iso_tarefa_concluida on public.atividades;
create trigger bvek_iso_tarefa_concluida after insert or update of status on public.atividades
  for each row execute function public.bvek_iso_tarefa_concluida();

-- 6. PERMISSÕES DO HISTÓRICO
-- administrador: tudo · consultoria ISO: lê e registra avaliações (não altera nem apaga)
alter table public.iso_avaliacoes enable row level security;
drop policy if exists bvek_ler          on public.iso_avaliacoes;
drop policy if exists bvek_inserir      on public.iso_avaliacoes;
drop policy if exists bvek_alterar      on public.iso_avaliacoes;
drop policy if exists bvek_apagar       on public.iso_avaliacoes;
drop policy if exists bvek_isoc_ler     on public.iso_avaliacoes;
drop policy if exists bvek_isoc_inserir on public.iso_avaliacoes;
create policy bvek_ler     on public.iso_avaliacoes for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_inserir on public.iso_avaliacoes for insert to authenticated with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.iso_avaliacoes for update to authenticated using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_apagar  on public.iso_avaliacoes for delete to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_isoc_ler     on public.iso_avaliacoes for select to authenticated using (public.bvek_pode('{consultoria_iso}'::text[]));
create policy bvek_isoc_inserir on public.iso_avaliacoes for insert to authenticated with check (public.bvek_pode('{consultoria_iso}'::text[]) and origem = 'manual' and tarefa_id is null);
grant select, insert, update, delete on public.iso_avaliacoes to authenticated;

-- 7. DECISÕES DO ANDRÉ: NÃO SE APLICAM (com justificativa; nada é apagado)
-- (lista escrita dentro de cada comando: o SQL Editor do Supabase pode rodar os
--  comandos em conexões diferentes, então não dá para usar tabela temporária)
with n(chave, motivo) as (values
  ('Lei Municipal Rio 1.353/1988%', 'Não se aplica: a empresa não presta serviço de controle de pragas (desinsetização, desratização) e o escritório é de uso particular, não aberto ao público (decisão da direção, dez/2026).'),
  ('Lei Estadual RJ 7.806/2017%',   'Não se aplica: a empresa não presta serviço de controle de vetores e pragas urbanas e o escritório é de uso particular (decisão da direção, dez/2026).'),
  ('RDC ANVISA 622/2022%',          'Não se aplica: a empresa não é prestadora de serviço de controle de vetores e pragas urbanas (decisão da direção, dez/2026).'),
  ('Lei 13.589/2018%',              'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo, a que a lei se aplica (decisão da direção, dez/2026).'),
  ('Portaria MS 3.523/1998%',       'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo (decisão da direção, dez/2026).'),
  ('ABNT NBR 17037%',               'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo (decisão da direção, dez/2026).'),
  ('Lei 10.711/2003%',              'Não se aplica: a empresa não é produtora rural e não produz, reembala nem comercializa sementes ou mudas (decisão da direção, dez/2026).'))
update public.iso_obrigacoes o
   set situacao = 'nao_aplicavel', como_atende = n.motivo, atualizado_em = now()
  from public.iso_requisitos r, n
 where r.id = o.requisito_id and r.titulo ilike n.chave
   and (o.situacao <> 'nao_aplicavel' or coalesce(o.como_atende, '') <> n.motivo);

with n(chave, motivo) as (values
  ('Lei Municipal Rio 1.353/1988%', 'Não se aplica: a empresa não presta serviço de controle de pragas (desinsetização, desratização) e o escritório é de uso particular, não aberto ao público (decisão da direção, dez/2026).'),
  ('Lei Estadual RJ 7.806/2017%',   'Não se aplica: a empresa não presta serviço de controle de vetores e pragas urbanas e o escritório é de uso particular (decisão da direção, dez/2026).'),
  ('RDC ANVISA 622/2022%',          'Não se aplica: a empresa não é prestadora de serviço de controle de vetores e pragas urbanas (decisão da direção, dez/2026).'),
  ('Lei 13.589/2018%',              'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo, a que a lei se aplica (decisão da direção, dez/2026).'),
  ('Portaria MS 3.523/1998%',       'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo (decisão da direção, dez/2026).'),
  ('ABNT NBR 17037%',               'Não se aplica: o escritório é de uso particular, não é ambiente climatizado de uso público e coletivo (decisão da direção, dez/2026).'),
  ('Lei 10.711/2003%',              'Não se aplica: a empresa não é produtora rural e não produz, reembala nem comercializa sementes ou mudas (decisão da direção, dez/2026).'))
update public.iso_requisitos r
   set situacao = 'nao_aplicavel', como_atende = n.motivo, atualizado_em = now()
  from n
 where r.titulo ilike n.chave
   and (r.situacao <> 'nao_aplicavel' or coalesce(r.como_atende, '') <> n.motivo);

-- 8. PRIMEIROS REGISTROS DO HISTÓRICO
-- a) avaliações que já estavam gravadas na obrigação
insert into public.iso_avaliacoes (obrigacao_id, requisito_id, data, tipo, situacao, evidencia, observacao, avaliado_por, origem)
select o.id, o.requisito_id, o.ultima_avaliacao, 'avaliacao', o.situacao, o.evidencia,
       'Avaliação registrada antes do histórico (v97).', 'registro anterior', 'migracao'
  from public.iso_obrigacoes o
 where o.ultima_avaliacao is not null
   and not exists (select 1 from public.iso_avaliacoes a where a.obrigacao_id = o.id and a.origem = 'migracao' and a.data = o.ultima_avaliacao);
-- b) itens marcados "não se aplica" por decisão da direção (v96 e acima), com a justificativa
insert into public.iso_avaliacoes (obrigacao_id, requisito_id, data, tipo, situacao, observacao, avaliado_por, origem)
select o.id, o.requisito_id, (now() at time zone 'America/Sao_Paulo')::date, 'avaliacao', 'nao_aplicavel', o.como_atende, 'Direção (André)', 'migracao'
  from public.iso_obrigacoes o
 where o.situacao = 'nao_aplicavel' and o.como_atende like 'Não se aplica:%(decisão da direção, dez/2026).'
   and not exists (select 1 from public.iso_avaliacoes a where a.obrigacao_id = o.id and a.situacao = 'nao_aplicavel');

-- 9. VENCIMENTOS E TAREFAS DAS OBRIGAÇÕES PERIÓDICAS QUE JÁ EXISTEM
-- o gatilho do item 4 calcula o vencimento ao gravar; o do item 5 cria a tarefa
update public.iso_obrigacoes set atualizado_em = atualizado_em
 where periodicidade_meses is not null and proximo_vencimento is null;
do $$ declare v uuid; begin
  for v in select id from public.iso_obrigacoes where periodicidade_meses is not null loop
    perform public.bvek_iso_tarefa_sync(v);
  end loop;
end $$;

commit;

-- Conferência
select 'histórico de avaliações (registros)' as item, (select count(*)::text from public.iso_avaliacoes) as valor
union all select 'obrigações diretas / indiretas / informativas',
  (select count(*) filter (where aplicabilidade = 'direta') || ' / ' || count(*) filter (where aplicabilidade = 'indireta') || ' / ' || count(*) filter (where aplicabilidade = 'informativa') from public.iso_obrigacoes)
union all select 'obrigações periódicas (repetir a cada N meses)', (select count(*)::text from public.iso_obrigacoes where periodicidade_meses is not null)
union all select 'tarefas abertas ligadas às normas ISO', (select count(*)::text from public.atividades where iso_obrigacao_id is not null and status <> 'feito')
union all select 'não se aplica (pragas, PMOC, RENASEM): leis', (select count(*)::text || ' de 7' from public.iso_requisitos r where r.situacao = 'nao_aplicavel'
   and (r.titulo ilike 'Lei Municipal Rio 1.353/1988%' or r.titulo ilike 'Lei Estadual RJ 7.806/2017%' or r.titulo ilike 'RDC ANVISA 622/2022%'
        or r.titulo ilike 'Lei 13.589/2018%' or r.titulo ilike 'Portaria MS 3.523/1998%' or r.titulo ilike 'ABNT NBR 17037%' or r.titulo ilike 'Lei 10.711/2003%'));
