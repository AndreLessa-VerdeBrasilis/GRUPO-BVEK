-- =====================================================================
-- CRM Grupo BVEK — migração v106: diário de obra salvo sozinho no SharePoint
-- ---------------------------------------------------------------------
-- Pedido do André (07/dez/2026): os diários de obra devem ser salvos
-- automaticamente nas pastas dos contratos.
--
-- Como funciona:
--   * ao "Conferir e fechar o dia", o CRM gera o PDF do diário (o mesmo do
--     relatório para o cliente, com o anexo de fotos) e a função "sharepoint"
--     guarda em <site da executora> › X0.2_PROJETOS › <C###-NNNN NOME> ›
--     DIARIO DE OBRA › DIARIOS › AAAA-MM › C###-NNNN-RVT-DIARIO_AAAAMMDD.pdf
--     (reabrir e fechar de novo substitui o arquivo);
--   * o PDF também fica no CRM (bucket privado "diarios", pasta <diário>/rdo/);
--   * esta coluna guarda onde ele foi salvo:
--       sp_pdf = { caminho, nome, url, sp_caminho, sp_em, gerado_em }
--
-- Pode rodar mais de uma vez: só usa "add column if not exists".
-- =====================================================================

alter table public.diarios_obra add column if not exists sp_pdf jsonb;

comment on column public.diarios_obra.sp_pdf is
  'v106: PDF do diário fechado salvo no SharePoint (caminho no bucket diarios, nome, url, sp_caminho, sp_em, gerado_em)';

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'coluna diarios_obra.sp_pdf' as item,
       exists(select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'diarios_obra' and column_name = 'sp_pdf')::text as resultado
union all select 'diários fechados (total)',
       (select count(*) from public.diarios_obra where situacao = 'fechado')::text
union all select 'diários fechados já salvos no SharePoint',
       (select count(*) from public.diarios_obra where situacao = 'fechado' and sp_pdf ? 'url')::text;
