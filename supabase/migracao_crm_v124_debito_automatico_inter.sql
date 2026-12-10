-- =====================================================================
-- CRM Grupo BVEK — migração v124
-- Débito automático sem ninguém clicar + extrato do Inter pela API
--
-- Pedido do André (10/dez/2026):
--   • mensalidades em débito automático: no dia do vencimento o CRM dá
--     baixa sozinho como "debitado — a confirmar" e o próximo vencimento
--     anda um período; quando a linha aparece no extrato (OFX, ASAAS ou
--     Inter) com o mesmo valor e data perto do vencimento, o CRM liga
--     sozinho e confirma;
--   • a conta do Inter passa a puxar o extrato e o saldo sozinha
--     (função "inter", a cada 3 horas), como o ASAAS.
--
-- Pode rodar mais de uma vez: nada é duplicado.
-- Rode no Supabase: SQL Editor → New query → cole tudo → Run.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Mensalidade: de qual conta sai o débito
-- ---------------------------------------------------------------------
alter table public.mensalidades add column if not exists fin_conta_id uuid references public.fin_contas(id) on delete set null;

-- ---------------------------------------------------------------------
-- 2. Baixa "a confirmar" (debitado, mas ainda sem a linha do extrato)
-- ---------------------------------------------------------------------
alter table public.fin_titulos add column if not exists a_confirmar   boolean not null default false;
alter table public.fin_titulos add column if not exists confirmado_em timestamptz;
create index if not exists fin_titulos_conf_idx on public.fin_titulos (a_confirmar) where a_confirmar;

-- ---------------------------------------------------------------------
-- 3. Inter: ligação automática (como o ASAAS)
-- ---------------------------------------------------------------------
alter table public.fin_contas drop constraint if exists fin_contas_integ_chk;
alter table public.fin_contas add constraint fin_contas_integ_chk check (integracao in ('manual','asaas','inter'));
alter table public.fin_movimentos drop constraint if exists fin_movimentos_origem_chk;
alter table public.fin_movimentos add constraint fin_movimentos_origem_chk check (origem in ('manual','ofx','csv','asaas','inter','transferencia'));

-- a conta "Inter" passa a ser automática (só se ainda for manual e não houver outra ligada ao Inter)
update public.fin_contas set integracao = 'inter', atualizado_em = now()
 where lower(nome) = 'inter' and integracao = 'manual'
   and not exists (select 1 from public.fin_contas x where x.integracao = 'inter');

alter table public.fin_config add column if not exists inter_ativo          boolean not null default true;
alter table public.fin_config add column if not exists inter_ultima_sync    timestamptz;
alter table public.fin_config add column if not exists inter_ultimo_erro    text;
alter table public.fin_config add column if not exists inter_ultimo_resumo  text;
alter table public.fin_config add column if not exists debito_ultima_baixa  timestamptz;

-- ---------------------------------------------------------------------
-- 4. Liga os débitos "a confirmar" às linhas do extrato
--    mesmo valor (centavo a centavo), mesma conta (se a mensalidade diz a conta),
--    data de 3 dias antes a 10 dias depois do vencimento; a mais próxima.
--    Um item que não pode ser mudado (período fechado) é pulado, sem travar o resto.
-- ---------------------------------------------------------------------
create or replace function public.fin_ligar_debitos() returns integer
language plpgsql security definer set search_path = public as $$
declare t record; m record; n integer := 0;
begin
  for t in select * from public.fin_titulos
            where a_confirmar and situacao = 'pago' and movimento_id is null and tipo = 'pagar'
            order by vencimento loop
    select mv.* into m from public.fin_movimentos mv
     where not mv.conciliado
       and mv.valor < 0
       and abs(abs(mv.valor) - t.valor) < 0.01
       and (t.conta_id is null or mv.conta_id = t.conta_id)
       and mv.data between coalesce(t.vencimento, t.pago_em) - 3 and coalesce(t.vencimento, t.pago_em) + 10
       and not exists (select 1 from public.fin_titulos o where o.movimento_id = mv.id)
     order by abs(mv.data - coalesce(t.vencimento, t.pago_em)), mv.criado_em
     limit 1;
    if not found then continue; end if;
    begin
      update public.fin_titulos
         set movimento_id = m.id, a_confirmar = false, confirmado_em = now(), pago_em = m.data,
             valor_pago = abs(m.valor), conta_id = m.conta_id, atualizado_em = now()
       where id = t.id;
      update public.fin_movimentos
         set conciliado = true, conciliado_por = 'Débito automático (CRM)', conciliado_em = now(),
             vinculo_tipo = t.origem, vinculo_ref = t.ref,
             categoria = coalesce(categoria, t.categoria), favorecido = coalesce(favorecido, t.favorecido),
             atualizado_em = now()
       where id = m.id;
      n := n + 1;
    exception when others then
      null; -- período fechado ou outro bloqueio: fica para conferir à mão
    end;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------
-- 5. Baixa sozinha as mensalidades em débito automático que venceram
--    (dia de hoje em São Paulo). Uma baixa por vencimento; o próximo
--    vencimento anda um período (anda vários se estava muito atrasada).
--    Vencimentos antes do "início do controle" só fazem a data andar.
-- ---------------------------------------------------------------------
create or replace function public.fin_baixar_debitos_automaticos() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  ini  date;
  ms record; v date; ultimo date; k integer; voltas integer; n_baixas integer := 0; n_lig integer;
begin
  -- só o agendamento (sem login) ou o Administrador / Administrativo
  if auth.uid() is not null and not exists (
       select 1 from public.perfis p where p.id = auth.uid() and coalesce(p.ativo, true)
          and p.perfil in ('administrador','administrativo')) then
    raise exception 'Só o Administrador e o Administrativo usam o Financeiro.';
  end if;
  select inicio_controle into ini from public.fin_config where id = 1;
  for ms in select * from public.mensalidades
             where ativo and forma_pagamento = 'debito_automatico'
               and proximo_vencimento is not null and proximo_vencimento <= hoje
               and valor is not null and valor > 0 loop
    k := case ms.periodicidade when 'mensal' then 1 when 'bimestral' then 2 when 'trimestral' then 3
                               when 'semestral' then 6 when 'anual' then 12 when 'bienal' then 24 else 0 end;
    v := ms.proximo_vencimento; ultimo := null; voltas := 0;
    while v is not null and v <= hoje and voltas < 36 loop
      voltas := voltas + 1;
      if ini is null or v >= ini then
        begin
          insert into public.fin_titulos (tipo, origem, ref, descricao, favorecido, valor, vencimento, categoria,
                                          situacao, pago_em, valor_pago, conta_id, a_confirmar, criado_por)
          values ('pagar', 'mensalidade', ms.id::text || '|' || v::text, ms.descricao, ms.fornecedor, ms.valor, v,
                  'Software e assinaturas', 'pago', v, ms.valor, ms.fin_conta_id, true, 'Débito automático (CRM)')
          on conflict (origem, ref) where ref is not null do nothing;
          if found then n_baixas := n_baixas + 1; end if;
        exception when others then
          null; -- período fechado: não cria a baixa, só anda a data
        end;
      end if;
      ultimo := v;
      v := case when k = 0 then null else (v + make_interval(months => k))::date end;
    end loop;
    update public.mensalidades
       set ultimo_pagamento = greatest(coalesce(ultimo_pagamento, ultimo), ultimo),
           proximo_vencimento = v, atualizado_em = now()
     where id = ms.id;
  end loop;
  n_lig := public.fin_ligar_debitos();
  update public.fin_config set debito_ultima_baixa = now() where id = 1;
  return jsonb_build_object('baixas', n_baixas, 'ligados', n_lig);
end $$;

revoke all on function public.fin_ligar_debitos() from public, anon;
revoke all on function public.fin_baixar_debitos_automaticos() from public, anon;
grant execute on function public.fin_baixar_debitos_automaticos() to authenticated;

-- ---------------------------------------------------------------------
-- 6. Sempre que entram linhas novas no livro caixa (OFX, CSV, ASAAS,
--    Inter, digitadas), tenta ligar os débitos a confirmar
-- ---------------------------------------------------------------------
create or replace function public.fin_movimentos_liga_debitos() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.fin_ligar_debitos();
  exception when others then
    null; -- nunca atrapalha a importação
  end;
  return null;
end $$;
drop trigger if exists fin_movimentos_liga_debitos on public.fin_movimentos;
create trigger fin_movimentos_liga_debitos after insert on public.fin_movimentos
  for each statement execute function public.fin_movimentos_liga_debitos();

-- ---------------------------------------------------------------------
-- 7. Agendamentos
--    • débitos automáticos: todo dia às 06:10 (horário de Brasília = 09:10 UTC)
--    • extrato do Inter: a cada 3 horas (função "inter")
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from cron.job where jobname = 'bvek-debitos-automaticos') then
    perform cron.unschedule('bvek-debitos-automaticos');
  end if;
  perform cron.schedule('bvek-debitos-automaticos', '10 9 * * *', $job$ select public.fin_baixar_debitos_automaticos(); $job$);

  if exists (select 1 from cron.job where jobname = 'bvek-inter-extrato') then
    perform cron.unschedule('bvek-inter-extrato');
  end if;
  perform cron.schedule('bvek-inter-extrato', '37 */3 * * *', $job$
    select net.http_post(
      url     := 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/inter',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        -- chave pública (a mesma do index.html); a permissão real é o token abaixo
        'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtdXNlbmFzemdrcWtqandibHlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0MTIwNTMsImV4cCI6MjA5Nzk4ODA1M30.IU1Z9ddIUpktjHvWqrSZaEWuo4gbmZfrfmYJ_NoXbWs',
        'x-cron-token', (select token_cron from public.fin_segredos where id = 1)),
      body    := '{"acao":"sincronizar","automatico":true}'::jsonb,
      timeout_milliseconds := 120000);
  $job$);
end $$;

-- já roda uma vez agora (baixa o que venceu até hoje)
select public.fin_baixar_debitos_automaticos() as rodou_agora;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from public.mensalidades where ativo and forma_pagamento = 'debito_automatico')            as mensalidades_em_debito,
       (select count(*) from public.mensalidades where ativo and forma_pagamento = 'debito_automatico' and fin_conta_id is null) as debito_sem_conta_escolhida,
       (select count(*) from public.fin_titulos where a_confirmar)                                                as debitos_a_confirmar,
       (select string_agg(nome || ' (' || integracao || ')', ', ' order by ordem) from public.fin_contas)       as contas,
       (select count(*) from cron.job where jobname in ('bvek-debitos-automaticos','bvek-inter-extrato'))         as agendamentos_deve_ser_2;
