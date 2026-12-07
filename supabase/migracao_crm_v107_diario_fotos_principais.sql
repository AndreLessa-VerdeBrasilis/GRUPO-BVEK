-- =====================================================================
-- CRM Grupo BVEK — migração v107: fotos principais do diário em ordem escolhida
-- ---------------------------------------------------------------------
-- Pedido do André (07/dez/2026): poder reordenar as fotos principais do
-- diário de obra (as que saem no dia a dia do relatório para o cliente e
-- no PDF do dia salvo no SharePoint).
--
-- Coluna diarios_obra.fotos_principais (text[]): os caminhos das fotos, na
-- ordem escolhida pelo escritório. Vazia/nula = o CRM escolhe sozinho, como
-- antes (antes, depois, começo, meio e fim do dia). A 1ª foto é a maior no
-- relatório. No anexo de fotos, as principais vêm primeiro, nesta ordem.
--
-- Pode rodar mais de uma vez: só usa "add column if not exists".
-- =====================================================================

alter table public.diarios_obra add column if not exists fotos_principais text[];

comment on column public.diarios_obra.fotos_principais is
  'v107: caminhos das fotos principais do dia, na ordem escolhida (nulo = escolha automática)';

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'coluna diarios_obra.fotos_principais' as item,
       exists(select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'diarios_obra' and column_name = 'fotos_principais')::text as resultado
union all select 'diários com fotos principais escolhidas',
       (select count(*) from public.diarios_obra where coalesce(array_length(fotos_principais, 1), 0) > 0)::text;
