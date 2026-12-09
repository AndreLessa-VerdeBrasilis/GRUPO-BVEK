-- =====================================================================
-- CRM Grupo BVEK — migração v121
-- Pedido do André (09/dez/2026):
--   1. ANIVERSÁRIOS: data de nascimento da ficha (RH → ficha → Registro) vira
--      aviso para todos no Painel e na Agenda ("Aniversário de Fulano"),
--      pop-up de parabéns para o próprio funcionário ao abrir o CRM e
--      WhatsApp de parabéns automático pelo número oficial (Meta), todo dia
--      às 8h05, pela função "convocacao" (ação "aniversarios").
--   2. FÉRIAS: controle de férias por funcionário (períodos aquisitivos,
--      dias tirados, saldo e prazo para gozar) — tabela "ferias".
--   3. AGENDA DO RH: compromissos do RH (tabela "rh_agenda"), com os avisos
--      automáticos (documentos a renovar, férias, fechamento da folha, envio à
--      contabilidade, adiantamento, fim da experiência, aniversários), ligada
--      ao Outlook da caixa do RH (rh_config 'agenda_rh_caixa').
--   4. CRONOGRAMA FÍSICO-FINANCEIRO (Gantt) de cada contrato — tabela
--      "cronogramas_fisfin", só administrador (tem valores).
-- Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. ANIVERSÁRIOS
-- ---------------------------------------------------------------------
-- data de nascimento (AAAA-MM-DD) guardada no registro da ficha (v104)
create or replace function public.bvek_nascimento(p_func uuid) returns date
language sql stable security definer set search_path = public as $$
  select case when coalesce(r.registro->>'nascimento','') ~ '^\d{4}-\d{2}-\d{2}$'
              then (r.registro->>'nascimento')::date end
    from public.funcionario_rh r where r.funcionario_id = p_func
$$;
revoke all on function public.bvek_nascimento(uuid) from public, anon, authenticated;

-- todos do escritório veem só o nome e o dia/mês (nunca o ano nem a idade)
create or replace function public.bvek_aniversariantes()
returns table (funcionario_id uuid, nome text, empresa_id uuid, dia int, mes int)
language sql stable security definer set search_path = public as $$
  select f.id, f.nome, f.empresa_id,
         extract(day from n)::int, extract(month from n)::int
    from public.funcionarios f
    cross join lateral (select public.bvek_nascimento(f.id) as n) x
   where public.bvek_ativo() and f.ativo is not false and x.n is not null
   order by extract(month from n), extract(day from n), f.nome
$$;
revoke all on function public.bvek_aniversariantes() from public, anon;
grant execute on function public.bvek_aniversariantes() to authenticated;

-- a própria pessoa: é o meu aniversário hoje? (login por CPF ou e-mail igual ao da ficha)
create or replace function public.bvek_meu_aniversario()
returns table (nome text, hoje boolean, dia int, mes int)
language plpgsql stable security definer set search_path = public as $$
declare
  v_id uuid; v_nome text; v_n date;
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_email text;
begin
  v_id := public.bvek_meu_funcionario_id();
  if v_id is null then
    select lower(trim(u.email)) into v_email from auth.users u where u.id = auth.uid();
    select f.id into v_id from public.funcionarios f
     where v_email is not null and lower(trim(coalesce(f.email,''))) = v_email
     order by f.ativo desc nulls last limit 1;
  end if;
  if v_id is null then return; end if;
  select f.nome into v_nome from public.funcionarios f where f.id = v_id;
  v_n := public.bvek_nascimento(v_id);
  if v_n is null then return; end if;
  return query select v_nome,
    (extract(month from v_n) = extract(month from v_hoje) and
      (extract(day from v_n) = extract(day from v_hoje)
       -- 29/02 em ano que não é bissexto: comemora no dia 28/02
       or (extract(month from v_n) = 2 and extract(day from v_n) = 29 and extract(day from v_hoje) = 28
           and extract(day from (date_trunc('month', v_hoje) + interval '1 month - 1 day')) = 28))),
    extract(day from v_n)::int, extract(month from v_n)::int;
end $$;
revoke all on function public.bvek_meu_aniversario() from public, anon;
grant execute on function public.bvek_meu_aniversario() to authenticated;

-- WhatsApp de parabéns: modelo aprovado na Meta com 1 variável ({{1}} = primeiro nome)
alter table public.whatsapp_convocacao_config add column if not exists meta_modelo_aniversario text;
alter table public.whatsapp_convocacao_config add column if not exists aniversario_ativo boolean not null default true;

create table if not exists public.aniversario_envios (
  id             uuid primary key default gen_random_uuid(),
  funcionario_id uuid not null references public.funcionarios(id) on delete cascade,
  ano            int  not null,
  ok             boolean not null default false,
  erro           text,
  enviado_em     timestamptz not null default now(),
  unique (funcionario_id, ano)
);
alter table public.aniversario_envios enable row level security;
drop policy if exists bvek_ler on public.aniversario_envios;
create policy bvek_ler on public.aniversario_envios for select to authenticated
  using (public.bvek_pode('{administrador,administrativo}'::text[]));
grant select on public.aniversario_envios to authenticated;

-- todo dia às 8h05 (Brasília) a função "convocacao" manda os parabéns do dia
-- (usa o mesmo token do agendamento do Financeiro, fin_segredos — ninguém lê pelo site)
do $$
begin
  if to_regclass('public.fin_segredos') is null then
    raise notice 'Falta a migração v110 (fin_segredos): o envio automático das 8h não foi agendado. O CRM também manda os parabéns quando alguém do escritório abre o sistema.';
    return;
  end if;
  if exists (select 1 from cron.job where jobname = 'bvek-aniversarios') then
    perform cron.unschedule('bvek-aniversarios');
  end if;
  perform cron.schedule('bvek-aniversarios', '5 11 * * *', $job$
    select net.http_post(
      url     := 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/convocacao',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        -- chave pública (a mesma do index.html); a permissão real é o token abaixo
        'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtdXNlbmFzemdrcWtqandibHlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0MTIwNTMsImV4cCI6MjA5Nzk4ODA1M30.IU1Z9ddIUpktjHvWqrSZaEWuo4gbmZfrfmYJ_NoXbWs',
        'x-cron-token', (select token_cron from public.fin_segredos where id = 1)),
      body    := '{"acao":"aniversarios","automatico":true}'::jsonb,
      timeout_milliseconds := 60000);
  $job$);
end $$;

-- ---------------------------------------------------------------------
-- 2. FÉRIAS
-- ---------------------------------------------------------------------
create table if not exists public.ferias (
  id               uuid primary key default gen_random_uuid(),
  funcionario_id   uuid not null references public.funcionarios(id) on delete cascade,
  aquisitivo_ini   date not null,           -- começo do período aquisitivo a que as férias pertencem
  inicio           date not null,           -- primeiro dia de férias
  dias             int  not null check (dias between 1 and 30),
  abono_dias       int  not null default 0 check (abono_dias between 0 and 10),  -- dias vendidos (abono pecuniário)
  situacao         text not null default 'programada' check (situacao in ('programada','gozada','cancelada')),
  observacoes      text,
  criado_por       text,
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz not null default now()
);
create index if not exists ferias_func_idx on public.ferias (funcionario_id, aquisitivo_ini);
-- ajuste dos dias de direito de um período (faltas injustificadas — art. 130 da CLT)
create table if not exists public.ferias_direito (
  funcionario_id uuid not null references public.funcionarios(id) on delete cascade,
  aquisitivo_ini date not null,
  dias_direito   int  not null check (dias_direito between 0 and 30),
  motivo         text,
  atualizado_em  timestamptz not null default now(),
  primary key (funcionario_id, aquisitivo_ini)
);
do $$
declare t text;
begin
  foreach t in array array['ferias','ferias_direito'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format('create policy bvek_ler on public.%I for select to authenticated using (public.bvek_pode(''{administrador,administrativo,contabilidade}''::text[]))', t);
    execute format('create policy bvek_inserir on public.%I for insert to authenticated with check (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('create policy bvek_alterar on public.%I for update to authenticated using (public.bvek_pode(''{administrador,administrativo}''::text[])) with check (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('create policy bvek_apagar on public.%I for delete to authenticated using (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. AGENDA DO RH (ligada ao Outlook da caixa do RH)
-- ---------------------------------------------------------------------
create table if not exists public.rh_agenda (
  id                  uuid primary key default gen_random_uuid(),
  chave               text unique,            -- avisos automáticos: 'doc:<id>', 'ferias:...', 'folha:AAAA-MM'…; manuais: vazio
  tipo                text not null default 'manual',  -- manual, documento, ferias, folha, envio, adiantamento, experiencia, aniversario, outlook
  titulo              text not null,
  descricao           text,
  data                date not null,
  hora_inicio         time,
  hora_fim            time,
  funcionario_id      uuid references public.funcionarios(id) on delete set null,
  situacao            text not null default 'ativo' check (situacao in ('ativo','feito','cancelado')),
  origem              text not null default 'crm' check (origem in ('crm','outlook')),
  criado_por          text,
  criado_em           timestamptz not null default now(),
  atualizado_em       timestamptz not null default now(),
  outlook_id          text,
  outlook_icaluid     text,
  outlook_alterado_em timestamptz,
  outlook_sync_em     timestamptz,
  outlook_erro        text
);
create index if not exists rh_agenda_data_idx on public.rh_agenda (data);
create index if not exists rh_agenda_outlook_idx on public.rh_agenda (outlook_id);
alter table public.rh_agenda enable row level security;
drop policy if exists bvek_ler on public.rh_agenda;
drop policy if exists bvek_inserir on public.rh_agenda;
drop policy if exists bvek_alterar on public.rh_agenda;
drop policy if exists bvek_apagar on public.rh_agenda;
create policy bvek_ler on public.rh_agenda for select to authenticated
  using (public.bvek_pode('{administrador,administrativo,contabilidade}'::text[]));
create policy bvek_inserir on public.rh_agenda for insert to authenticated
  with check (public.bvek_pode('{administrador,administrativo}'::text[]));
create policy bvek_alterar on public.rh_agenda for update to authenticated
  using (public.bvek_pode('{administrador,administrativo}'::text[])) with check (public.bvek_pode('{administrador,administrativo}'::text[]));
create policy bvek_apagar on public.rh_agenda for delete to authenticated
  using (public.bvek_pode('{administrador}'::text[]));
grant select, insert, update, delete on public.rh_agenda to authenticated;

-- caixa do Outlook da agenda do RH (o André indicou a da Sulamita); dá para trocar na tela
insert into public.rh_config (chave, valor) values ('agenda_rh_caixa', 'sulamita@bvek.com.br')
on conflict (chave) do nothing;
-- quantos dias antes cada aviso automático aparece na agenda do RH
insert into public.rh_config (chave, valor) values ('agenda_rh_aviso_ferias_dias', '60')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------
-- 4. CRONOGRAMA FÍSICO-FINANCEIRO (Gantt) — só administrador
-- ---------------------------------------------------------------------
create table if not exists public.cronogramas_fisfin (
  id             uuid primary key default gen_random_uuid(),
  projeto_id     uuid not null unique references public.projetos(id) on delete cascade,
  card_id        uuid references public.cards(id) on delete set null,   -- proposta usada na sugestão
  inicio         date not null,
  sabado         boolean not null default false,  -- sábado conta como dia de trabalho
  tarefas        jsonb not null default '[]'::jsonb,
  -- [{id, nome, nivel (1 = etapa, 2 = serviço), inicio, dur (dias úteis), fim, pred:[id], pct, valor}]
  origem         text not null default 'sugestao',  -- sugestao, manual, msproject
  msp_importado_em timestamptz,
  atualizado_por text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
alter table public.cronogramas_fisfin enable row level security;
drop policy if exists bvek_ler     on public.cronogramas_fisfin;
drop policy if exists bvek_inserir on public.cronogramas_fisfin;
drop policy if exists bvek_alterar on public.cronogramas_fisfin;
drop policy if exists bvek_apagar  on public.cronogramas_fisfin;
create policy bvek_ler     on public.cronogramas_fisfin for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_inserir on public.cronogramas_fisfin for insert to authenticated with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.cronogramas_fisfin for update to authenticated using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_apagar  on public.cronogramas_fisfin for delete to authenticated using (public.bvek_pode('{administrador}'::text[]));
grant select, insert, update, delete on public.cronogramas_fisfin to authenticated;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'funções de aniversário' as item,
       case when (select count(*) from pg_proc where proname in ('bvek_aniversariantes','bvek_meu_aniversario','bvek_nascimento')) = 3 then 'ok' else 'FALTOU' end as resultado
union all
select 'funcionários ativos com data de nascimento na ficha',
       count(*) filter (where public.bvek_nascimento(f.id) is not null)::text || ' de ' || count(*)::text
  from public.funcionarios f where f.ativo is not false
union all
select 'modelo do WhatsApp de parabéns',
       coalesce(nullif((select meta_modelo_aniversario from public.whatsapp_convocacao_config where id = 1), ''), 'ainda não preenchido (Agenda → WhatsApp)')
union all
select 'envio automático às 8h05',
       case when exists (select 1 from cron.job where jobname = 'bvek-aniversarios') then 'agendado' else 'NÃO agendado' end
union all
select 'tabelas novas (ferias, ferias_direito, rh_agenda, cronogramas_fisfin, aniversario_envios)',
       case when to_regclass('public.ferias') is not null and to_regclass('public.ferias_direito') is not null
             and to_regclass('public.rh_agenda') is not null and to_regclass('public.cronogramas_fisfin') is not null
             and to_regclass('public.aniversario_envios') is not null then 'ok' else 'FALTOU' end
union all
select 'caixa do Outlook da agenda do RH', (select valor from public.rh_config where chave = 'agenda_rh_caixa');
