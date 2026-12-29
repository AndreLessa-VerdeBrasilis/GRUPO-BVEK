-- =====================================================================
-- CRM v150: coluna "A receber" no funil e recebimentos de cada proposta
-- Pedido do André (28/dez/2026): depois de executar o serviço o dinheiro não
-- entra de uma vez (parcelado, por porcentagem, por medição). Cada proposta
-- fechada passa a ter a lista do que vai entrar e quando.
--
-- Decisões dele:
--   • terminou o serviço → vai sozinha para "A receber"; recebeu tudo → vai
--     sozinha para "Concluídas";
--   • o lucro do mês conta cada recebimento no mês em que entra;
--   • as propostas já concluídas não mudam sozinhas (lista para escolher);
--   • a parcela é baixada sozinha pela nota fiscal ou pelo extrato
--     (Sistema Financeiro), e também à mão.
--
-- Nada é apagado e nenhuma proposta muda de etapa ao rodar este arquivo.
-- Pode rodar mais de uma vez.
-- =====================================================================
begin;

-- 1. Recebimentos previstos e recebidos de cada proposta ---------------------
create table if not exists public.recebimentos_proposta (
  id             uuid primary key default gen_random_uuid(),
  card_id        uuid not null references public.cards(id) on delete cascade,
  ordem          integer not null default 0,
  descricao      text not null,
  forma          text not null default 'parcela',   -- avista · parcela · percentual · medicao
  percentual     numeric(7,4),
  valor          numeric(14,2) not null,
  vencimento     date,                              -- quando deve entrar
  nota_id        uuid references public.notas_fiscais(id) on delete set null,
  situacao       text not null default 'prevista',  -- prevista · recebida
  recebido_em    date,
  valor_recebido numeric(14,2),
  baixa          text,                              -- nota · financeiro · manual
  criado_por     text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
alter table public.recebimentos_proposta drop constraint if exists receb_forma_chk;
alter table public.recebimentos_proposta add constraint receb_forma_chk check (forma in ('avista','parcela','percentual','medicao'));
alter table public.recebimentos_proposta drop constraint if exists receb_sit_chk;
alter table public.recebimentos_proposta add constraint receb_sit_chk check (
  (situacao = 'prevista' and recebido_em is null and valor_recebido is null and baixa is null)
  or (situacao = 'recebida' and recebido_em is not null and valor_recebido is not null and baixa in ('nota','financeiro','manual')));
alter table public.recebimentos_proposta drop constraint if exists receb_valor_chk;
alter table public.recebimentos_proposta add constraint receb_valor_chk check (valor > 0);
create index if not exists receb_card_idx on public.recebimentos_proposta (card_id, ordem);
create index if not exists receb_nota_idx on public.recebimentos_proposta (nota_id);

-- só o Administrador (como as propostas e as notas)
alter table public.recebimentos_proposta enable row level security;
revoke all on public.recebimentos_proposta from anon;
grant select, insert, update, delete on public.recebimentos_proposta to authenticated;
drop policy if exists bvek_ler     on public.recebimentos_proposta;
drop policy if exists bvek_inserir on public.recebimentos_proposta;
drop policy if exists bvek_alterar on public.recebimentos_proposta;
drop policy if exists bvek_apagar  on public.recebimentos_proposta;
create policy bvek_ler     on public.recebimentos_proposta for select to authenticated using ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_inserir on public.recebimentos_proposta for insert to authenticated with check ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_alterar on public.recebimentos_proposta for update to authenticated using ((select public.bvek_pode('{administrador}'::text[]))) with check ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_apagar  on public.recebimentos_proposta for delete to authenticated using ((select public.bvek_pode('{administrador}'::text[])));
-- mesma trava das outras tabelas do financeiro para o login só de consulta (v141)
drop policy if exists bvek_cfin_trava_inc on public.recebimentos_proposta;
drop policy if exists bvek_cfin_trava_alt on public.recebimentos_proposta;
drop policy if exists bvek_cfin_trava_apa on public.recebimentos_proposta;
create policy bvek_cfin_trava_inc on public.recebimentos_proposta as restrictive for insert to authenticated with check (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
create policy bvek_cfin_trava_alt on public.recebimentos_proposta as restrictive for update to authenticated using (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
create policy bvek_cfin_trava_apa on public.recebimentos_proposta as restrictive for delete to authenticated using (not (select public.bvek_pode('{contabilidade_fin}'::text[])));
drop trigger if exists bvek_cfin_so_consulta on public.recebimentos_proposta;
create trigger bvek_cfin_so_consulta before insert or update or delete on public.recebimentos_proposta
  for each statement execute function public.bvek_cfin_so_consulta();

-- 2. "a_receber" também é etapa de proposta ganha -----------------------------
-- (sem isto, mudar para "A receber" apagaria a data de fechamento)
create or replace function public.bvek_registrar_etapa() returns trigger
language plpgsql as $$
declare v_user text;
begin
  begin v_user := coalesce(auth.jwt() ->> 'email', null); exception when others then v_user := null; end;
  if tg_op = 'INSERT' then
    new.etapa_desde := now();
  elsif new.etapa is distinct from old.etapa then
    new.etapa_desde := now();
    if new.etapa in ('fechada','a_receber','concluida','perdida') and new.data_fechamento_real is null then
      new.data_fechamento_real := (now() at time zone 'America/Sao_Paulo')::date;
    end if;
    if new.etapa not in ('fechada','a_receber','concluida','perdida') then
      new.data_fechamento_real := null;
    end if;
  end if;
  return new;
end $$;

-- as funções que procuram a proposta ganha do contrato (OS, diário, portal do cliente)
do $$ declare r record; begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind = 'f' and p.prosrc like '%etapa in (''fechada'',''concluida'')%' loop
    execute replace(pg_get_functiondef(r.oid), 'etapa in (''fechada'',''concluida'')', 'etapa in (''fechada'',''a_receber'',''concluida'')');
  end loop;
end $$;

-- 3. Regras da passagem entre as colunas --------------------------------------
-- recebeu tudo = tem recebimentos, nenhum em aberto e a soma cobre o valor da proposta
create or replace function public.bvek_receb_completo(p_card uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select count(r.id) > 0 and count(r.id) filter (where r.situacao = 'prevista') = 0
         and coalesce(sum(r.valor), 0) >= coalesce(max(c.valor_estimado), 0) - 0.01
    from public.cards c left join public.recebimentos_proposta r on r.card_id = c.id where c.id = p_card
$$;
revoke all on function public.bvek_receb_completo(uuid) from public, anon, authenticated;

create or replace function public.bvek_receb_etapa() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_card uuid := case when tg_op = 'DELETE' then old.card_id else new.card_id end;
begin
  if public.bvek_receb_completo(v_card) then
    update public.cards set etapa = 'concluida', atualizado_em = now() where id = v_card and etapa = 'a_receber';
  elsif exists (select 1 from public.recebimentos_proposta where card_id = v_card and situacao = 'prevista') then
    update public.cards set etapa = 'a_receber', atualizado_em = now() where id = v_card and etapa = 'concluida' and not solicitacao;
  end if;
  return null;
end $$;
drop trigger if exists receb_etapa on public.recebimentos_proposta;
create constraint trigger receb_etapa after insert or update or delete on public.recebimentos_proposta
  deferrable initially deferred for each row execute function public.bvek_receb_etapa();

-- serviço terminado (o CRM chama ao abrir): vai para "A receber"; direto para
-- "Concluídas" só se já recebeu tudo, se é solicitação de contrato geral, se não
-- tem valor ou se virou contrato recorrente (que já conta mês a mês)
create or replace function public.bvek_concluir_servicos() returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if auth.uid() is null or not public.bvek_ativo()
     or coalesce(public.bvek_perfil(), '') in ('funcionario','pendente') then
    return 0;
  end if;
  update public.cards c
     set etapa = case when c.solicitacao or public.bvek_receb_completo(c.id)
                        or (coalesce(c.valor_estimado, 0) = 0 and not exists (select 1 from public.recebimentos_proposta r where r.card_id = c.id))
                        or exists (select 1 from public.contratos_recorrentes k where k.card_id = c.id)
                      then 'concluida' else 'a_receber' end,
         atualizado_em = now()
   where c.etapa = 'fechada'
     and c.aceite_em is not null
     and c.termino_servico is not null
     and c.termino_servico < (now() at time zone 'America/Sao_Paulo')::date;
  get diagnostics n = row_count;
  return n;
end $$;
grant execute on function public.bvek_concluir_servicos() to authenticated;

-- 4. Nota fiscal ↔ recebimento ------------------------------------------------
-- Uma nota num recebimento só: quem manda é a nota (data e baixa).
-- Uma nota paga em várias parcelas: cada parcela tem a sua baixa e a nota fica
-- "recebida" quando a última entrar.
create or replace function public.bvek_receb_sync_nota(p_nota uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n public.notas_fiscais; k integer; v_abertas integer; v_ult date; v_soma numeric;
begin
  select * into n from public.notas_fiscais where id = p_nota;
  if not found then return; end if;
  select count(*) into k from public.recebimentos_proposta where nota_id = p_nota;
  if k = 0 then return; end if;
  if n.situacao = 'cancelada' then
    update public.recebimentos_proposta set nota_id = null, atualizado_em = now() where nota_id = p_nota;
    return;
  end if;
  if k = 1 and n.vencimento is not null then
    update public.recebimentos_proposta set vencimento = n.vencimento, atualizado_em = now()
     where nota_id = p_nota and situacao = 'prevista' and vencimento is distinct from n.vencimento;
  end if;
  if n.situacao = 'recebida' then
    update public.recebimentos_proposta
       set situacao = 'recebida', baixa = 'nota', atualizado_em = now(),
           recebido_em = coalesce(n.data_recebimento, (now() at time zone 'America/Sao_Paulo')::date),
           valor_recebido = case when k = 1 then coalesce(n.valor_recebido, n.valor_liquido, valor) else valor end
     where nota_id = p_nota and situacao = 'prevista';
    if k = 1 then -- a data ou o valor da nota foi corrigido depois
      update public.recebimentos_proposta set recebido_em = n.data_recebimento, valor_recebido = n.valor_recebido, atualizado_em = now()
       where nota_id = p_nota and baixa = 'nota' and n.data_recebimento is not null and n.valor_recebido is not null
         and (recebido_em, valor_recebido) is distinct from (n.data_recebimento, n.valor_recebido);
    end if;
    return;
  end if;
  -- nota em aberto: desfaz o que tinha sido baixado por ela…
  update public.recebimentos_proposta set situacao = 'prevista', recebido_em = null, valor_recebido = null, baixa = null, atualizado_em = now()
   where nota_id = p_nota and baixa = 'nota';
  -- …e, se todas as parcelas já entraram, a nota está recebida
  select count(*) filter (where situacao = 'prevista'), max(recebido_em), sum(valor_recebido) into v_abertas, v_ult, v_soma
    from public.recebimentos_proposta where nota_id = p_nota;
  if v_abertas = 0 and coalesce((select sum(valor) from public.recebimentos_proposta where nota_id = p_nota), 0) >= n.valor - 0.01 then
    update public.notas_fiscais set situacao = 'recebida', data_recebimento = v_ult, valor_recebido = v_soma, atualizado_em = now() where id = p_nota;
  end if;
end $$;
revoke all on function public.bvek_receb_sync_nota(uuid) from public, anon, authenticated;

-- liga sozinha a nota do contrato ao recebimento de mesmo valor (o que vence primeiro)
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
   order by r.vencimento nulls last, r.ordem limit 1;
  if v is not null then update public.recebimentos_proposta set nota_id = p_nota, atualizado_em = now() where id = v; end if;
end $$;
revoke all on function public.bvek_receb_ligar(uuid) from public, anon, authenticated;

create or replace function public.bvek_receb_antes() returns trigger
language plpgsql as $$
begin
  -- a nota que deu a baixa saiu (excluída, cancelada ou trocada): volta a ficar em aberto
  if old.nota_id is not null and new.nota_id is distinct from old.nota_id and new.baixa = 'nota' and old.baixa = 'nota' then
    new.situacao := 'prevista'; new.recebido_em := null; new.valor_recebido := null; new.baixa := null;
  end if;
  return new;
end $$;
drop trigger if exists receb_antes on public.recebimentos_proposta;
create trigger receb_antes before update on public.recebimentos_proposta for each row execute function public.bvek_receb_antes();

create or replace function public.bvek_receb_depois() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.nota_id is not null and (tg_op = 'INSERT' or new.nota_id is distinct from old.nota_id or new.situacao is distinct from old.situacao) then
    perform public.bvek_receb_sync_nota(new.nota_id);
  end if;
  return null;
end $$;
drop trigger if exists receb_depois on public.recebimentos_proposta;
create trigger receb_depois after insert or update on public.recebimentos_proposta for each row execute function public.bvek_receb_depois();

create or replace function public.bvek_receb_nota_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.bvek_receb_ligar(new.id);
  perform public.bvek_receb_sync_nota(new.id);
  return null;
end $$;
drop trigger if exists receb_nota_mudou on public.notas_fiscais;
create trigger receb_nota_mudou after insert or update of situacao, vencimento, data_recebimento, valor_recebido, valor, projeto_id
  on public.notas_fiscais for each row execute function public.bvek_receb_nota_mudou();

-- 5. Baixa pelo Sistema Financeiro (extrato) ------------------------------------
alter table public.fin_titulos drop constraint if exists fin_titulos_origem_chk;
alter table public.fin_titulos add constraint fin_titulos_origem_chk check (origem in ('manual','nota','pagamento','mensalidade','fatura','recebimento'));

create or replace function public.bvek_receb_baixa_fin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' or new.situacao <> 'pago' then
    if old.origem = 'recebimento' then
      update public.recebimentos_proposta set situacao = 'prevista', recebido_em = null, valor_recebido = null, baixa = null, atualizado_em = now()
       where id::text = old.ref and baixa = 'financeiro';
    end if;
  elsif new.origem = 'recebimento' then
    update public.recebimentos_proposta
       set situacao = 'recebida', baixa = 'financeiro', atualizado_em = now(),
           recebido_em = coalesce(new.pago_em, (now() at time zone 'America/Sao_Paulo')::date), valor_recebido = coalesce(new.valor_pago, new.valor)
     where id::text = new.ref;
  end if;
  return null;
end $$;
drop trigger if exists receb_baixa_fin_ins on public.fin_titulos;
create trigger receb_baixa_fin_ins after insert on public.fin_titulos for each row when (new.origem = 'recebimento' and new.situacao = 'pago') execute function public.bvek_receb_baixa_fin();
drop trigger if exists receb_baixa_fin_alt on public.fin_titulos;
create trigger receb_baixa_fin_alt after update on public.fin_titulos for each row when (new.origem = 'recebimento') execute function public.bvek_receb_baixa_fin();
drop trigger if exists receb_baixa_fin_del on public.fin_titulos;
create trigger receb_baixa_fin_del after delete on public.fin_titulos for each row when (old.origem = 'recebimento') execute function public.bvek_receb_baixa_fin();

-- 6. Grava a lista inteira de uma vez (o que já foi recebido não muda aqui) -------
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
         nota_id    = case when r.situacao = 'prevista' or r.nota_id is null then i.nota_id else r.nota_id end
    from jsonb_to_recordset(p_itens) as i(id uuid, ordem int, descricao text, forma text, percentual numeric, valor numeric, vencimento date, nota_id uuid)
   where r.id = i.id and r.card_id = p_card;
  insert into public.recebimentos_proposta (id, card_id, ordem, descricao, forma, percentual, valor, vencimento, nota_id, criado_por)
  select i.id, p_card, i.ordem, i.descricao, i.forma, i.percentual, i.valor, i.vencimento, i.nota_id, p_por
    from jsonb_to_recordset(p_itens) as i(id uuid, ordem int, descricao text, forma text, percentual numeric, valor numeric, vencimento date, nota_id uuid)
   where not exists (select 1 from public.recebimentos_proposta r where r.id = i.id);
  -- notas do contrato que já existiam
  for n in select nf.id from public.notas_fiscais nf join public.cards c on c.projeto_id = nf.projeto_id
            where c.id = p_card and nf.situacao <> 'cancelada' order by nf.data_emissao, nf.numero loop
    perform public.bvek_receb_ligar(n.id);
  end loop;
end $$;
revoke all on function public.bvek_receb_salvar(uuid, jsonb, text) from public, anon;
grant execute on function public.bvek_receb_salvar(uuid, jsonb, text) to authenticated;

commit;
notify pgrst, 'reload schema';

-- CONFERÊNCIA (esperado: 1 | 7 | 0; depois, quantas propostas há em cada coluna)
select
  (select count(*) from pg_tables where schemaname = 'public' and tablename = 'recebimentos_proposta')      as tabela_deve_ser_1,
  (select count(*) from pg_trigger where not tgisinternal and tgname in ('receb_etapa','receb_antes','receb_depois','receb_nota_mudou','receb_baixa_fin_ins','receb_baixa_fin_alt','receb_baixa_fin_del')) as gatilhos_deve_ser_7,
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosrc like '%etapa in (''fechada'',''concluida'')%')                    as funcoes_antigas_deve_ser_0,
  (select count(*) from public.cards where etapa = 'fechada'   and not solicitacao)                          as em_fechadas,
  (select count(*) from public.cards where etapa = 'a_receber' and not solicitacao)                          as em_a_receber,
  (select count(*) from public.cards where etapa = 'concluida' and not solicitacao)                          as em_concluidas;
