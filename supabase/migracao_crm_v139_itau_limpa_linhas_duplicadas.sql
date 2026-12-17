-- =====================================================================
-- CRM v139 — limpa as linhas que a "Conferência do Itaú" (v138) incluiu
--            em duplicidade no livro caixa (17/dez/2026)
-- =====================================================================
-- O que aconteceu: a API do Itaú e o OFX mostram as mesmas coisas de jeitos diferentes.
--   • SISPAG: a API manda os salários num lote só e as transferências uma a uma;
--     o OFX faz o contrário (salários um a um, transferências num total só).
--   • Aplicação automática (RES APLIC AUT MAIS / APL APLIC AUT MAIS): vem na API
--     e não vem no OFX (o saldo "disponível" do Itaú já conta o dinheiro aplicado).
-- A função "itau" da v138.6 não reconhecia esses casos e incluiu 228 linhas novas.
-- A função nova (v139) reconhece e não inclui de novo.
--
-- Este arquivo APAGA só as linhas vindas da API do Itaú (origem 'itau') em que
-- ninguém mexeu: não conciliadas, sem ligação, sem transferência, sem anexo,
-- sem conta a pagar/receber ou pré-lançamento ligado e sem lançamento digitado
-- juntado. Nas linhas do OFX só o selo "API" é tirado (para a conferência ser refeita). Depois de rodar, clique de novo em
-- "Conferir desde o início" no /financeiro: só entra o que faltar de verdade.
-- Pode rodar mais de uma vez.
-- =====================================================================

-- antes: quantas linhas da API existem e quantas têm algum trabalho feito à mão
select
  count(*)                                                                    as linhas_itau_api_antes,
  count(*) filter (where m.conciliado or m.vinculo_tipo is not null or m.transferencia_id is not null
                      or coalesce(array_length(m.anexos, 1), 0) > 0
                      or exists (select 1 from public.fin_titulos t where t.movimento_id = m.id)
                      or exists (select 1 from public.fin_prelancamentos p where p.movimento_id = m.id)
                      or exists (select 1 from public.fin_movimentos d where d.substituido_por = m.id)) as com_trabalho_feito_ficam
from public.fin_movimentos m
where m.origem = 'itau';

delete from public.fin_movimentos m
where m.origem = 'itau'
  and not m.conciliado
  and m.vinculo_tipo is null
  and m.transferencia_id is null
  and coalesce(array_length(m.anexos, 1), 0) = 0
  and not exists (select 1 from public.fin_titulos t where t.movimento_id = m.id)
  and not exists (select 1 from public.fin_prelancamentos p where p.movimento_id = m.id)
  and not exists (select 1 from public.fin_movimentos d where d.substituido_por = m.id);

-- o selo "API" das linhas do OFX também volta a zero: a conferência anterior juntou algumas
-- por dia + valor com a linha errada (ex.: transferência de R$ 1.425 com salário de R$ 1.425).
-- O selo é só uma marca; nenhum valor, categoria ou ligação muda. A conferência nova refaz.
update public.fin_movimentos set conferido_api_id = null, conferido_api_em = null
where conferido_api_id is not null and origem in ('ofx', 'csv');

-- conferência: deve sobrar 0 linha da API (ou só as que têm trabalho feito à mão) e 0 conferidas
select
  (select count(*) from public.fin_movimentos where origem = 'itau')                     as linhas_itau_api_depois,
  (select count(*) from public.fin_movimentos where conferido_api_id is not null)        as linhas_ofx_conferidas_pela_api;
