-- =====================================================================
-- CRM v88 — excluir diário de obra (só administrador) e termo de entrega
--           de uniformes
-- =====================================================================
-- 1. DIÁRIO DE OBRA: o administrador pode excluir um diário.
--    O diário sai da lista e o Cronograma não cria de novo aquele dia
--    (tabela diarios_excluidos). Por segurança, uma cópia do diário fica
--    guardada nessa tabela (campo copia) — dá para recuperar se precisar.
--    As fotos e áudios continuam no armazenamento (bucket "diarios").
-- 2. UNIFORMES: cada entrega registrada gera sozinha o "Termo de entrega
--    de uniformes" (PDF no papel timbrado) em Documentos e na pasta do
--    funcionário no SharePoint. Coluna uniforme_entregas.documento_id liga
--    a entrega ao termo (um termo por funcionário e dia de entrega).
-- 3. FUNIL: a etapa "revisada" (proposta substituída por nova revisão) não
--    precisa de mudança no banco — a coluna etapa já aceita o valor.
-- Pode rodar mais de uma vez.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. DIÁRIOS EXCLUÍDOS
-- ---------------------------------------------------------------------
create table if not exists public.diarios_excluidos (
  projeto_id    uuid not null references public.projetos(id) on delete cascade,
  data          date not null,
  copia         jsonb,
  excluido_por  text,
  excluido_em   timestamptz not null default now(),
  primary key (projeto_id, data)
);
alter table public.diarios_excluidos enable row level security;
drop policy if exists bvek_ler     on public.diarios_excluidos;
drop policy if exists bvek_apagar  on public.diarios_excluidos;
create policy bvek_ler on public.diarios_excluidos for select to authenticated
  using (public.bvek_pode('{administrador}'));
-- apagar a marca = deixar o Cronograma criar aquele dia de novo (diário avulso)
create policy bvek_apagar on public.diarios_excluidos for delete to authenticated
  using (public.bvek_pode('{administrador}'));

-- exclui o diário (só administrador): guarda a cópia e impede que o Cronograma recrie o dia
create or replace function public.bvek_diario_excluir(p_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare d public.diarios_obra; v_quem text;
begin
  if not public.bvek_pode('{administrador}') then
    raise exception 'Só o administrador exclui diário de obra.';
  end if;
  select * into d from public.diarios_obra where id = p_id;
  if not found then return false; end if;
  begin v_quem := coalesce(auth.jwt() ->> 'email', null); exception when others then v_quem := null; end;
  insert into public.diarios_excluidos (projeto_id, data, copia, excluido_por, excluido_em)
  values (d.projeto_id, d.data, to_jsonb(d), v_quem, now())
  on conflict (projeto_id, data) do update
     set copia = excluded.copia, excluido_por = excluded.excluido_por, excluido_em = now();
  delete from public.diarios_obra where id = p_id;
  return true;
end $$;
revoke all on function public.bvek_diario_excluir(uuid) from public, anon;
grant execute on function public.bvek_diario_excluir(uuid) to authenticated;

-- AUTOMAÇÃO (igual à v51) + não recria os dias excluídos pelo administrador
create or replace function public.bvek_diarios_gerar(p_ini date, p_fim date) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_fim date := least(coalesce(p_fim, current_date), current_date);
  v_ini date := greatest(coalesce(p_ini, current_date - 7), current_date - 400);
  v_func uuid := null;
  v_n integer := 0;
begin
  if public.bvek_pode('{funcionario}') then
    v_func := public.bvek_meu_funcionario_id();
    if v_func is null then return 0; end if;
  elsif not public.bvek_pode('{administrador,comercial,administrativo,contabilidade}') then
    raise exception 'Sem permissão.';
  end if;
  if v_ini > v_fim then return 0; end if;

  with dias as (
    select c.projeto_id, g::date as data, c.id as cron_id, c.funcionarios
      from public.cronograma c
      cross join lateral generate_series(greatest(c.data_inicio, v_ini), least(c.data_fim, v_fim), interval '1 day') g
     where c.situacao = 'ativo' and c.projeto_id is not null
       and c.data_inicio <= v_fim and c.data_fim >= v_ini
       and (extract(isodow from g) < 6 or (extract(isodow from g) = 6 and c.sabado) or (extract(isodow from g) = 7 and c.domingo))
       and (v_func is null or v_func = any(c.funcionarios))
  ), juntos as (
    select d.projeto_id, d.data, array_agg(distinct d.cron_id) as crons, array_agg(distinct u) as equipe
      from dias d cross join lateral unnest(d.funcionarios) u
     where not exists (select 1 from public.diarios_excluidos x
                        where x.projeto_id = d.projeto_id and x.data = d.data)
     group by d.projeto_id, d.data
  ), ins as (
    insert into public.diarios_obra (projeto_id, data, cronograma_ids, equipe, criado_por)
    select projeto_id, data, crons, equipe, 'Cronograma' from juntos
    on conflict (projeto_id, data) do update
       set cronograma_ids = excluded.cronograma_ids,
           equipe = (select coalesce(array_agg(distinct u), '{}') from unnest(diarios_obra.equipe || excluded.equipe) u),
           situacao = case when diarios_obra.situacao = 'cancelado' then 'pendente' else diarios_obra.situacao end
     where diarios_obra.situacao in ('pendente','cancelado')
       and (diarios_obra.equipe is distinct from excluded.equipe
            or diarios_obra.cronograma_ids is distinct from excluded.cronograma_ids
            or diarios_obra.situacao = 'cancelado')
    returning 1
  )
  select count(*) into v_n from ins;

  -- alocação cancelada ou encurtada: diário ainda vazio (pendente) vira "cancelado" (nada é apagado)
  if v_func is null then
    update public.diarios_obra d set situacao = 'cancelado'
     where d.situacao = 'pendente' and d.data between v_ini and v_fim and d.criado_por = 'Cronograma'
       and not exists (
         select 1 from public.cronograma c
          where c.situacao = 'ativo' and c.projeto_id = d.projeto_id
            and d.data between c.data_inicio and c.data_fim
            and (extract(isodow from d.data) < 6 or (extract(isodow from d.data) = 6 and c.sabado) or (extract(isodow from d.data) = 7 and c.domingo)));
  end if;
  return v_n;
end $$;
revoke all on function public.bvek_diarios_gerar(date, date) from public, anon;
grant execute on function public.bvek_diarios_gerar(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 2. TERMO DE ENTREGA DE UNIFORMES
-- ---------------------------------------------------------------------
alter table public.uniforme_entregas
  add column if not exists documento_id uuid references public.documentos(id) on delete set null;
create index if not exists uniforme_doc_idx on public.uniforme_entregas (documento_id);

insert into public.tipos_documento (nome, categoria, orgao, validade_dias, dias_aviso, ordem)
values ('Termo de entrega de uniformes', 'funcionario', 'RH', null, 0, 208)
on conflict (nome) do nothing;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'tabela diarios_excluidos' as item,
       (to_regclass('public.diarios_excluidos') is not null)::text as resultado
union all select 'função bvek_diario_excluir',
       exists(select 1 from pg_proc where proname = 'bvek_diario_excluir')::text
union all select 'coluna uniforme_entregas.documento_id',
       exists(select 1 from information_schema.columns where table_schema='public'
              and table_name='uniforme_entregas' and column_name='documento_id')::text
union all select 'tipo "Termo de entrega de uniformes" (deve ser 1)',
       (select count(*) from public.tipos_documento where nome = 'Termo de entrega de uniformes')::text
union all select 'diários excluídos até agora',
       (select count(*) from public.diarios_excluidos)::text;
