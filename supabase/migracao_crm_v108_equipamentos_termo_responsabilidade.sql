-- =====================================================================
-- CRM v108: Equipamentos com o funcionário + termo de responsabilidade
-- =====================================================================
-- Ficha do funcionário → aba Equipamentos: notebook, celular, tablet,
-- veículo, cartão corporativo, chip, ferramenta… entregues ao funcionário.
-- O bem pode vir do Inventário (inventario_item_id), de um cartão já
-- cadastrado em Saídas (cartao_id) ou ser digitado na hora.
-- Cada entrega (mesmo funcionário e mesmo dia) gera um termo de
-- responsabilidade; cada devolução gera um termo de devolução.
-- Do cartão guardamos só os 4 últimos dígitos (nunca o número inteiro).
-- Pode rodar mais de uma vez.
-- =====================================================================

create table if not exists public.equipamento_cautelas (
  id                     uuid primary key default gen_random_uuid(),
  funcionario_id         uuid not null references public.funcionarios(id) on delete cascade,
  tipo                   text not null default 'outro',
  descricao              text not null,
  marca_modelo           text,
  identificacao          text,          -- nº de série, IMEI, placa, final do cartão
  acessorios             text,          -- carregador, capa, chip, documento do veículo…
  estado_entrega         text,          -- novo, bom estado, com marcas de uso…
  valor                  numeric(14,2), -- valor de referência (opcional)
  inventario_item_id     uuid references public.inventario_itens(id) on delete set null,
  cartao_id              uuid references public.cartoes(id) on delete set null,
  entregue_em            date not null default current_date,
  observacoes            text,
  documento_id           uuid references public.documentos(id) on delete set null,  -- termo de responsabilidade
  devolvido_em           date,
  estado_devolucao       text,          -- bom, com_avaria, nao_devolvido
  obs_devolucao          text,
  documento_devolucao_id uuid references public.documentos(id) on delete set null,  -- termo de devolução
  criado_por             text,
  criado_em              timestamptz not null default now(),
  atualizado_em          timestamptz not null default now()
);
alter table public.equipamento_cautelas drop constraint if exists equip_cautela_tipo_chk;
alter table public.equipamento_cautelas add constraint equip_cautela_tipo_chk
  check (tipo in ('notebook','celular','tablet','veiculo','cartao','chip','ferramenta','outro'));
alter table public.equipamento_cautelas drop constraint if exists equip_cautela_dev_chk;
alter table public.equipamento_cautelas add constraint equip_cautela_dev_chk
  check (estado_devolucao is null or estado_devolucao in ('bom','com_avaria','nao_devolvido'));
create index if not exists equip_cautela_func_idx on public.equipamento_cautelas (funcionario_id, entregue_em desc);
create index if not exists equip_cautela_inv_idx on public.equipamento_cautelas (inventario_item_id);

-- Segurança: mesmo padrão das entregas de uniformes
alter table public.equipamento_cautelas enable row level security;
drop policy if exists bvek_ler on public.equipamento_cautelas;
drop policy if exists bvek_inserir on public.equipamento_cautelas;
drop policy if exists bvek_alterar on public.equipamento_cautelas;
drop policy if exists bvek_apagar on public.equipamento_cautelas;
create policy bvek_ler on public.equipamento_cautelas for select to authenticated
  using (public.bvek_pode('{administrador,administrativo,contabilidade}'::text[]));
create policy bvek_inserir on public.equipamento_cautelas for insert to authenticated
  with check (public.bvek_pode('{administrador,administrativo}'::text[]));
create policy bvek_alterar on public.equipamento_cautelas for update to authenticated
  using (public.bvek_pode('{administrador,administrativo}'::text[]))
  with check (public.bvek_pode('{administrador,administrativo}'::text[]));
create policy bvek_apagar on public.equipamento_cautelas for delete to authenticated
  using (public.bvek_pode('{administrador,administrativo}'::text[]));
grant select, insert, update, delete on public.equipamento_cautelas to authenticated;
revoke all on public.equipamento_cautelas from anon;

-- Tipos de documento dos termos (vão para Documentos do funcionário)
insert into public.tipos_documento (nome, categoria, orgao, validade_dias, dias_aviso, ordem)
values ('Termo de responsabilidade de equipamentos', 'funcionario', 'RH', null, 0, 210),
       ('Termo de devolução de equipamentos',        'funcionario', 'RH', null, 0, 211)
on conflict (nome) do nothing;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'tabela equipamento_cautelas' as item, (to_regclass('public.equipamento_cautelas') is not null)::text as resultado
union all select 'tipos de documento dos termos (deve ser 2)',
       (select count(*) from public.tipos_documento where nome in ('Termo de responsabilidade de equipamentos','Termo de devolução de equipamentos'))::text
union all select 'equipamentos com funcionários hoje',
       (select count(*) from public.equipamento_cautelas where devolvido_em is null)::text;
