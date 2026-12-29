-- =====================================================================
-- CRM v152: controle das medições (recebimento e cobrança) no funil
-- Pedido do André (29/dez/2026): serviços de 1 mês a 1 ano são recebidos com
-- adiantamento para mobilização + medições semanais, quinzenais ou mensais.
--
-- Decisões dele:
--   • o adiantamento fica separado: num contrato de 100 com 20 adiantados, as
--     medições somam 80;
--   • botão "Medições" no topo do funil + aviso no card da proposta;
--   • o CRM avisa e deixa a mensagem de cobrança pronta; alguém confere e envia;
--   • só o Administrador vê;
--   • o prazo de recebimento começa a contar na emissão da nota.
--
-- Rodar DEPOIS da v150 e da v151. Nada é apagado. Pode rodar mais de uma vez.
-- =====================================================================
begin;
do $$ begin
  if to_regclass('public.recebimentos_proposta') is null then raise exception 'Rode antes a migração v150 (migracao_crm_v150_a_receber_recebimentos.sql).'; end if;
  if to_regclass('public.notas_email') is null then raise exception 'Rode antes a migração v151 (migracao_crm_v151_nota_email_ordem_compra_obras.sql).'; end if;
end $$;

-- 1. Campos novos --------------------------------------------------------------
alter table public.medicoes add column if not exists adiantamento numeric(14,2) not null default 0; -- recebido à parte, fora das medições
alter table public.medicoes add column if not exists enviada_em  date;                              -- foi ao cliente
alter table public.medicoes add column if not exists aprovada_em date;
alter table public.recebimentos_proposta add column if not exists medir_em   date;                  -- quando fechar a medição
alter table public.recebimentos_proposta add column if not exists prazo_dias integer;               -- dias para pagar depois da nota
alter table public.recebimentos_proposta add column if not exists medicao_id uuid references public.medicoes(id) on delete set null;
create unique index if not exists receb_medicao_unq on public.recebimentos_proposta (medicao_id) where medicao_id is not null;

-- 2. Cobranças feitas (histórico) ------------------------------------------------
create table if not exists public.medicoes_cobrancas (
  id         uuid primary key default gen_random_uuid(),
  projeto_id uuid references public.projetos(id) on delete cascade,
  card_id    uuid references public.cards(id) on delete cascade,
  receb_id   uuid references public.recebimentos_proposta(id) on delete set null,
  medicao_id uuid references public.medicoes(id) on delete set null,
  nota_id    uuid references public.notas_fiscais(id) on delete set null,
  tipo       text not null,                    -- aprovacao · pagamento
  canal      text not null,                    -- email · whatsapp · outro
  para       text,
  mensagem   text,
  feita_em   timestamptz not null default now(),
  feita_por  text
);
alter table public.medicoes_cobrancas drop constraint if exists medcob_tipo_chk;
alter table public.medicoes_cobrancas add constraint medcob_tipo_chk check (tipo in ('aprovacao','pagamento') and canal in ('email','whatsapp','outro'));
create index if not exists medcob_receb_idx on public.medicoes_cobrancas (receb_id);
create index if not exists medcob_med_idx   on public.medicoes_cobrancas (medicao_id);
alter table public.medicoes_cobrancas enable row level security;
revoke all on public.medicoes_cobrancas from anon;
grant select, insert, update, delete on public.medicoes_cobrancas to authenticated;
drop policy if exists bvek_ler     on public.medicoes_cobrancas;
drop policy if exists bvek_inserir on public.medicoes_cobrancas;
drop policy if exists bvek_alterar on public.medicoes_cobrancas;
drop policy if exists bvek_apagar  on public.medicoes_cobrancas;
create policy bvek_ler     on public.medicoes_cobrancas for select to authenticated using ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_inserir on public.medicoes_cobrancas for insert to authenticated with check ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_alterar on public.medicoes_cobrancas for update to authenticated using ((select public.bvek_pode('{administrador}'::text[]))) with check ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_apagar  on public.medicoes_cobrancas for delete to authenticated using ((select public.bvek_pode('{administrador}'::text[])));
drop policy if exists bvek_cfin_trava_inc on public.medicoes_cobrancas;
drop policy if exists bvek_cfin_trava_alt on public.medicoes_cobrancas;
drop policy if exists bvek_cfin_trava_apa on public.medicoes_cobrancas;
create policy bvek_cfin_trava_inc on public.medicoes_cobrancas as restrictive for insert to authenticated with check (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
create policy bvek_cfin_trava_alt on public.medicoes_cobrancas as restrictive for update to authenticated using (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
create policy bvek_cfin_trava_apa on public.medicoes_cobrancas as restrictive for delete to authenticated using (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
drop trigger if exists bvek_cfin_so_consulta on public.medicoes_cobrancas;
create trigger bvek_cfin_so_consulta before insert or update or delete on public.medicoes_cobrancas
  for each statement execute function public.bvek_cfin_so_consulta();

-- 3. Datas de envio e aprovação da medição ----------------------------------------
create or replace function public.bvek_medicao_antes() returns trigger
language plpgsql as $$
declare v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  -- a nota saiu (cancelada, excluída ou trocada): volta a esperar nota
  if tg_op = 'UPDATE' and old.nota_id is not null and new.nota_id is null and new.situacao = 'faturada' then new.situacao := 'aprovada'; end if;
  if new.situacao = 'rascunho' then new.enviada_em := null; new.aprovada_em := null;
  elsif new.situacao = 'enviada' then new.enviada_em := coalesce(new.enviada_em, v_hoje); new.aprovada_em := null;
  elsif new.situacao = 'aprovada' then new.enviada_em := coalesce(new.enviada_em, v_hoje); new.aprovada_em := coalesce(new.aprovada_em, v_hoje);
  end if;
  return new;
end $$;
drop trigger if exists medicao_antes on public.medicoes;
create trigger medicao_antes before insert or update on public.medicoes for each row execute function public.bvek_medicao_antes();

-- 4. Medição ↔ recebimento previsto -------------------------------------------------
-- A medição ocupa o próximo recebimento "por medição" da proposta. Quando vai ao
-- cliente, o previsto passa a ser o valor medido e a diferença vai para as próximas.
create or replace function public.bvek_medicao_receb(p_med uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.medicoes; c public.cards; r public.recebimentos_proposta; o record; d numeric; t numeric; v_prazo int; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  select * into m from public.medicoes where id = p_med;
  if not found or m.card_id is null or (m.situacao = 'faturada' and m.nota_id is null) then return; end if;
  select * into c from public.cards where id = m.card_id;
  if not found or c.etapa not in ('fechada','a_receber','concluida') or exists (select 1 from public.contratos_recorrentes k where k.card_id = c.id) then return; end if;

  select * into r from public.recebimentos_proposta where medicao_id = m.id;
  if not found and m.nota_id is not null then -- a nota já estava ligada a um recebimento desta proposta
    select * into r from public.recebimentos_proposta where card_id = c.id and nota_id = m.nota_id and medicao_id is null and forma = 'medicao' order by ordem limit 1;
  end if;
  if r.id is null then
    select * into r from public.recebimentos_proposta
     where card_id = c.id and forma = 'medicao' and medicao_id is null and nota_id is null and situacao = 'prevista'
     order by coalesce(medir_em, vencimento) nulls last, ordem limit 1;
  end if;
  if r.id is null then
    -- proposta sem nenhuma programação: não inventa; programação já toda usada: acrescenta esta medição
    if m.valor <= 0 or m.situacao = 'rascunho' or not exists (select 1 from public.recebimentos_proposta where card_id = c.id and forma = 'medicao') then return; end if;
    insert into public.recebimentos_proposta (card_id, ordem, descricao, forma, valor, medicao_id, criado_por)
    values (c.id, (select max(ordem) + 1 from public.recebimentos_proposta where card_id = c.id), 'Medição ' || lpad(m.numero::text, 2, '0'), 'medicao', m.valor, m.id, m.criado_por) returning * into r;
  end if;
  if r.medicao_id is distinct from m.id then
    update public.recebimentos_proposta set medicao_id = m.id, descricao = 'Medição ' || lpad(m.numero::text, 2, '0'), atualizado_em = now() where id = r.id returning * into r;
  end if;

  -- a nota foi ligada pela medição: tira de outro recebimento que o banco tenha escolhido pelo valor
  if m.nota_id is not null and r.nota_id is distinct from m.nota_id then
    if (select count(*) from public.recebimentos_proposta where nota_id = m.nota_id) = 1 then
      update public.recebimentos_proposta set nota_id = null, atualizado_em = now() where nota_id = m.nota_id and id <> r.id;
    end if;
    if not exists (select 1 from public.recebimentos_proposta where nota_id = m.nota_id) then
      update public.recebimentos_proposta set nota_id = m.nota_id, atualizado_em = now() where id = r.id;
    end if;
    return;
  end if;
  if r.nota_id is not null or r.situacao <> 'prevista' or m.situacao not in ('enviada','aprovada') or m.valor <= 0 then return; end if;

  v_prazo := coalesce(r.prazo_dias, case when c.pagamento->>'dias' ~ '^[0-9]{1,3}$' then (c.pagamento->>'dias')::int end, 30);
  d := r.valor - m.valor;
  update public.recebimentos_proposta set valor = m.valor, percentual = case when d = 0 then percentual end, medir_em = coalesce(m.periodo_fim, medir_em),
         prazo_dias = v_prazo, vencimento = greatest(coalesce(m.periodo_fim, v_hoje), v_hoje) + v_prazo, atualizado_em = now() where id = r.id;
  if d = 0 then return; end if;
  for o in select id, valor from public.recebimentos_proposta
            where card_id = c.id and forma = 'medicao' and medicao_id is null and nota_id is null and situacao = 'prevista'
            order by coalesce(medir_em, vencimento) desc nulls first, ordem desc loop
    if d > 0 then
      update public.recebimentos_proposta set valor = valor + d, percentual = null, atualizado_em = now() where id = o.id; d := 0;
    else
      t := least(o.valor, -d);
      if t >= o.valor then delete from public.recebimentos_proposta where id = o.id;
      else update public.recebimentos_proposta set valor = valor - t, percentual = null, atualizado_em = now() where id = o.id; end if;
      d := d + t;
    end if;
    exit when d = 0;
  end loop;
  if d > 0 then
    insert into public.recebimentos_proposta (card_id, ordem, descricao, forma, valor, prazo_dias, criado_por)
    values (c.id, (select max(ordem) + 1 from public.recebimentos_proposta where card_id = c.id), 'Saldo a medir', 'medicao', d, v_prazo, m.criado_por);
  end if;
end $$;
revoke all on function public.bvek_medicao_receb(uuid) from public, anon, authenticated;

create or replace function public.bvek_medicao_depois() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform public.bvek_medicao_receb(new.id); return null; end $$;
drop trigger if exists medicao_depois on public.medicoes;
create trigger medicao_depois after insert or update of valor, situacao, nota_id, card_id, periodo_fim on public.medicoes
  for each row execute function public.bvek_medicao_depois();

-- a nota ligada ao recebimento (pelo valor, pelo e-mail ou à mão) fatura a medição
create or replace function public.bvek_receb_medicao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.medicao_id is null then return null; end if;
  if new.nota_id is not null then
    update public.medicoes set nota_id = new.nota_id, situacao = 'faturada', atualizado_em = now()
     where id = new.medicao_id and (nota_id is distinct from new.nota_id or situacao <> 'faturada');
  elsif tg_op = 'UPDATE' and old.nota_id is not null then
    update public.medicoes set nota_id = null, atualizado_em = now() where id = new.medicao_id and nota_id = old.nota_id;
  end if;
  return null;
end $$;
drop trigger if exists receb_medicao on public.recebimentos_proposta;
create trigger receb_medicao after insert or update of nota_id, medicao_id on public.recebimentos_proposta
  for each row execute function public.bvek_receb_medicao();

-- nota cancelada: a medição volta a esperar nota (também em contrato sem proposta)
create or replace function public.bvek_nota_cancelada_med() returns trigger
language plpgsql security definer set search_path = public as $$
begin update public.medicoes set nota_id = null, atualizado_em = now() where nota_id = new.id; return null; end $$;
drop trigger if exists nota_cancelada_med on public.notas_fiscais;
create trigger nota_cancelada_med after update of situacao on public.notas_fiscais
  for each row when (new.situacao = 'cancelada') execute function public.bvek_nota_cancelada_med();

-- a nota procura primeiro a medição já feita; depois o recebimento de mesmo valor que vence antes
create or replace function public.bvek_receb_ligar(p_nota uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n public.notas_fiscais; v uuid;
begin
  select * into n from public.notas_fiscais where id = p_nota;
  if not found or n.situacao = 'cancelada' or n.projeto_id is null
     or exists (select 1 from public.recebimentos_proposta where nota_id = p_nota) then return; end if;
  select r.id into v from public.recebimentos_proposta r join public.cards c on c.id = r.card_id
   where c.projeto_id = n.projeto_id and c.etapa in ('fechada','a_receber','concluida')
     and r.nota_id is null and abs(r.valor - n.valor) < 0.01
   order by (r.medicao_id is not null) desc, r.vencimento nulls last, r.ordem limit 1;
  if v is not null then update public.recebimentos_proposta set nota_id = p_nota, atualizado_em = now() where id = v; end if;
end $$;
revoke all on function public.bvek_receb_ligar(uuid) from public, anon, authenticated;

-- 5. Gravação da lista (v150) com a data de medir e o prazo ---------------------------
create or replace function public.bvek_receb_salvar(p_card uuid, p_itens jsonb, p_por text default null) returns void
language plpgsql security definer set search_path = public as $$
declare n record;
begin
  if not public.bvek_pode('{administrador}'::text[]) then raise exception 'Só o Administrador altera os recebimentos.'; end if;
  if not exists (select 1 from public.cards where id = p_card and etapa in ('fechada','a_receber','concluida')) then
    raise exception 'A proposta precisa estar em Fechadas, A receber ou Concluídas.'; end if;
  delete from public.recebimentos_proposta r where r.card_id = p_card and r.situacao = 'prevista'
     and not exists (select 1 from jsonb_array_elements(p_itens) i where i->>'id' = r.id::text);
  update public.recebimentos_proposta r
     set ordem = i.ordem, descricao = i.descricao, atualizado_em = now(),
         forma      = case when r.situacao = 'prevista' then i.forma else r.forma end,
         percentual = case when r.situacao = 'prevista' then i.percentual else r.percentual end,
         valor      = case when r.situacao = 'prevista' then i.valor else r.valor end,
         vencimento = case when r.situacao = 'prevista' then i.vencimento else r.vencimento end,
         nota_id    = case when r.situacao = 'prevista' or r.nota_id is null then i.nota_id else r.nota_id end,
         medir_em   = coalesce(i.medir_em, r.medir_em),
         prazo_dias = coalesce(i.prazo_dias, r.prazo_dias)
    from jsonb_to_recordset(p_itens) as i(id uuid, ordem int, descricao text, forma text, percentual numeric, valor numeric, vencimento date, nota_id uuid, medir_em date, prazo_dias int)
   where r.id = i.id and r.card_id = p_card;
  insert into public.recebimentos_proposta (id, card_id, ordem, descricao, forma, percentual, valor, vencimento, nota_id, medir_em, prazo_dias, criado_por)
  select i.id, p_card, i.ordem, i.descricao, i.forma, i.percentual, i.valor, i.vencimento, i.nota_id, i.medir_em, i.prazo_dias, p_por
    from jsonb_to_recordset(p_itens) as i(id uuid, ordem int, descricao text, forma text, percentual numeric, valor numeric, vencimento date, nota_id uuid, medir_em date, prazo_dias int)
   where not exists (select 1 from public.recebimentos_proposta r where r.id = i.id);
  for n in select nf.id from public.notas_fiscais nf join public.cards c on c.projeto_id = nf.projeto_id
            where c.id = p_card and nf.situacao <> 'cancelada' order by nf.data_emissao, nf.numero loop
    perform public.bvek_receb_ligar(n.id);
  end loop;
end $$;
revoke all on function public.bvek_receb_salvar(uuid, jsonb, text) from public, anon;
grant execute on function public.bvek_receb_salvar(uuid, jsonb, text) to authenticated;

commit;
notify pgrst, 'reload schema';

-- CONFERÊNCIA (esperado: 1 | 4 | 6 e quantas medições já existem)
select
  (select count(*) from pg_tables where schemaname = 'public' and tablename = 'medicoes_cobrancas') as tabela_deve_ser_1,
  (select count(*) from pg_trigger where not tgisinternal and tgname in ('medicao_antes','medicao_depois','receb_medicao','nota_cancelada_med')) as gatilhos_deve_ser_4,
  (select count(*) from information_schema.columns where table_schema = 'public'
     and (table_name, column_name) in (('medicoes','adiantamento'),('medicoes','enviada_em'),('medicoes','aprovada_em'),('recebimentos_proposta','medir_em'),('recebimentos_proposta','prazo_dias'),('recebimentos_proposta','medicao_id'))) as colunas_deve_ser_6,
  (select count(*) from public.medicoes) as medicoes_que_ja_existem;
