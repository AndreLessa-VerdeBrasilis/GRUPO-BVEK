-- =====================================================================
-- CRM v142: rendimento do Itaú que vem duas vezes pela API
--
-- Pedido da diferença de R$ 15,87 no Itaú (22/dez/2026). O Itaú manda o
-- rendimento da aplicação automática no dia seguinte como "REND PAGO APLIC
-- AUT APR" e, depois, o MESMO rendimento de novo como "... AUT MAIS", com
-- outro código. O sistema lançava os dois.
--
-- Como fica: quando chega a segunda versão (mesma conta, dia e valor), ela
-- fica valendo e a primeira sai do saldo (substituido_por), como já acontece
-- com o digitado que vira linha do banco. Nada é apagado.
-- Pode rodar mais de uma vez.
-- =====================================================================

create or replace function public.fin_itau_rendimento_repetido() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.origem = 'itau' and new.valor > 0 and new.substituido_por is null
     and new.descricao ~* 'REND PAGO APLIC AUT (APR|MAIS)' then
    update public.fin_movimentos a
       set substituido_por = new.id, substituido_em = now(), atualizado_em = now()
     where a.id = (select m.id from public.fin_movimentos m
                    where m.conta_id = new.conta_id and m.data = new.data and m.valor = new.valor
                      and m.id <> new.id and m.origem = 'itau' and m.substituido_por is null
                      and m.descricao ~* 'REND PAGO APLIC AUT (APR|MAIS)'
                      -- só junta APR com MAIS: dois iguais no mesmo dia continuam valendo
                      and (m.descricao ~* 'AUT MAIS') <> (new.descricao ~* 'AUT MAIS')
                      and not exists (select 1 from public.fin_movimentos j where j.substituido_por = m.id)
                    order by m.criado_em limit 1);
  end if;
  return null;
end $$;
revoke all on function public.fin_itau_rendimento_repetido() from public, anon, authenticated;
drop trigger if exists fin_movimentos_itau_rendimento on public.fin_movimentos;
create trigger fin_movimentos_itau_rendimento after insert on public.fin_movimentos
  for each row execute function public.fin_itau_rendimento_repetido();

-- os que já entraram em dobro: fica a linha "MAIS"
with pares as (
  select a.id as sai, b.id as fica,
         row_number() over (partition by a.id order by b.criado_em) as r1,
         row_number() over (partition by b.id order by a.criado_em) as r2
    from public.fin_movimentos a
    join public.fin_movimentos b on b.conta_id = a.conta_id and b.data = a.data and b.valor = a.valor
   where a.origem = 'itau' and b.origem = 'itau' and a.valor > 0
     and a.descricao ~* 'REND PAGO APLIC AUT APR' and b.descricao ~* 'REND PAGO APLIC AUT MAIS'
     and a.substituido_por is null and b.substituido_por is null
     and not exists (select 1 from public.fin_movimentos j where j.substituido_por in (a.id, b.id))
)
update public.fin_movimentos m
   set substituido_por = p.fica, substituido_em = now(), atualizado_em = now()
  from pares p where m.id = p.sai and p.r1 = 1 and p.r2 = 1;

-- CONFERÊNCIA (esperado: gatilho 1 | em dobro 0)
select
  (select count(*) from pg_trigger where tgname = 'fin_movimentos_itau_rendimento') as gatilho_deve_ser_1,
  (select count(*) from public.fin_movimentos a join public.fin_movimentos b
      on b.conta_id = a.conta_id and b.data = a.data and b.valor = a.valor
    where a.origem = 'itau' and b.origem = 'itau'
      and a.descricao ~* 'REND PAGO APLIC AUT APR' and b.descricao ~* 'REND PAGO APLIC AUT MAIS'
      and a.substituido_por is null and b.substituido_por is null)                 as ainda_em_dobro_deve_ser_0;
