-- =====================================================================
-- CRM Grupo BVEK — migração v115: bases do orçamento (SINAPI e Própria)
-- e orçamento por etapas na proposta
--
-- Pedido do André (09/dez/2026), inspirado no orçamento do Mais Controle:
--   * catálogo de INSUMOS e COMPOSIÇÕES (custo por unidade de serviço,
--     com coeficientes e divisão em mão de obra, material, equipamento e outros);
--   * base SINAPI do RJ, com e sem desoneração, atualizada todo mês pelo CRM
--     (função "sinapi" baixa o pacote da Caixa; o CRM lê e grava aqui);
--   * base Própria (a do Grupo, copiada do Mais Controle — os preços vêm num
--     arquivo SQL à parte, fora do GitHub, porque o repositório é público);
--   * orçamento por etapas guardado na proposta (cards.orcamento).
--
-- Quem vê e mexe: Administrador e Administrativo (as propostas continuam só
-- do Administrador).
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- =====================================================================

begin;

create table if not exists public.orc_insumos (
  id            uuid primary key default gen_random_uuid(),
  base          text not null default 'propria',     -- sinapi · propria
  codigo        text not null,
  descricao     text not null,
  unidade       text,
  grupo         text not null default 'material',    -- mao_obra · material · equipamento · outros
  classe        text,                                -- classificação original (SINAPI)
  preco_nd      numeric(14,4),                       -- sem desoneração
  preco_d       numeric(14,4),                       -- com desoneração
  origem_preco  text,                                -- C (coletado) · CR (coef. de representatividade)
  uf            text not null default 'RJ',
  mes_ref       text,                                -- AAAA-MM (SINAPI)
  observacoes   text,
  ativo         boolean not null default true,
  criado_por    text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
alter table public.orc_insumos drop constraint if exists orc_insumos_base_chk;
alter table public.orc_insumos add constraint orc_insumos_base_chk check (base in ('sinapi','propria'));
alter table public.orc_insumos drop constraint if exists orc_insumos_grupo_chk;
alter table public.orc_insumos add constraint orc_insumos_grupo_chk check (grupo in ('mao_obra','material','equipamento','outros'));
create unique index if not exists orc_insumos_base_codigo_unq on public.orc_insumos (base, codigo);
create index if not exists orc_insumos_desc_idx on public.orc_insumos using gin (to_tsvector('portuguese', descricao));

create table if not exists public.orc_composicoes (
  id            uuid primary key default gen_random_uuid(),
  base          text not null default 'propria',     -- sinapi · propria
  codigo        text not null,
  descricao     text not null,
  unidade       text,
  tipo          text,                                -- grupo/tipo (ex.: Pavimentação, Serviços Preliminares)
  descricao_detalhada text,
  -- custo por unidade, sem desoneração (nd) e com desoneração (d), e a divisão de cada um
  custo_nd numeric(14,4), mo_nd numeric(14,4), mat_nd numeric(14,4), eq_nd numeric(14,4), out_nd numeric(14,4),
  custo_d  numeric(14,4), mo_d  numeric(14,4), mat_d  numeric(14,4), eq_d  numeric(14,4), out_d  numeric(14,4),
  situacao      text,                                -- SINAPI: COM CUSTO / SEM CUSTO / EM ESTUDO
  uf            text not null default 'RJ',
  mes_ref       text,
  ativo         boolean not null default true,
  criado_por    text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
alter table public.orc_composicoes drop constraint if exists orc_composicoes_base_chk;
alter table public.orc_composicoes add constraint orc_composicoes_base_chk check (base in ('sinapi','propria'));
create unique index if not exists orc_composicoes_base_codigo_unq on public.orc_composicoes (base, codigo);
create index if not exists orc_composicoes_desc_idx on public.orc_composicoes using gin (to_tsvector('portuguese', descricao));

-- itens de cada composição (insumo ou outra composição) com o coeficiente
create table if not exists public.orc_composicao_itens (
  id            uuid primary key default gen_random_uuid(),
  composicao_id uuid not null references public.orc_composicoes(id) on delete cascade,
  tipo          text not null,                       -- insumo · composicao
  item_base     text not null default 'sinapi',
  item_codigo   text not null,
  descricao     text,
  unidade       text,
  coeficiente   numeric(18,8) not null default 0,
  ordem         integer not null default 0,
  mes_ref       text,                                -- SINAPI: mês em que veio (os de meses antigos saem na importação)
  criado_em     timestamptz not null default now()
);
alter table public.orc_composicao_itens drop constraint if exists orc_comp_itens_tipo_chk;
alter table public.orc_composicao_itens add constraint orc_comp_itens_tipo_chk check (tipo in ('insumo','composicao'));
create unique index if not exists orc_comp_itens_unq on public.orc_composicao_itens (composicao_id, tipo, item_base, item_codigo);
create index if not exists orc_comp_itens_comp_idx on public.orc_composicao_itens (composicao_id, ordem);

-- histórico das importações da SINAPI (uma linha por mês)
create table if not exists public.orc_sinapi_importacoes (
  mes_ref       text primary key,                    -- AAAA-MM
  uf            text not null default 'RJ',
  insumos       integer,
  composicoes   integer,
  itens         integer,
  situacao      text not null default 'em_andamento', -- em_andamento · concluida · erro
  erro          text,
  por           text,
  iniciada_em   timestamptz not null default now(),
  concluida_em  timestamptz
);

-- orçamento por etapas guardado na proposta
alter table public.cards add column if not exists orcamento jsonb;

-- ---------------------------------------------------------------------
-- SEGURANÇA: Administrador e Administrativo
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['orc_insumos','orc_composicoes','orc_composicao_itens','orc_sinapi_importacoes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_orc_ler on public.%I', t);
    execute format('drop policy if exists bvek_orc_inserir on public.%I', t);
    execute format('drop policy if exists bvek_orc_alterar on public.%I', t);
    execute format('drop policy if exists bvek_orc_apagar on public.%I', t);
    execute format('create policy bvek_orc_ler on public.%I for select to authenticated using (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('create policy bvek_orc_inserir on public.%I for insert to authenticated with check (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('create policy bvek_orc_alterar on public.%I for update to authenticated using (public.bvek_pode(''{administrador,administrativo}''::text[])) with check (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('create policy bvek_orc_apagar on public.%I for delete to authenticated using (public.bvek_pode(''{administrador,administrativo}''::text[]))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- o orçamento da proposta tem custos e preços: escondido como a composição
create or replace function public.bvek_proteger_valores() returns void
language plpgsql security definer set search_path = public as $$
declare r record; v_cols text;
begin
  for r in select * from (values
    ('cards',                 array['valor_estimado','composicao','orcamento']),
    ('itens_proposta',        array['valor_unitario','valor_total']),
    ('contratos_recorrentes', array['valor_mensal','custo_mensal'])
  ) as t(tabela, ocultas)
  loop
    execute format('revoke select on public.%I from anon, authenticated', r.tabela);
    select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into v_cols
      from information_schema.columns
     where table_schema = 'public' and table_name = r.tabela and column_name <> all(r.ocultas);
    execute format('grant select (%s) on public.%I to authenticated', v_cols, r.tabela);
  end loop;
end $$;
revoke all on function public.bvek_proteger_valores() from public, anon, authenticated;

commit;

select public.bvek_proteger_valores();

-- conferência
select 'orc_insumos' as tabela, count(*) as linhas from public.orc_insumos
union all select 'orc_composicoes', count(*) from public.orc_composicoes
union all select 'orc_composicao_itens', count(*) from public.orc_composicao_itens
union all select 'orc_sinapi_importacoes', count(*) from public.orc_sinapi_importacoes
union all select 'cards.orcamento (coluna)', count(*) from information_schema.columns
           where table_schema = 'public' and table_name = 'cards' and column_name = 'orcamento';
