-- =====================================================================
-- CRM v87 — separa a parcela que veio grudada no nome da loja
-- =====================================================================
-- Na fatura do Itaú o nome da loja é cortado e a parcela fica colada nele:
--   "BARATAO LUPINHO MA02/10"  →  loja "BARATAO LUPINHO MA", parcela 02/10
--   "AZZURRA VEIC-CT L04/06"   →  loja "AZZURRA VEIC-CT L",  parcela 04/06
-- O CRM (v86.2) já separa isso nas próximas importações. Esta migração corrige
-- as saídas que já foram importadas assim. Valor, data, justificativa e o resto
-- não mudam. Pode rodar mais de uma vez: depois de separada, a linha não é mais encontrada.
-- =====================================================================

with alvo as (
  select s.id,
         regexp_match(s.descricao_extrato, '^(.*[A-Za-zÀ-ÿ.*-])(\d{2})/(\d{2})\s*$') as m
  from public.saidas s
  where s.origem = 'extrato'
    and s.parcela is null
    and s.descricao_extrato ~ '[A-Za-zÀ-ÿ.*-]\d{2}/\d{2}\s*$'
)
update public.saidas s
set descricao_extrato = trim(a.m[1]),
    parcela = a.m[2] || '/' || a.m[3]
from alvo a
where s.id = a.id
  and a.m is not null
  and a.m[2]::int between 1 and a.m[3]::int
  and a.m[3]::int between 1 and 48;

-- Conferência: as compras parceladas do extrato, com a parcela separada
select data, descricao_extrato, parcela, valor
from public.saidas
where origem = 'extrato' and parcela is not null
order by descricao_extrato, data
limit 50;
