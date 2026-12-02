-- =====================================================================
-- CRM Grupo BVEK — migração v96 — Capina química: não se aplica
-- Decisão do André (02/dez/2026): a Verde Brasilis NÃO realiza capina química
-- (só roçada e capina manual e mecânica). Os itens de capina química da v95
-- ficam como "Não se aplica", com a justificativa, em vez de apagados — o
-- auditor vê que o tema foi avaliado e descartado.
--
--  1. Notas Técnicas ANVISA sobre capina química: lei e obrigações → não se aplica.
--  2. Normas INEA (NOP-INEA-17, autorização de capina química) → não se aplica.
--  3. Textos das obrigações da v95 que citavam capina química como exemplo
--     são ajustados (só os ainda não validados).
--  4. Obrigações de agrotóxicos deixam de aparecer na atividade "Roçada e capina".
--
-- Pode rodar mais de uma vez. Não apaga nada. Precisa da v95 rodada antes
-- (se a v95 ainda não foi rodada, rode a v95 e depois esta).
-- =====================================================================
begin;

-- 1 e 2. Não se aplica, com justificativa
update public.iso_obrigacoes o
   set situacao = 'nao_aplicavel',
       como_atende = 'Não se aplica: a Verde Brasilis não realiza capina química; o controle de vegetação é feito só por roçada e capina manual ou mecânica (decisão da direção, dez/2026).',
       atualizado_em = now()
  from public.iso_requisitos r
 where r.id = o.requisito_id
   and o.situacao <> 'nao_aplicavel'
   and (r.titulo ilike 'Notas Técnicas ANVISA sobre capina%'
        or (r.titulo ilike 'Normas INEA de jardinagem%' and o.artigo = 'NOP-INEA-17'));

update public.iso_requisitos
   set situacao = 'nao_aplicavel',
       como_atende = 'Não se aplica: a Verde Brasilis não realiza capina química (decisão da direção, dez/2026).',
       atualizado_em = now()
 where titulo ilike 'Notas Técnicas ANVISA sobre capina%' and situacao <> 'nao_aplicavel';

-- 3. Textos que citavam capina química como exemplo (só os da v95 ainda não validados)
update public.iso_obrigacoes
   set obrigacao = 'Verificar se a Verde Brasilis precisa de registro, licença ou autorização no INEA para jardinagem profissional (a empresa não realiza capina química).',
       precisa_parecer = false, atualizado_em = now()
 where criado_por = 'migração v95' and validado_em is null
   and obrigacao = 'Verificar se a Verde Brasilis precisa de registro, licença ou autorização no INEA para jardinagem profissional e capina química.';

update public.iso_obrigacoes
   set obrigacao = replace(obrigacao, '(capina química, supressão, transporte de resíduos)', '(supressão de vegetação, transporte de resíduos)'),
       atualizado_em = now()
 where criado_por = 'migração v95' and validado_em is null
   and obrigacao like '%(capina química, supressão, transporte de resíduos)%';

update public.iso_obrigacoes
   set obrigacao = replace(obrigacao, '(ex.: capina química, supressão de vegetação)', '(ex.: supressão de vegetação)'),
       aplicavel_a = replace(aplicavel_a, 'Obras, manejo de vegetação e capina', 'Obras e manejo de vegetação'),
       atualizado_em = now()
 where criado_por = 'migração v95' and validado_em is null
   and obrigacao like '%(ex.: capina química, supressão de vegetação)%';

-- 4. Agrotóxicos fora da atividade "Roçada e capina"
update public.iso_obrigacoes o
   set atividades = array_remove(o.atividades, 'capina'), atualizado_em = now()
  from public.iso_requisitos r
 where r.id = o.requisito_id and 'capina' = any(o.atividades)
   and (r.titulo ilike 'Lei 14.785/2023%' or r.titulo ilike 'Notas Técnicas ANVISA sobre capina%'
        or (r.titulo ilike 'Normas INEA de jardinagem%' and o.artigo = 'NOP-INEA-17'));

commit;

-- Conferência: o que ficou sobre capina
select r.titulo, o.artigo, o.situacao, left(o.obrigacao, 90) as obrigacao, o.atividades
  from public.iso_obrigacoes o join public.iso_requisitos r on r.id = o.requisito_id
 where r.titulo ilike '%capina%' or o.obrigacao ilike '%capina%' or o.aplicavel_a ilike '%capina%' or 'capina' = any(o.atividades)
 order by r.titulo, o.ordem;
