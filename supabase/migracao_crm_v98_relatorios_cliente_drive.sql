-- =====================================================================
-- CRM Grupo BVEK — migração v98 (02/12/2026)
-- RELATÓRIOS DO CLIENTE RECEBIDOS PELO GOOGLE DRIVE
--
-- Alguns clientes mandam relatórios do serviço por uma pasta compartilhada
-- do Google Drive (o primeiro é o SESC FAZENDINHA, C071, contrato
-- C071-0016, pasta compartilhada com fazendinha.grupobvek@gmail.com).
--
-- Como funciona:
--   1. Um script do Google (Apps Script), instalado na conta Gmail que recebe
--      a pasta, olha a pasta a cada 15 minutos.
--   2. Arquivo novo → o script manda para a função "relatorios-drive" do
--      Supabase, que copia para a pasta do contrato no SharePoint
--      (site da empresa executora, X0.2_PROJETOS/C###-NNNN …/subpasta) e
--      grava uma linha em relatorios_cliente.
--   3. Os administradores veem o aviso no CRM (faixa no topo, ficha do
--      cliente) e no celular/computador (mesmo aviso da função "push").
--
--   • relatorios_integracoes = uma linha por pasta do Drive (cliente, contrato,
--                              subpasta no SharePoint, código secreto do script)
--   • relatorios_cliente     = um registro por arquivo (drive_id único: o mesmo
--                              arquivo nunca entra duas vezes)
--
-- Só o Administrador vê. Quem grava os relatórios é só a função (chave de serviço).
-- Pode rodar mais de uma vez. Nada é apagado.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 1. Integrações (uma por pasta compartilhada do Drive)
-- ---------------------------------------------------------------------
create table if not exists public.relatorios_integracoes (
  id                uuid primary key default gen_random_uuid(),
  cliente_id        uuid not null references public.clientes(id),
  projeto_id        uuid references public.projetos(id) on delete set null,  -- contrato: define a pasta no SharePoint
  nome              text not null default 'Relatório semanal',
  conta_google      text,                                   -- conta Gmail que recebe a pasta
  pasta_drive       text,                                   -- link (ou ID) da pasta compartilhada no Drive
  subpasta_sp       text not null default 'RELATORIOS DO CLIENTE', -- dentro da pasta do contrato ('' = direto na pasta)
  token             text not null unique default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')),
  ativo             boolean not null default true,
  notificar         boolean not null default true,          -- aviso no celular/computador dos administradores
  ultimo_contato_em timestamptz,                            -- última vez que o script verificou a pasta
  ultimo_erro       text,
  ultimo_erro_em    timestamptz,
  criado_em         timestamptz not null default now(),
  atualizado_em     timestamptz not null default now()
);
create index if not exists relatorios_integracoes_cliente_idx on public.relatorios_integracoes (cliente_id);

alter table public.relatorios_integracoes enable row level security;
drop policy if exists bvek_ler     on public.relatorios_integracoes;
drop policy if exists bvek_incluir on public.relatorios_integracoes;
drop policy if exists bvek_alterar on public.relatorios_integracoes;
create policy bvek_ler     on public.relatorios_integracoes for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_incluir on public.relatorios_integracoes for insert to authenticated with check (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.relatorios_integracoes for update to authenticated
  using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
grant select, insert, update on public.relatorios_integracoes to authenticated;
revoke all on public.relatorios_integracoes from anon;

-- ---------------------------------------------------------------------
-- 2. Relatórios recebidos (um por arquivo do Drive)
-- ---------------------------------------------------------------------
create table if not exists public.relatorios_cliente (
  id             uuid primary key default gen_random_uuid(),
  integracao_id  uuid references public.relatorios_integracoes(id) on delete set null,
  cliente_id     uuid not null references public.clientes(id),
  projeto_id     uuid references public.projetos(id) on delete set null,
  drive_id       text not null unique,                      -- identificação do arquivo no Google Drive
  nome           text not null,                             -- nome do arquivo (como o cliente mandou)
  mime           text,
  tamanho        bigint,
  drive_link     text,
  drive_pasta    text,                                      -- subpasta dentro da pasta do Drive, se houver
  enviado_em     timestamptz,                               -- quando o cliente subiu no Drive
  recebido_em    timestamptz not null default now(),        -- quando o CRM pegou
  sp_url         text,                                      -- cópia no SharePoint
  sp_caminho     text,
  lido_em        timestamptz,
  lido_por       text
);
create index if not exists relatorios_cliente_cliente_idx on public.relatorios_cliente (cliente_id, enviado_em desc);
create index if not exists relatorios_cliente_nao_lidos_idx on public.relatorios_cliente (recebido_em) where lido_em is null;

alter table public.relatorios_cliente enable row level security;
drop policy if exists bvek_ler     on public.relatorios_cliente;
drop policy if exists bvek_alterar on public.relatorios_cliente;
create policy bvek_ler     on public.relatorios_cliente for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.relatorios_cliente for update to authenticated
  using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
grant select, update on public.relatorios_cliente to authenticated;
revoke all on public.relatorios_cliente from anon;

-- ---------------------------------------------------------------------
-- 3. Primeira integração: SESC FAZENDINHA (C071) · contrato C071-0016
-- ---------------------------------------------------------------------
insert into public.relatorios_integracoes (cliente_id, projeto_id, nome, conta_google)
select c.id, p.id, 'Relatório semanal (Google Drive)', 'fazendinha.grupobvek@gmail.com'
from public.clientes c
left join public.projetos p on p.codigo = 'C071-0016'
where c.codigo = 'C071'
  and not exists (select 1 from public.relatorios_integracoes i where i.cliente_id = c.id);

commit;

-- Conferência: deve aparecer 1 linha do SESC FAZENDINHA com o contrato C071-0016
select c.codigo as cliente, c.nome, p.codigo as contrato, p.nome as contrato_nome,
       i.conta_google, i.subpasta_sp, i.ativo,
       (select count(*) from public.relatorios_cliente r where r.integracao_id = i.id) as relatorios
from public.relatorios_integracoes i
join public.clientes c on c.id = i.cliente_id
left join public.projetos p on p.id = i.projeto_id
order by c.codigo;
