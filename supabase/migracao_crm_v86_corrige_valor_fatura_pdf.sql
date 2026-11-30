-- =====================================================================
-- CRM v86 — corrige saídas importadas da fatura em PDF com o valor errado
-- =====================================================================
-- O PDF da fatura do Itaú tem duas colunas. Na leitura, uma compra de uma coluna
-- ficou na mesma linha do total do cartão da outra coluna, e o CRM gravou o total:
--   "CASA NOSSA 180,00 Lançamentos no cartão (final 9849)"  →  R$ 17.378,06 (errado)
-- Esta migração acha TODAS as saídas com esse defeito e grava:
--   valor = o valor que está na descrição (ex.: 180,00)
--   descrição do extrato = só o nome da loja (ex.: CASA NOSSA)
-- A justificativa, categoria, cliente etc. não mudam.
-- Pode rodar mais de uma vez: depois de corrigida, a linha não é mais encontrada.
-- =====================================================================

with alvo as (
  select s.id, s.cartao_id, s.data, s.parcela,
         regexp_match(s.descricao_extrato,
           '^(.*?\S)\s+(\d{1,3}(?:\.\d{3})*,\d{2})\s+lan[cç]amentos\s+no\s+cart', 'i') as m
  from public.saidas s
  where s.origem = 'extrato'
    and s.descricao_extrato ~* '\d,\d{2}\s+lan[cç]amentos\s+no\s+cart'
),
novo as (
  select a.id,
         trim(a.m[1]) as descricao,
         replace(replace(a.m[2], '.', ''), ',', '.')::numeric(14,2) as valor,
         -- mesma "impressão digital" que o CRM calcula ao importar (evita importar de novo)
         coalesce(a.cartao_id::text, '?') || '|' || a.data::text || '|' ||
           to_char(replace(replace(a.m[2], '.', ''), ',', '.')::numeric, 'FM9999999990.00') || '|' ||
           regexp_replace(upper(translate(trim(a.m[1]),
             'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ',
             'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC')), '[^A-Z0-9]', '', 'g') || '|' ||
           coalesce(a.parcela, '') || '|1' as hash
  from alvo a
  where a.m is not null
)
update public.saidas s
set valor = n.valor,
    descricao_extrato = n.descricao,
    hash_extrato = case when exists (select 1 from public.saidas x where x.hash_extrato = n.hash and x.id <> s.id)
                        then s.hash_extrato else n.hash end
from novo n
where s.id = n.id;

-- Conferência: deve aparecer a CASA NOSSA de 09/10/2026 com R$ 180,00
-- e nenhuma linha na segunda consulta.
select data, descricao_extrato, valor, situacao
from public.saidas
where origem = 'extrato' and descricao_extrato ilike 'casa nossa%'
order by data;

select count(*) as ainda_com_defeito
from public.saidas
where origem = 'extrato' and descricao_extrato ~* '\d,\d{2}\s+lan[cç]amentos\s+no\s+cart';
