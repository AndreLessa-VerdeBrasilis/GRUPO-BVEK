-- =====================================================================
-- CRM v122 — Ordem de Serviço: materiais e ferramentas levados (checklist de saída e retorno)
--
-- Pedido do André (09/dez/2026): na OS, poder incluir os materiais que serão levados,
-- como um checklist, deixando claro que tudo precisa voltar.
--
--  1. os_detalhes.materiais_levar (jsonb): lista livre preenchida em "Detalhar execução (OS)"
--     [{ "descricao": "Escada de alumínio 7 degraus", "unidade": "un", "qtd": 1, "obs": "" }, …]
--     Os itens do Inventário separados no card (inventario_os) continuam como estão e entram
--     na mesma lista da OS.
--  2. bvek_os_do_projeto passa a devolver "materiais_levar" (inventário + lista livre), para a
--     OS aparecer completa no login do funcionário. Nada de valores.
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

-- 1. COLUNA NOVA ---------------------------------------------------------------
alter table public.os_detalhes add column if not exists materiais_levar jsonb not null default '[]'::jsonb;

-- 2. OS DO PROJETO (igual à v72 + materiais_levar) ------------------------------
create or replace function public.bvek_os_do_projeto(p_projeto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_card uuid; r jsonb;
begin
  if not (public.bvek_pode('{administrador,comercial,administrativo,contabilidade}')
          or (public.bvek_pode('{funcionario}') and exists (
                select 1 from public.cronograma c
                 where c.projeto_id = p_projeto and c.situacao = 'ativo'
                   and c.data_fim >= current_date - 30
                   and public.bvek_meu_funcionario_id() = any(c.funcionarios)))
          or (public.bvek_pode('{cliente}') and public.bvek_portal_contrato_meu(p_projeto)
              and exists (select 1 from public.portal_contratos pc where pc.projeto_id = p_projeto and pc.ver_os))) then
    return null;
  end if;
  select coalesce(
           (select o.card_id from public.os_detalhes o where o.projeto_id = p_projeto order by o.atualizado_em desc limit 1),
           (select c.id from public.cards c where c.projeto_id = p_projeto order by (c.etapa in ('fechada','concluida')) desc, c.criado_em desc limit 1),
           (select p.card_id from public.projetos p where p.id = p_projeto))
    into v_card;
  if v_card is null then return null; end if;
  select jsonb_build_object(
           'card_id', c.id,
           'numero_os', case when c.numero_proposta ~ '-PRP-' then regexp_replace(regexp_replace(c.numero_proposta, '-PRP-', '-OS-'), '_R[0-9]+$', '') else null end,
           'servico', c.titulo, 'escopo', c.escopo,
           'condicoes_local', o.condicoes_local, 'incluido', o.incluido, 'nao_incluido', o.nao_incluido,
           'resultado_final', o.resultado_final, 'pontos_parada', o.pontos_parada, 'seguranca', o.seguranca,
           'responsavel_tecnico', o.responsavel_tecnico, 'contato_responsavel', o.contato_responsavel,
           'itens', coalesce((select jsonb_agg(jsonb_build_object(
                       'ref', public.bvek_chave_item(i.item, i.descricao), 'item', i.item, 'descricao', i.descricao, 'unidade', i.unidade,
                       'quantidade', i.quantidade, 'como', o.itens ->> public.bvek_chave_item(i.item, i.descricao)) order by i.ordem)
                     from public.itens_proposta i where i.card_id = c.id), '[]'::jsonb),
           -- v122: tudo o que sai para o serviço e precisa voltar (inventário primeiro, depois a lista livre)
           'materiais_levar',
             coalesce((select jsonb_agg(jsonb_build_object('codigo', ii.codigo, 'descricao', ii.nome, 'unidade', ii.unidade,
                                                           'qtd', io.quantidade, 'obs', ii.localizacao) order by ii.nome)
                         from public.inventario_os io join public.inventario_itens ii on ii.id = io.item_id
                        where io.card_id = c.id), '[]'::jsonb)
             || coalesce(o.materiais_levar, '[]'::jsonb))
    into r
    from public.cards c left join public.os_detalhes o on o.card_id = c.id
   where c.id = v_card;
  return r;
end $$;
revoke all on function public.bvek_os_do_projeto(uuid) from public, anon;
grant execute on function public.bvek_os_do_projeto(uuid) to authenticated;

notify pgrst, 'reload schema';

-- Conferência ------------------------------------------------------------------
select 'coluna os_detalhes.materiais_levar' as item,
       case when exists (select 1 from information_schema.columns where table_schema = 'public'
                          and table_name = 'os_detalhes' and column_name = 'materiais_levar') then 'ok' else 'FALTA' end as resultado
union all
select 'função bvek_os_do_projeto com materiais', case when exists (select 1 from pg_proc where proname = 'bvek_os_do_projeto'
                          and prosrc like '%materiais_levar%') then 'ok' else 'FALTA' end
union all
select 'OS com lista de materiais preenchida', (select count(*)::text from public.os_detalhes where jsonb_array_length(materiais_levar) > 0);
