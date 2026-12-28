-- =====================================================================
-- CRM Grupo BVEK — migração v144: PROVAS DOS CANDIDATOS + RECIBOS
--
-- 1) PROVAS TEÓRICAS (ajudante de pedreiro, pedreiro, jardineiro)
--    O RH gera na ficha do currículo um link de prova (prova.html). O
--    candidato responde pelo celular, sem login, com tempo contado; ou o
--    RH imprime, aplica no papel e lança as respostas. O banco corrige.
--    O GABARITO NÃO FICA NESTE ARQUIVO: o repositório é público. As
--    questões entram pelo arquivo entregue à parte ao André
--    (provas_questoes_e_gabarito_v144.sql). Nada na página pública
--    devolve a resposta certa.
--
-- 2) RECIBOS DE PAGAMENTO AO FUNCIONÁRIO (RH → Recibos)
--    Recibo numerado (REC-AAAA-NNN), com motivo, período, comprovante,
--    via assinada e a situação com a contabilidade. Recibo não se apaga:
--    cancela-se, e o número não é reaproveitado.
--
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 1. PROVAS
-- ---------------------------------------------------------------------
-- questoes: [{"n":1,"t":"enunciado","fig":"f01","op":["…","…","…","…"],"c":"B","seg":true}]
--   c = letra certa · seg = questão de segurança (aparece em destaque para o RH)
create table if not exists public.provas_modelos (
  id            text primary key,
  funcao        text not null,
  versao        integer not null default 1,
  tempo_min     integer not null default 40,
  nota_minima   numeric not null default 5,
  questoes      jsonb not null default '[]'::jsonb,
  ordem         integer not null default 0,
  ativo         boolean not null default true,
  atualizado_em timestamptz not null default now()
);

create table if not exists public.provas_aplicadas (
  id             uuid primary key default gen_random_uuid(),
  curriculo_id   uuid not null references public.curriculos(id) on delete cascade,
  modelo_id      text not null references public.provas_modelos(id),
  token          uuid not null unique default gen_random_uuid(),
  -- cópia da prova no dia: mudar o modelo depois não muda prova já aplicada
  funcao         text,
  versao         integer,
  tempo_min      integer,
  nota_minima    numeric,
  questoes       jsonb,
  criado_em      timestamptz not null default now(),
  criado_por     text,
  iniciado_em    timestamptz,
  respondido_em  timestamptz,
  respondido_por text,          -- null = o candidato pelo link; nome = RH lançou a prova feita no papel
  respostas      jsonb,         -- {"1":"B","2":"D",…}
  acertos        integer,
  total          integer,
  nota           numeric,
  aprovado       boolean,
  fora_do_tempo  boolean not null default false,
  observacao     text
);
create index if not exists provas_aplicadas_curr_idx on public.provas_aplicadas (curriculo_id, criado_em desc);

-- copia o modelo ao criar e corrige ao receber as respostas
create or replace function public.bvek_prova_corrigir() returns trigger
language plpgsql security definer set search_path = public as $$
declare m public.provas_modelos;
begin
  if tg_op = 'INSERT' then
    select * into m from public.provas_modelos where id = new.modelo_id;
    if jsonb_array_length(coalesce(m.questoes, '[]'::jsonb)) = 0 then
      raise exception 'Esta prova ainda não tem questões cadastradas.';
    end if;
    new.funcao := m.funcao; new.versao := m.versao; new.tempo_min := m.tempo_min;
    new.nota_minima := m.nota_minima; new.questoes := m.questoes;
  end if;
  new.total := jsonb_array_length(new.questoes);
  if new.respostas is not null then
    select count(*) into new.acertos
      from jsonb_array_elements(new.questoes) q
     where upper(new.respostas ->> (q ->> 'n')) = upper(q ->> 'c');
    new.nota     := round(new.acertos * 10.0 / new.total, 1);
    new.aprovado := new.nota >= new.nota_minima;
  end if;
  return new;
end $$;
drop trigger if exists provas_aplicadas_corrigir on public.provas_aplicadas;
create trigger provas_aplicadas_corrigir before insert or update on public.provas_aplicadas
  for each row execute function public.bvek_prova_corrigir();

-- Página pública: antes de começar só mostra a apresentação (sem questões)
create or replace function public.bvek_prova_form(p_token uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'nome',        split_part(initcap(c.nome), ' ', 1),
           'funcao',      p.funcao,
           'total',       p.total,
           'tempo_min',   p.tempo_min,
           'iniciado',    p.iniciado_em is not null,
           'respondido',  p.respondido_em is not null,
           'expirado',    p.criado_em < now() - interval '30 days')
    from public.provas_aplicadas p
    join public.curriculos c on c.id = p.curriculo_id
   where p.token = p_token
$$;

-- Começar (ou voltar para) a prova: marca a hora de início uma vez só e entrega as
-- questões SEM a resposta certa e sem a marca de segurança
create or replace function public.bvek_prova_iniciar(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.provas_aplicadas;
begin
  update public.provas_aplicadas set iniciado_em = coalesce(iniciado_em, now())
   where token = p_token and respondido_em is null and criado_em >= now() - interval '30 days'
  returning * into p;
  if p.id is null then return null; end if;
  return jsonb_build_object(
    'questoes', (select jsonb_agg(q - 'c' - 'seg' order by (q ->> 'n')::int) from jsonb_array_elements(p.questoes) q),
    'restam_seg', greatest(0, p.tempo_min * 60 - extract(epoch from now() - p.iniciado_em)::int));
end $$;

create or replace function public.bvek_prova_responder(p_token uuid, p_respostas jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare cv uuid; limpas jsonb;
begin
  if p_respostas is null or jsonb_typeof(p_respostas) <> 'object' or length(p_respostas::text) > 4000 then
    raise exception 'Respostas inválidas.';
  end if;
  -- só número da questão → letra
  select coalesce(jsonb_object_agg(e.key, upper(e.value)), '{}'::jsonb) into limpas
    from jsonb_each_text(p_respostas) e where e.key ~ '^[0-9]{1,2}$' and e.value ~* '^[a-e]$';
  update public.provas_aplicadas
     set respostas = limpas, respondido_em = now(), respondido_por = null,
         fora_do_tempo = now() > iniciado_em + make_interval(mins => tempo_min + 2)
   where token = p_token and iniciado_em is not null and respondido_em is null
     and criado_em >= now() - interval '30 days'
  returning curriculo_id into cv;
  if cv is null then return false; end if;
  update public.curriculos set situacao = 'analise', atualizado_em = now() where id = cv and situacao = 'novo';
  return true;
end $$;

revoke all on function public.bvek_prova_corrigir()               from public, anon, authenticated;
revoke all on function public.bvek_prova_form(uuid)               from public;
revoke all on function public.bvek_prova_iniciar(uuid)            from public;
revoke all on function public.bvek_prova_responder(uuid, jsonb)   from public;
grant execute on function public.bvek_prova_form(uuid)             to anon, authenticated;
grant execute on function public.bvek_prova_iniciar(uuid)          to anon, authenticated;
grant execute on function public.bvek_prova_responder(uuid, jsonb) to anon, authenticated;

alter table public.provas_modelos   enable row level security;
alter table public.provas_aplicadas enable row level security;
revoke all on public.provas_modelos, public.provas_aplicadas from anon;
grant select on public.provas_modelos to authenticated;
grant select, insert, update, delete on public.provas_aplicadas to authenticated;

drop policy if exists bvek_ler on public.provas_modelos;
create policy bvek_ler on public.provas_modelos for select to authenticated
  using ((select public.bvek_pode('{administrador,administrativo}'::text[])));
drop policy if exists bvek_ler     on public.provas_aplicadas;
drop policy if exists bvek_inserir on public.provas_aplicadas;
drop policy if exists bvek_alterar on public.provas_aplicadas;
drop policy if exists bvek_apagar  on public.provas_aplicadas;
create policy bvek_ler     on public.provas_aplicadas for select to authenticated using ((select public.bvek_pode('{administrador,administrativo}'::text[])));
create policy bvek_inserir on public.provas_aplicadas for insert to authenticated with check ((select public.bvek_pode('{administrador,administrativo}'::text[])));
create policy bvek_alterar on public.provas_aplicadas for update to authenticated
  using ((select public.bvek_pode('{administrador,administrativo}'::text[]))) with check ((select public.bvek_pode('{administrador,administrativo}'::text[])));
create policy bvek_apagar  on public.provas_aplicadas for delete to authenticated using ((select public.bvek_pode('{administrador}'::text[])));

-- ---------------------------------------------------------------------
-- 2. RECIBOS
-- ---------------------------------------------------------------------
create table if not exists public.recibos_funcionario (
  id                 uuid primary key default gen_random_uuid(),
  numero             text unique,                 -- REC-2026-001 (posto pelo banco)
  funcionario_id     uuid not null references public.funcionarios(id),
  tipo               text not null,
  itens              jsonb not null,              -- [{"descricao","periodo","valor"}]
  valor              numeric not null check (valor > 0),
  motivo             text not null,               -- sai no recibo
  emitido_em         date not null default current_date,
  pago_em            date,
  forma              text,
  comprovante        text,                        -- pasta rh: recibos/<id>/…
  assinado_arquivo   text,
  assinado_em        date,
  contabilidade      text not null default 'pendente',
  contabilidade_em   date,
  contabilidade_obs  text,
  anotacao           text,                        -- interna, não sai no recibo
  documento_id       uuid references public.documentos(id) on delete set null,
  pagamento_id       uuid references public.pagamentos_autorizacao(id) on delete set null,
  situacao           text not null default 'emitido',
  cancelado_motivo   text,
  criado_por         text,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);
alter table public.recibos_funcionario drop constraint if exists recibos_func_contab_chk;
alter table public.recibos_funcionario add constraint recibos_func_contab_chk check (contabilidade in ('pendente','avisada','nao_precisa'));
alter table public.recibos_funcionario drop constraint if exists recibos_func_sit_chk;
alter table public.recibos_funcionario add constraint recibos_func_sit_chk check (situacao in ('emitido','cancelado'));
create index if not exists recibos_func_idx on public.recibos_funcionario (funcionario_id, emitido_em desc);

-- número em sequência por ano; nunca muda depois de emitido
create or replace function public.bvek_recibo_numero() returns trigger
language plpgsql security definer set search_path = public as $$
declare ano text; n int;
begin
  if tg_op = 'UPDATE' then new.numero := old.numero; return new; end if;
  ano := to_char(new.emitido_em, 'YYYY');
  perform pg_advisory_xact_lock(hashtext('bvek_recibo_' || ano));
  select coalesce(max(split_part(numero, '-', 3)::int), 0) + 1 into n
    from public.recibos_funcionario where numero like 'REC-' || ano || '-%';
  new.numero := 'REC-' || ano || '-' || lpad(n::text, 3, '0');
  return new;
end $$;
revoke all on function public.bvek_recibo_numero() from public, anon, authenticated;
drop trigger if exists recibos_funcionario_numero on public.recibos_funcionario;
create trigger recibos_funcionario_numero before insert or update on public.recibos_funcionario
  for each row execute function public.bvek_recibo_numero();
drop trigger if exists recibos_funcionario_auditoria on public.recibos_funcionario;
create trigger recibos_funcionario_auditoria after insert or update or delete on public.recibos_funcionario
  for each row execute function public.bvek_auditar();

alter table public.recibos_funcionario enable row level security;
revoke all on public.recibos_funcionario from anon;
revoke delete on public.recibos_funcionario from authenticated;   -- cancela, não apaga
grant select, insert, update on public.recibos_funcionario to authenticated;
drop policy if exists bvek_ler     on public.recibos_funcionario;
drop policy if exists bvek_inserir on public.recibos_funcionario;
drop policy if exists bvek_alterar on public.recibos_funcionario;
create policy bvek_ler     on public.recibos_funcionario for select to authenticated using ((select public.bvek_pode('{administrador,administrativo,contabilidade}'::text[])));
create policy bvek_inserir on public.recibos_funcionario for insert to authenticated with check ((select public.bvek_pode('{administrador,administrativo}'::text[])));
create policy bvek_alterar on public.recibos_funcionario for update to authenticated
  using ((select public.bvek_pode('{administrador,administrativo}'::text[]))) with check ((select public.bvek_pode('{administrador,administrativo}'::text[])));

insert into public.tipos_documento (nome, categoria, orgao, validade_dias, dias_aviso, ordem)
select 'Recibo de pagamento ao funcionário', 'funcionario', 'RH', null, 0, 212
 where not exists (select 1 from public.tipos_documento where nome = 'Recibo de pagamento ao funcionário');

commit;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from information_schema.tables where table_schema = 'public'
         and table_name in ('provas_modelos','provas_aplicadas','recibos_funcionario'))             as tabelas_deve_ser_3,
       (select count(*) from pg_policies where schemaname = 'public'
         and tablename in ('provas_modelos','provas_aplicadas','recibos_funcionario'))              as regras_deve_ser_8,
       (select count(*) from pg_proc where proname in ('bvek_prova_form','bvek_prova_iniciar','bvek_prova_responder',
         'bvek_prova_corrigir','bvek_recibo_numero'))                                               as funcoes_deve_ser_5,
       (select count(*) from public.tipos_documento where nome = 'Recibo de pagamento ao funcionário') as tipo_documento_deve_ser_1,
       (select count(*) from public.provas_modelos)                                                  as provas_cadastradas_3_depois_do_arquivo_das_questoes;
