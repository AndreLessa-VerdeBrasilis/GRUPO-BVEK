-- =====================================================================
-- CRM Grupo BVEK — migração v117: busca rápida em Insumos e composições
--
-- Erro relatado pelo André (09/dez/2026): ao buscar "PINTURA" em Insumos e
-- composições aparecia "canceling statement due to statement timeout".
-- Causas: (1) a regra de segurança das tabelas orc_* chamava a função de
-- perfil uma vez para CADA linha (10 mil composições); agora é avaliada uma
-- vez só por busca; (2) a busca por parte da palavra (ILIKE '%pintura%') não
-- tinha índice; agora tem índice de trigramas (pg_trgm).
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez. Nada é apagado.
-- =====================================================================

create extension if not exists pg_trgm;

-- índices para a busca por parte do texto e para a ordenação da lista
create index if not exists orc_composicoes_desc_trgm on public.orc_composicoes using gin (descricao gin_trgm_ops);
create index if not exists orc_insumos_desc_trgm     on public.orc_insumos     using gin (descricao gin_trgm_ops);
create index if not exists orc_composicoes_lista_idx on public.orc_composicoes (ativo, base, descricao);
create index if not exists orc_insumos_lista_idx     on public.orc_insumos     (ativo, base, descricao);

-- regras de segurança com a checagem de perfil feita uma vez por consulta
do $$
declare t text; v text := '(select public.bvek_pode(''{administrador,administrativo}''::text[]))';
begin
  foreach t in array array['orc_insumos','orc_composicoes','orc_composicao_itens','orc_sinapi_importacoes'] loop
    execute format('drop policy if exists bvek_orc_ler on public.%I', t);
    execute format('drop policy if exists bvek_orc_inserir on public.%I', t);
    execute format('drop policy if exists bvek_orc_alterar on public.%I', t);
    execute format('drop policy if exists bvek_orc_apagar on public.%I', t);
    execute format('create policy bvek_orc_ler on public.%I for select to authenticated using (%s)', t, v);
    execute format('create policy bvek_orc_inserir on public.%I for insert to authenticated with check (%s)', t, v);
    execute format('create policy bvek_orc_alterar on public.%I for update to authenticated using (%s) with check (%s)', t, v, v);
    execute format('create policy bvek_orc_apagar on public.%I for delete to authenticated using (%s)', t, v);
  end loop;
end $$;

analyze public.orc_composicoes;
analyze public.orc_insumos;
analyze public.orc_composicao_itens;

-- conferência: índices criados e regras novas
select indexname as indice from pg_indexes
 where schemaname = 'public' and indexname in ('orc_composicoes_desc_trgm','orc_insumos_desc_trgm','orc_composicoes_lista_idx','orc_insumos_lista_idx')
union all
select 'regra ' || tablename || '.' || policyname from pg_policies
 where schemaname = 'public' and policyname = 'bvek_orc_ler';
