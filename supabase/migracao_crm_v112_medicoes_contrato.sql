-- =====================================================================
-- CRM Grupo BVEK — v112: Medição por etapa (boletim de medição)
--
-- Ideia trazida do Mais Controle (08/dez/2026), adaptada ao CRM:
-- cada contrato tem as suas medições (nº 01, 02…), com o percentual
-- executado de cada item da proposta no período. O valor medido vira a
-- nota fiscal; o acumulado mostra quanto já foi executado e o saldo.
-- Só o Administrador (tem valores da proposta).
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

create table if not exists public.medicoes (
  id             uuid primary key default gen_random_uuid(),
  projeto_id     uuid not null references public.projetos(id) on delete cascade,
  card_id        uuid references public.cards(id) on delete set null,   -- proposta usada como base
  numero         integer not null,                                      -- 1, 2, 3… por contrato
  periodo_ini    date,
  periodo_fim    date,
  itens          jsonb not null default '[]'::jsonb,  -- [{k, item, etapa, descricao, unidade, qtd, vt, perc, valor}]
  valor          numeric(14,2) not null default 0,    -- valor medido neste boletim
  situacao       text not null default 'rascunho',    -- rascunho · enviada · aprovada · faturada
  nota_id        uuid references public.notas_fiscais(id) on delete set null,
  observacoes    text,
  criado_por     text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
alter table public.medicoes drop constraint if exists medicoes_sit_chk;
alter table public.medicoes add constraint medicoes_sit_chk check (situacao in ('rascunho','enviada','aprovada','faturada'));
create unique index if not exists medicoes_num_unq on public.medicoes (projeto_id, numero);

alter table public.medicoes enable row level security;
drop policy if exists bvek_ler     on public.medicoes;
drop policy if exists bvek_inserir on public.medicoes;
drop policy if exists bvek_alterar on public.medicoes;
drop policy if exists bvek_apagar  on public.medicoes;
create policy bvek_ler     on public.medicoes for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_inserir on public.medicoes for insert to authenticated with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.medicoes for update to authenticated using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_apagar  on public.medicoes for delete to authenticated using (public.bvek_pode('{administrador}'::text[]));
revoke all on public.medicoes from anon;
grant select, insert, update, delete on public.medicoes to authenticated;

-- Conferência
select (select count(*) from information_schema.tables where table_schema = 'public' and table_name = 'medicoes') as tabela_deve_ser_1,
       (select count(*) from pg_policies where tablename = 'medicoes')                                          as regras_deve_ser_4;
