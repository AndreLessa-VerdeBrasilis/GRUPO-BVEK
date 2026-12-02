-- =====================================================================
-- CRM Grupo BVEK — v94: data de INÍCIO nas tarefas (além do prazo)
--
-- Acrescenta a coluna atividades.data_inicio (opcional). O CRM confere
-- na tela que o início não fica depois do prazo.
-- Também devolve a data de início nas tarefas do portal do
-- "Funcionário do escritório" (função bvek_tarefas_funcionario, da v59,
-- recriada igual + o campo data_inicio).
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- =====================================================================

begin;

alter table public.atividades add column if not exists data_inicio timestamptz;

create or replace function public.bvek_tarefas_funcionario() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.bvek_func_tarefas() then return null; end if;
  return jsonb_build_object(
    'tarefas', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'descricao', a.descricao, 'detalhes', a.detalhes, 'tipo', a.tipo, 'status', a.status,
        'prioridade', a.prioridade, 'responsavel', a.responsavel, 'data_prevista', a.data_prevista,
        'data_inicio', a.data_inicio,
        'checklist', a.checklist, 'etiquetas', a.etiquetas, 'criado_por', a.criado_por, 'concluida_em', a.concluida_em,
        'cliente', case when cl.id is not null then concat_ws(' · ', cl.codigo, cl.nome) end,
        'projeto', case when pr.id is not null then concat_ws(' — ', pr.codigo, pr.nome) end)
        order by a.data_prevista nulls last)
      from public.atividades a
      left join public.clientes cl on cl.id = a.cliente_id
      left join public.projetos pr on pr.id = a.projeto_id
     where a.visibilidade = 'equipe' and a.tipo <> 'nota'
       and (a.status <> 'feito' or a.concluida_em > now() - interval '30 days')), '[]'::jsonb),
    'pessoas', coalesce((select jsonb_agg(distinct coalesce(nullif(trim(p.nome), ''), split_part(p.email, '@', 1)))
      from public.perfis p
     where p.ativo and (p.perfil in ('administrador','comercial','administrativo','contabilidade','estagiario')
                        or (p.perfil = 'funcionario' and p.ve_tarefas))), '[]'::jsonb));
end $$;
revoke all on function public.bvek_tarefas_funcionario() from public, anon;
grant execute on function public.bvek_tarefas_funcionario() to authenticated;

commit;

notify pgrst, 'reload schema';

-- Conferência ------------------------------------------------------------------------
select 'coluna data_inicio nas tarefas' as item,
       case when exists (select 1 from information_schema.columns
                          where table_schema = 'public' and table_name = 'atividades' and column_name = 'data_inicio')
            then 'ok' else 'FALTA' end as resultado
union all
select 'portal do funcionário devolve o início',
       case when pg_get_functiondef('public.bvek_tarefas_funcionario()'::regprocedure) like '%data_inicio%'
            then 'ok' else 'FALTA' end
union all
select 'tarefas com início preenchido', (select count(*)::text from public.atividades where data_inicio is not null);
