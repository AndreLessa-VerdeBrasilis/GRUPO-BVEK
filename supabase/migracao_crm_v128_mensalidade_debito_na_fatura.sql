-- =====================================================================
-- CRM Grupo BVEK — migração v128 (11/12/2026)
-- Aviso: compra da fatura do cartão que parece ser uma mensalidade
-- cadastrada como débito automático
--
-- Pedido do André: quando uma compra da fatura do cartão bater com uma
-- mensalidade em débito automático, o CRM avisa. Se a forma estiver
-- errada, o CRM dá baixa "a confirmar" num débito que nunca sai da conta
-- e a mesma despesa aparece duas vezes (mensalidade + fatura).
--
--   • "É a mesma: passar para cartão" → a mensalidade vira "Cartão de
--     crédito" (passa a entrar só pela fatura) e as baixas "debitado — a
--     confirmar" dela que nunca acharam linha no extrato são canceladas
--     (marcadas, não apagadas). As que já estão ligadas ao extrato não mudam.
--   • "Não é a mesma" → a loja daquele cartão não avisa mais para essa
--     mensalidade (mensalidades.cartao_ignoradas).
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- =====================================================================

-- 1. Lojas do cartão que o financeiro disse que NÃO são esta mensalidade
--    (cada item: "<id do cartão>|<descrição do extrato sem parcela>")
alter table public.mensalidades add column if not exists cartao_ignoradas text[] not null default '{}';

-- 2. Passa a mensalidade para cartão e cancela os débitos "a confirmar" dela
create or replace function public.bvek_mens_para_cartao(p_mens uuid, p_saida uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  ms public.mensalidades; fim text; t record; n_cancel integer := 0; n_pulados integer := 0;
begin
  if not public.bvek_pode('{administrador,administrativo}'::text[]) then
    raise exception 'Só o Administrador e o RH mexem nas mensalidades.';
  end if;
  select * into ms from public.mensalidades where id = p_mens for update;
  if ms.id is null then return jsonb_build_object('ok', false, 'motivo', 'Mensalidade não encontrada.'); end if;

  if p_saida is not null then
    select c.final into fim from public.saidas s join public.cartoes c on c.id = s.cartao_id where s.id = p_saida;
  end if;

  update public.mensalidades
     set forma_pagamento = 'cartao',
         fin_conta_id    = null,
         conta_cartao    = coalesce(nullif(trim(conta_cartao), ''), case when fim is not null then 'cartão final ' || fim end),
         observacoes     = nullif(concat_ws(' · ', nullif(observacoes, ''),
                             'Passada de débito automático para cartão em ' || to_char((now() at time zone 'America/Sao_Paulo')::date, 'DD/MM/YYYY')
                             || ' (achada na fatura do cartão)'), ''),
         atualizado_em   = now()
   where id = p_mens;

  -- baixas "debitado — a confirmar" que nunca acharam linha no extrato
  for t in select id from public.fin_titulos
            where origem = 'mensalidade' and ref like p_mens::text || '|%'
              and a_confirmar and movimento_id is null and situacao = 'pago' loop
    begin
      update public.fin_titulos
         set situacao = 'cancelado', a_confirmar = false, atualizado_em = now(),
             observacoes = nullif(concat_ws(' · ', nullif(observacoes, ''),
                             'Cancelado: a mensalidade é paga no cartão (entra pela fatura), não saiu da conta'), '')
       where id = t.id;
      n_cancel := n_cancel + 1;
    exception when others then
      n_pulados := n_pulados + 1;   -- período fechado: fica para o administrador conferir no /financeiro
    end;
  end loop;

  return jsonb_build_object('ok', true, 'cancelados', n_cancel, 'pulados', n_pulados);
end $$;
revoke all on function public.bvek_mens_para_cartao(uuid, uuid) from public, anon;
grant execute on function public.bvek_mens_para_cartao(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from information_schema.columns
         where table_schema = 'public' and table_name = 'mensalidades' and column_name = 'cartao_ignoradas')            as coluna_criada_deve_ser_1,
       (select count(*) from pg_proc where proname = 'bvek_mens_para_cartao')                                          as funcao_criada_deve_ser_1,
       (select count(*) from public.mensalidades where ativo and forma_pagamento = 'debito_automatico')                 as mensalidades_em_debito,
       (select count(*) from public.fin_titulos where origem = 'mensalidade' and a_confirmar and movimento_id is null) as debitos_a_confirmar_sem_extrato;
