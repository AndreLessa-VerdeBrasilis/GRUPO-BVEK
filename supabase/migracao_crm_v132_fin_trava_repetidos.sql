-- =====================================================================
-- CRM v132: trava de lançamentos repetidos no livro caixa (/financeiro)
--
-- Pedido do André (11/dez/2026): depois da reimportação do extrato do
-- Itaú que duplicou 8 linhas e uma transferência, nada pode entrar
-- repetido sem ninguém ver, venha de onde vier (OFX, CSV, ASAAS, Inter
-- ou "lançar a outra ponta" da transferência).
--
-- Como funciona (no banco, vale para o site e para as funções asaas/inter):
--   • Linha de extrato nova (ofx/csv/asaas/inter): conta quantas linhas de
--     extrato da mesma conta já existem com a mesma data e o mesmo valor,
--     vindas de OUTRA importação (outro arquivo, outra origem ou há mais de
--     5 minutos). Se o que está entrando agora não passa desse número, a
--     linha é marcada como "possível repetido" (repetido_de = a linha antiga).
--     ASAAS e Inter têm código fixo por lançamento, então entre eles mesmos não
--     se confere (só ASAAS/Inter contra arquivo OFX/CSV e vice-versa).
--     Duas linhas iguais de verdade no mesmo arquivo (ex.: dois salários de
--     4.450,00 no mesmo dia) não são marcadas.
--   • "Outra ponta" de transferência lançada à mão: marcada se a conta já tem
--     linha de extrato com o mesmo valor até 5 dias de distância.
--   • A linha marcada não junta sozinha com digitado nem com débito automático,
--     e o site não deixa conciliar até alguém decidir: "é repetido" (apaga uma
--     das duas) ou "não é repetido" (repetido_ok).
-- Nada é apagado por esta migração. Pode rodar mais de uma vez.
-- =====================================================================

-- 1) colunas
alter table public.fin_movimentos add column if not exists repetido_de uuid references public.fin_movimentos(id) on delete set null;
alter table public.fin_movimentos add column if not exists repetido_ok boolean not null default false;
alter table public.fin_movimentos add column if not exists repetido_ok_por text;
alter table public.fin_movimentos add column if not exists repetido_ok_em timestamptz;
create index if not exists fin_movimentos_repetido_idx on public.fin_movimentos (repetido_de) where repetido_de is not null;
create index if not exists fin_movimentos_conta_data_valor_idx on public.fin_movimentos (conta_id, data, valor);

-- 2) marca o possível repetido antes de gravar
create or replace function public.fin_movimentos_marca_repetido() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  n_antes integer; n_agora integer; alvo uuid;
  arq text := coalesce(new.dados->>'arquivo', '');
begin
  if new.repetido_ok or new.repetido_de is not null or new.substituido_por is not null then return new; end if;

  if new.origem in ('ofx','csv','asaas','inter') then
    -- linhas de extrato já gravadas com a mesma conta, data e valor
    with iguais as (
      select m.id, m.criado_em,
             (m.origem <> new.origem
              or coalesce(m.dados->>'arquivo','') <> arq
              or m.criado_em < now() - interval '5 minutes') as de_antes
        from public.fin_movimentos m
       where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
         and m.origem in ('ofx','csv','asaas','inter')
         and m.substituido_por is null
         -- ASAAS e Inter já têm código fixo por lançamento: entre eles mesmos não há o que conferir, só contra arquivo (OFX/CSV)
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
         and (m.repetido_de is null or m.repetido_ok)
    )
    select count(*) filter (where de_antes), count(*) filter (where not de_antes) into n_antes, n_agora from iguais;
    -- as já marcadas desta mesma importação também contam como "desta vez"
    n_agora := n_agora + (select count(*) from public.fin_movimentos m
                           where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
                             and m.repetido_de is not null and not m.repetido_ok
                             and m.origem = new.origem and coalesce(m.dados->>'arquivo','') = arq
                             and m.criado_em >= now() - interval '5 minutes');
    if n_agora + 1 <= n_antes then
      -- aponta para a linha antiga que ainda não foi apontada por outro repetido
      select m.id into alvo from public.fin_movimentos m
       where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
         and m.origem in ('ofx','csv','asaas','inter') and m.substituido_por is null
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
         and (m.repetido_de is null or m.repetido_ok)
         and (m.origem <> new.origem or coalesce(m.dados->>'arquivo','') <> arq or m.criado_em < now() - interval '5 minutes')
         and not exists (select 1 from public.fin_movimentos r where r.repetido_de = m.id and not r.repetido_ok)
       order by m.criado_em limit 1;
      if alvo is null then   -- todas já apontadas: aponta para a mais antiga mesmo assim (melhor avisar do que deixar passar)
        select m.id into alvo from public.fin_movimentos m
         where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
           and m.origem in ('ofx','csv','asaas','inter') and m.substituido_por is null
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
           and (m.origem <> new.origem or coalesce(m.dados->>'arquivo','') <> arq or m.criado_em < now() - interval '5 minutes')
         order by m.criado_em limit 1;
      end if;
      new.repetido_de := alvo;
    end if;

  elsif new.origem = 'transferencia' then
    select m.id into alvo from public.fin_movimentos m
     where m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5
       and m.origem in ('ofx','csv','asaas','inter') and m.substituido_por is null
       and m.transferencia_id is null   -- linha do extrato que ainda não é ponta de nenhuma transferência
     order by abs(m.data - new.data), m.criado_em limit 1;
    new.repetido_de := alvo;
  end if;
  return new;
end $$;
drop trigger if exists fin_movimentos_marca_repetido on public.fin_movimentos;
create trigger fin_movimentos_marca_repetido before insert on public.fin_movimentos
  for each row execute function public.fin_movimentos_marca_repetido();

-- 3) possível repetido não junta sozinho com lançamento digitado (v125)
create or replace function public.fin_movimentos_junta_digitado() returns trigger
language plpgsql security definer set search_path = public as $$
declare alvo uuid; n integer; sem_nome boolean;
begin
  if new.origem not in ('ofx','csv','asaas','inter') or new.substituido_por is not null then return new; end if;
  if new.repetido_de is not null and not new.repetido_ok then return new; end if;   -- v132
  select m.id into alvo from public.fin_movimentos m
   where m.origem = 'manual' and m.transferencia_id is null and m.substituido_por is null
     and m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5
     and public.bvek_fin_nome_confere(concat_ws(' ', m.favorecido, m.descricao), new.descricao)
   order by abs(m.data - new.data), m.criado_em limit 1;
  if alvo is null then
    select count(*), bool_and(coalesce(array_length(public.bvek_fin_palavras(concat_ws(' ', m.favorecido, m.descricao)), 1), 0) = 0), min(m.id::text)::uuid
      into n, sem_nome, alvo
      from public.fin_movimentos m
     where m.origem = 'manual' and m.transferencia_id is null and m.substituido_por is null
       and m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5;
    if n <> 1 or not sem_nome then alvo := null; end if;
  end if;
  if alvo is not null then
    begin
      perform public.fin_juntar_digitado(alvo, new.id);
    exception when others then
      raise warning 'fin_juntar_digitado: %', sqlerrm;
    end;
  end if;
  return new;
end $$;

-- 4) possível repetido não é ligado sozinho a débito automático (v124)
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
       and (mv.repetido_de is null or mv.repetido_ok)          -- v132
       and mv.substituido_por is null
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
      null;
    end;
  end loop;
  return n;
end $$;

-- 5) recarrega o cache da API do Supabase
notify pgrst, 'reload schema';

-- Conferência: colunas e gatilho criados; quantos possíveis repetidos existem agora (deve ser 0)
select
  (select count(*) from information_schema.columns where table_schema='public' and table_name='fin_movimentos'
     and column_name in ('repetido_de','repetido_ok','repetido_ok_por','repetido_ok_em')) as colunas_novas_4,
  (select count(*) from pg_trigger where tgname = 'fin_movimentos_marca_repetido') as gatilho_1,
  (select count(*) from public.fin_movimentos where repetido_de is not null and not repetido_ok) as possiveis_repetidos;
