-- =====================================================================
-- CRM Grupo BVEK — v93: situação "Selecionado (iniciar contratação)" nos currículos
-- Quando o RH marca o currículo como Selecionado, o CRM mostra o botão de
-- WhatsApp com a mensagem de boas-vindas e a lista de documentos da admissão.
-- Só amplia a lista de situações aceitas; nada é apagado.
-- Pode rodar mais de uma vez.
-- =====================================================================

alter table public.curriculos drop constraint if exists curriculos_situacao_chk;
alter table public.curriculos add constraint curriculos_situacao_chk
  check (situacao in ('novo','analise','aprovado','selecionado','contratado','nao_recomendado','arquivado'));

-- conferência: a regra nova e quantos currículos há em cada situação
select pg_get_constraintdef(oid) as regra_situacao
  from pg_constraint where conname = 'curriculos_situacao_chk';
select situacao, count(*) as curriculos from public.curriculos group by situacao order by situacao;
