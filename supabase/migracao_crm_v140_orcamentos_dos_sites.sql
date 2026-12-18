-- =====================================================================
-- CRM v140: pedidos de orçamento dos sites das marcas
--
-- Os formulários de orçamento dos sites (Engekat, Verde Brasilis, BrasiLimp,
-- Kat Seguros e Grupo BVEK) mandam o pedido para a função "site-orcamento".
-- A função grava aqui e manda um e-mail para o comercial da marca.
--   * só o Administrador lê e altera (a tabela fica fechada para quem não tem login)
--   * nada é apagado pelo site; a função só insere
--   * limite de 200 pedidos por dia por marca (proteção contra robôs) — conferido na função
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

create table if not exists public.site_orcamentos (
  id            uuid primary key default gen_random_uuid(),
  criado_em     timestamptz not null default now(),
  marca         text not null,
  nome          text,
  cargo         text,
  empresa       text,
  email         text,
  telefone      text,
  servico       text,
  local         text,
  mensagem      text,
  pagina        text,
  origem        text,
  utm           jsonb not null default '{}'::jsonb,
  email_enviado boolean not null default false,
  erro_email    text,
  situacao      text not null default 'novo',
  observacao    text
);

alter table public.site_orcamentos drop constraint if exists site_orcamentos_marca_chk;
alter table public.site_orcamentos add constraint site_orcamentos_marca_chk
  check (marca in ('engekat','verdebrasilis','brasilimp','katseguros','bvek'));
alter table public.site_orcamentos drop constraint if exists site_orcamentos_situacao_chk;
alter table public.site_orcamentos add constraint site_orcamentos_situacao_chk
  check (situacao in ('novo','em_contato','virou_proposta','descartado'));

create index if not exists site_orcamentos_criado_idx on public.site_orcamentos (criado_em desc);
create index if not exists site_orcamentos_marca_dia_idx on public.site_orcamentos (marca, criado_em);

alter table public.site_orcamentos enable row level security;
drop policy if exists bvek_ler on public.site_orcamentos;
drop policy if exists bvek_alterar on public.site_orcamentos;
create policy bvek_ler on public.site_orcamentos for select to authenticated
  using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.site_orcamentos for update to authenticated
  using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
grant select, update on public.site_orcamentos to authenticated;
revoke all on public.site_orcamentos from anon;

-- Conferência: deve aparecer a tabela com "ok = true" e o total de pedidos (0 no começo)
select 'tabela site_orcamentos' as item,
       exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'site_orcamentos') as ok,
       (select count(*) from public.site_orcamentos) as pedidos;
