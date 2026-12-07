-- =====================================================================
-- CRM Grupo BVEK — migração v105: equipe do diário acompanha o Cronograma
-- ---------------------------------------------------------------------
-- Problema (André, 07/dez/2026): incluiu duas pessoas no Cronograma num
-- serviço do dia 05/12 e elas não apareceram em "Quem trabalhou hoje" no
-- diário de obra daquele dia.
--
-- Causa: a função bvek_diarios_gerar só atualizava a equipe do diário
-- enquanto ele estava "pendente" (ou "cancelado"). Diário já preenchido
-- não recebia mais ninguém que fosse incluído depois no Cronograma.
--
-- Correção:
--   * diário pendente, cancelado ou PREENCHIDO passa a receber as pessoas
--     incluídas depois no Cronograma (só acrescenta; ninguém é tirado e os
--     marcados em "Quem trabalhou hoje" continuam como estão);
--   * diário FECHADO continua intocado (reabra o diário e as pessoas
--     aparecem sozinhas ao abrir de novo a aba Diário de obra);
--   * a situação do diário não muda (preenchido continua preenchido).
--
-- Pode rodar mais de uma vez: só usa "create or replace".
-- =====================================================================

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
       set cronograma_ids = (select coalesce(array_agg(distinct u), '{}')
                               from unnest(coalesce(diarios_obra.cronograma_ids, '{}') || excluded.cronograma_ids) u),
           equipe = (select coalesce(array_agg(distinct u), '{}')
                       from unnest(coalesce(diarios_obra.equipe, '{}') || excluded.equipe) u),
           situacao = case when diarios_obra.situacao = 'cancelado' then 'pendente' else diarios_obra.situacao end
     -- v105: o diário preenchido também recebe quem foi incluído depois no Cronograma
     where diarios_obra.situacao in ('pendente','cancelado','preenchido')
       and (not (excluded.equipe <@ coalesce(diarios_obra.equipe, '{}'))
            or not (excluded.cronograma_ids <@ coalesce(diarios_obra.cronograma_ids, '{}'))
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
-- Conferência: alocações do Cronograma que pegam o dia 05/12/2026 (sábado)
-- e quem está na equipe do diário daquele dia.
--   * "conta no sábado?" = não → a alocação está sem "com sábado" marcado,
--     então o dia 05/12 não conta para ela (marque "com sábado" e salve);
--   * "fora do diário" mostra quem está no Cronograma e ainda não está na
--     equipe do diário (deve ficar vazio depois de abrir a aba Diário de obra,
--     a não ser que o diário esteja fechado — aí reabra).
-- ---------------------------------------------------------------------
select coalesce(p.codigo || ' — ' || p.nome, '(sem contrato)')            as contrato,
       to_char(c.data_inicio, 'DD/MM') || ' a ' || to_char(c.data_fim, 'DD/MM') as periodo,
       case when c.sabado then 'sim' else 'NÃO' end                      as "conta no sábado?",
       (select string_agg(f.nome, ', ' order by f.nome)
          from public.funcionarios f where f.id = any(c.funcionarios))     as equipe_no_cronograma,
       coalesce(d.situacao, '(sem diário)')                               as situacao_do_diario,
       (select string_agg(f.nome, ', ' order by f.nome)
          from public.funcionarios f
         where f.id = any(c.funcionarios)
           and not (f.id = any(coalesce(d.equipe, '{}'))))               as fora_do_diario
  from public.cronograma c
  left join public.projetos p on p.id = c.projeto_id
  left join public.diarios_obra d on d.projeto_id = c.projeto_id and d.data = date '2026-12-05'
 where c.situacao = 'ativo'
   and date '2026-12-05' between c.data_inicio and c.data_fim
 order by 1, 2;
