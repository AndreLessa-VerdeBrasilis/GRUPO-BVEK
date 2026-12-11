-- =====================================================================
-- CRM v130: corrige erro na conciliação ("Ligar a uma conta a pagar")
--   "there is no unique or exclusion constraint matching the ON CONFLICT specification"
--
-- Causa: o índice único de fin_titulos (origem, ref) foi criado na v110 como
-- índice PARCIAL (where ref is not null). O upsert do /financeiro
-- (onConflict 'origem,ref') não consegue usar índice parcial.
--
-- Correção: índice único COMUM em (origem, ref). A regra é a mesma:
-- no Postgres valores nulos não se chocam num índice único, então vários
-- títulos manuais sem ref continuam permitidos. Nenhum dado é alterado.
-- Pode rodar mais de uma vez.
-- =====================================================================

-- 1) índice único comum (aceito pelo upsert do site)
create unique index if not exists fin_titulos_origem_ref_uk
  on public.fin_titulos (origem, ref);

-- 2) remove o índice parcial antigo (ficou redundante; não apaga dados)
drop index if exists public.fin_titulos_ref_unq;

-- 3) recarrega o cache da API do Supabase
notify pgrst, 'reload schema';

-- Conferência: deve aparecer só fin_titulos_origem_ref_uk, sem "WHERE"
select indexname, indexdef
from pg_indexes
where schemaname = 'public' and tablename = 'fin_titulos' and indexdef ilike '%(origem, ref)%';
