-- =====================================================================
-- CRM Grupo BVEK — v110: Sistema Financeiro em página própria (/financeiro)
--
-- Pedido do André (08/dez/2026): o Financeiro vira um sistema próprio, como
-- o /gestao (mesmo login, mesmo banco, mesma identidade visual), com:
--   • contas bancárias da Verde Brasilis: ASAAS, Itaú, Inter e Caixa
--   • livro caixa (entradas e saídas em ordem de data, saldo dia a dia)
--   • fluxo de caixa (realizado + previsto)
--   • contas a pagar e a receber + conciliação com o extrato
--   • extrato digitado, importado (OFX/CSV) ou puxado sozinho do ASAAS
--
-- Quem usa: Administrador e Administrativo (apagar: só Administrador).
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. CONTAS BANCÁRIAS
-- ---------------------------------------------------------------------
create table if not exists public.fin_contas (
  id                  uuid primary key default gen_random_uuid(),
  empresa_id          uuid references public.empresas(id) on delete set null,
  nome                text not null,                 -- ex.: Itaú Empresas
  banco               text,
  agencia             text,
  numero              text,
  tipo                text not null default 'corrente',  -- corrente · pagamentos · aplicacao · caixa
  saldo_inicial       numeric(14,2) not null default 0,  -- saldo no começo do dia abaixo
  data_saldo_inicial  date,
  integracao          text not null default 'manual',    -- manual · asaas
  saldo_banco         numeric(14,2),                     -- último saldo informado pelo banco (ASAAS / OFX)
  saldo_banco_em      timestamptz,
  cor                 text,
  ordem               integer not null default 0,
  ativo               boolean not null default true,
  observacoes         text,
  criado_em           timestamptz not null default now(),
  atualizado_em       timestamptz not null default now()
);
alter table public.fin_contas drop constraint if exists fin_contas_tipo_chk;
alter table public.fin_contas add constraint fin_contas_tipo_chk check (tipo in ('corrente','pagamentos','aplicacao','caixa'));
alter table public.fin_contas drop constraint if exists fin_contas_integ_chk;
alter table public.fin_contas add constraint fin_contas_integ_chk check (integracao in ('manual','asaas'));

-- as quatro contas da Verde Brasilis (decisão do André: todas da VB)
insert into public.fin_contas (empresa_id, nome, banco, tipo, integracao, cor, ordem)
select (select id from public.empresas where upper(sigla) = 'VB' limit 1), x.nome, x.banco, x.tipo, x.integ, x.cor, x.ordem
from (values
  ('ASAAS',         'Asaas',         'pagamentos', 'asaas',  '#1f6fd1', 1),
  ('Itaú Empresas', 'Itaú Unibanco', 'corrente',   'manual', '#ec7000', 2),
  ('Inter',         'Banco Inter',   'corrente',   'manual', '#ff7a00', 3),
  ('Caixa',         'Caixa Econômica Federal', 'corrente', 'manual', '#005ca9', 4)
) as x(nome, banco, tipo, integ, cor, ordem)
where not exists (select 1 from public.fin_contas c where lower(c.nome) = lower(x.nome));

-- ---------------------------------------------------------------------
-- 2. MOVIMENTOS (livro caixa = o que entrou e saiu de cada conta)
--    valor positivo = entrada · negativo = saída
-- ---------------------------------------------------------------------
create table if not exists public.fin_movimentos (
  id                uuid primary key default gen_random_uuid(),
  conta_id          uuid not null references public.fin_contas(id) on delete restrict,
  data              date not null,
  descricao         text not null,
  valor             numeric(14,2) not null,
  categoria         text,
  favorecido        text,                       -- cliente, fornecedor, pessoa
  cliente_id        uuid references public.clientes(id) on delete set null,
  projeto_id        uuid references public.projetos(id) on delete set null,
  documento         text,                       -- nº da nota, boleto, comprovante
  observacoes       text,
  origem            text not null default 'manual',  -- manual · ofx · csv · asaas · transferencia
  id_externo        text,                       -- FITID do OFX, id do ASAAS ou impressão digital da linha
  tipo_banco        text,                       -- tipo informado pelo banco (ex.: PAYMENT_RECEIVED)
  saldo_banco       numeric(14,2),              -- saldo depois do lançamento, quando o banco informa
  conciliado        boolean not null default false,
  conciliado_por    text,
  conciliado_em     timestamptz,
  vinculo_tipo      text,                       -- titulo · nota · pagamento · mensalidade · fatura
  vinculo_ref       text,                       -- id do que foi ligado
  transferencia_id  uuid,                       -- as duas pontas de uma transferência entre contas
  dados             jsonb,                      -- linha original do banco
  criado_por        text,
  criado_em         timestamptz not null default now(),
  atualizado_em     timestamptz not null default now()
);
alter table public.fin_movimentos drop constraint if exists fin_movimentos_origem_chk;
alter table public.fin_movimentos add constraint fin_movimentos_origem_chk check (origem in ('manual','ofx','csv','asaas','transferencia'));
-- a mesma linha do banco nunca entra duas vezes na mesma conta (linhas digitadas ficam com id_externo vazio)
alter table public.fin_movimentos drop constraint if exists fin_movimentos_ext_unq;
alter table public.fin_movimentos add constraint fin_movimentos_ext_unq unique (conta_id, id_externo);
create index if not exists fin_movimentos_conta_data_idx on public.fin_movimentos (conta_id, data);
create index if not exists fin_movimentos_data_idx on public.fin_movimentos (data);
create index if not exists fin_movimentos_conc_idx on public.fin_movimentos (conciliado);

-- ---------------------------------------------------------------------
-- 3. CONTAS A PAGAR E A RECEBER
--    • lançadas à mão (origem 'manual')
--    • ou a "baixa" do que já existe no CRM (origem nota / pagamento /
--      mensalidade / fatura, ref = id de lá): o que já vem do CRM não é
--      lançado de novo — aqui só fica registrado que foi pago/recebido.
-- ---------------------------------------------------------------------
create table if not exists public.fin_titulos (
  id             uuid primary key default gen_random_uuid(),
  tipo           text not null,                 -- pagar · receber
  origem         text not null default 'manual',
  ref            text,                          -- id do registro de origem no CRM
  descricao      text not null,
  favorecido     text,
  valor          numeric(14,2) not null,
  vencimento     date,
  competencia    date,
  categoria      text,
  conta_id       uuid references public.fin_contas(id) on delete set null,   -- conta prevista
  cliente_id     uuid references public.clientes(id) on delete set null,
  projeto_id     uuid references public.projetos(id) on delete set null,
  parcela        text,
  grupo_id       uuid,                          -- parcelas/repetições lançadas juntas
  situacao       text not null default 'aberto',-- aberto · pago · cancelado
  pago_em        date,
  valor_pago     numeric(14,2),
  movimento_id   uuid references public.fin_movimentos(id) on delete set null,
  observacoes    text,
  criado_por     text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
alter table public.fin_titulos drop constraint if exists fin_titulos_tipo_chk;
alter table public.fin_titulos add constraint fin_titulos_tipo_chk check (tipo in ('pagar','receber'));
alter table public.fin_titulos drop constraint if exists fin_titulos_sit_chk;
alter table public.fin_titulos add constraint fin_titulos_sit_chk check (situacao in ('aberto','pago','cancelado'));
alter table public.fin_titulos drop constraint if exists fin_titulos_origem_chk;
alter table public.fin_titulos add constraint fin_titulos_origem_chk check (origem in ('manual','nota','pagamento','mensalidade','fatura'));
create unique index if not exists fin_titulos_ref_unq on public.fin_titulos (origem, ref) where ref is not null;
create index if not exists fin_titulos_venc_idx on public.fin_titulos (situacao, vencimento);
create index if not exists fin_titulos_mov_idx on public.fin_titulos (movimento_id);

-- ---------------------------------------------------------------------
-- 4. CONFIGURAÇÃO (uma linha só) + segredo do agendamento (só o banco lê)
-- ---------------------------------------------------------------------
create table if not exists public.fin_config (
  id                   integer primary key default 1,
  inicio_controle      date,                     -- o que venceu antes desta data não aparece como "a pagar/receber"
  dia_venc_fatura      integer not null default 10,  -- dia do vencimento da fatura do cartão
  asaas_ativo          boolean not null default true,
  asaas_ultima_sync    timestamptz,
  asaas_ultimo_erro    text,
  asaas_ultimo_resumo  text,
  atualizado_em        timestamptz not null default now(),
  constraint fin_config_uma_linha check (id = 1)
);
insert into public.fin_config (id, inicio_controle) values (1, date_trunc('month', current_date)::date)
on conflict (id) do nothing;

create table if not exists public.fin_segredos (
  id          integer primary key default 1,
  token_cron  text not null default replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
  constraint fin_segredos_uma_linha check (id = 1)
);
insert into public.fin_segredos (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 5. REGRAS DE ACESSO
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['fin_contas','fin_movimentos','fin_titulos','fin_config'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format($p$create policy bvek_ler on public.%I for select to authenticated using (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_inserir on public.%I for insert to authenticated with check (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_alterar on public.%I for update to authenticated using (public.bvek_pode('{administrador,administrativo}'::text[])) with check (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_apagar on public.%I for delete to authenticated using (public.bvek_pode('{administrador}'::text[]))$p$, t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;
-- o segredo do agendamento: ninguém lê pelo site (sem regras = ninguém)
alter table public.fin_segredos enable row level security;
revoke all on public.fin_segredos from anon, authenticated;

-- ---------------------------------------------------------------------
-- 6. ASAAS: puxa o extrato sozinho a cada 3 horas (função "asaas")
--    A chave do ASAAS fica só nos segredos do Supabase (ASAAS_API_KEY).
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from cron.job where jobname = 'bvek-asaas-extrato') then
    perform cron.unschedule('bvek-asaas-extrato');
  end if;
  perform cron.schedule('bvek-asaas-extrato', '23 */3 * * *', $job$
    select net.http_post(
      url     := 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/asaas',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        -- chave pública (a mesma do index.html); a permissão real é o token abaixo
        'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtdXNlbmFzemdrcWtqandibHlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0MTIwNTMsImV4cCI6MjA5Nzk4ODA1M30.IU1Z9ddIUpktjHvWqrSZaEWuo4gbmZfrfmYJ_NoXbWs',
        'x-cron-token', (select token_cron from public.fin_segredos where id = 1)),
      body    := '{"acao":"sincronizar","automatico":true}'::jsonb,
      timeout_milliseconds := 120000);
  $job$);
end $$;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from public.fin_contas)                                   as contas_deve_ser_4,
       (select string_agg(nome || ' (' || integracao || ')', ', ' order by ordem) from public.fin_contas) as contas,
       (select count(*) from public.fin_config)                                   as config_deve_ser_1,
       (select count(*) from pg_policies where schemaname = 'public'
         and tablename in ('fin_contas','fin_movimentos','fin_titulos','fin_config')) as regras_deve_ser_16,
       (select count(*) from cron.job where jobname = 'bvek-asaas-extrato')        as agendamento_deve_ser_1;
