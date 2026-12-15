-- =====================================================================
-- CRM v135: Ordem de Serviço pelo contrato (perfil Comercial)
-- Pedido do André (15/dez/2026): o Comercial imprime e detalha a OS
-- sem ver a proposta, os valores ou a composição de preço.
--
-- bvek_os_contrato(p_projeto)          -> tudo o que a OS precisa, SEM valores
--   (proposta: número, serviço, escopo, prazo, observações; itens só com
--    item/descrição/unidade/quantidade; da composição só equipe, dias, turno,
--    materiais, equipamentos, terceiros e documentos, sem custos;
--    detalhe da execução; itens do inventário separados)
-- bvek_os_contrato_salvar(p_projeto, p_dados) -> grava só o "Detalhar execução"
--
-- Só Administrador e Comercial. Não muda nenhuma regra das tabelas.
-- Pode rodar mais de uma vez.
-- =====================================================================

-- proposta usada na OS do contrato (mesma escolha de bvek_os_do_projeto)
create or replace function public.bvek_os_card_do_contrato(p_projeto uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select o.card_id from public.os_detalhes o where o.projeto_id = p_projeto order by o.atualizado_em desc limit 1),
    (select c.id from public.cards c where c.projeto_id = p_projeto order by (c.etapa in ('fechada','concluida')) desc, c.criado_em desc limit 1),
    (select p.card_id from public.projetos p where p.id = p_projeto));
$$;
revoke all on function public.bvek_os_card_do_contrato(uuid) from public, anon, authenticated;

-- só as chaves pedidas de uma lista de objetos (tira tudo o que é valor)
create or replace function public.bvek_os_lista_sem_valor(p_lista jsonb, p_chaves text[]) returns jsonb
language sql immutable set search_path = public as $$
  select coalesce(jsonb_agg((select coalesce(jsonb_object_agg(k, v), '{}'::jsonb)
                               from jsonb_each(e) as x(k, v) where k = any(p_chaves))), '[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(p_lista) = 'array' then p_lista else '[]'::jsonb end) e
   where jsonb_typeof(e) = 'object';
$$;

create or replace function public.bvek_os_contrato(p_projeto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_card uuid; v_pai uuid; r jsonb; cp jsonb;
begin
  if not public.bvek_pode('{administrador,comercial}') then
    raise exception 'Sem permissão para a ordem de serviço do contrato';
  end if;
  v_card := public.bvek_os_card_do_contrato(p_projeto);
  if v_card is null then return null; end if;
  select c.card_pai_id, c.composicao into v_pai, cp from public.cards c where c.id = v_card;

  select jsonb_build_object(
    'card', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(to_jsonb(c)) as x(k, v)
              where k = any(array['id','card_pai_id','numero_proposta','versao','titulo','escopo','responsavel',
                                  'prazo_execucao_meses','prazo_execucao_unidade','observacoes','nota1','nota2',
                                  'contato_id','cliente_id','empresa_id','projeto_id','etapa'])),
    'contato', (select jsonb_build_object('nome', ct.nome, 'cargo', ct.cargo, 'telefone', ct.telefone, 'email', ct.email)
                  from public.contatos ct where ct.id = c.contato_id),
    'itens', coalesce((select jsonb_agg(jsonb_build_object('item', i.item, 'descricao', i.descricao,
                                'unidade', i.unidade, 'quantidade', i.quantidade) order by i.ordem)
                         from public.itens_proposta i where i.card_id = c.id), '[]'::jsonb),
    'composicao', case when jsonb_typeof(cp) = 'object' then jsonb_build_object(
        'dias_uteis', cp->'dias_uteis', 'sabados', cp->'sabados', 'domingos', cp->'domingos',
        'turno', cp->'turno', 'obs', cp->'obs',
        'equipe', public.bvek_os_lista_sem_valor(cp->'equipe', array['funcao','qtd','du','sab','dom','dias']),
        'materiais', public.bvek_os_lista_sem_valor(cp->'materiais', array['descricao','unidade','qtd']),
        'equipamentos', public.bvek_os_lista_sem_valor(cp->'equipamentos', array['descricao','unidade','qtd']),
        'terceiros', public.bvek_os_lista_sem_valor(cp->'terceiros', array['descricao']),
        'documentos', public.bvek_os_lista_sem_valor(cp->'documentos', array['nome','qtd'])) end,
    'detalhe', (select to_jsonb(o) from public.os_detalhes o where o.card_id in (v_card, v_pai)
                 order by (o.card_id = v_card) desc limit 1),
    'inventario', coalesce((select jsonb_agg(jsonb_build_object('quantidade', io.quantidade, 'inventario_itens',
                                (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(to_jsonb(ii)) as x(k, v)
                                  where k !~* 'valor|custo|preco'))
                              order by ii.nome)
                             from public.inventario_os io join public.inventario_itens ii on ii.id = io.item_id
                            where io.card_id = c.id), '[]'::jsonb))
    into r
    from public.cards c where c.id = v_card;
  return r;
end $$;
revoke all on function public.bvek_os_contrato(uuid) from public, anon;
grant execute on function public.bvek_os_contrato(uuid) to authenticated;

create or replace function public.bvek_os_contrato_salvar(p_projeto uuid, p_dados jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_card uuid; v_quem text;
begin
  if not public.bvek_pode('{administrador,comercial}') then
    raise exception 'Sem permissão para detalhar a ordem de serviço';
  end if;
  v_card := public.bvek_os_card_do_contrato(p_projeto);
  if v_card is null then
    raise exception 'Este contrato não tem proposta ligada. Peça ao administrador para vincular a proposta ao contrato.';
  end if;
  select coalesce(nullif(nome, ''), email) into v_quem from public.perfis where id = auth.uid();
  v_quem := coalesce(v_quem, auth.jwt() ->> 'email');

  insert into public.os_detalhes as o (card_id, projeto_id, condicoes_local, incluido, nao_incluido, resultado_final,
         pontos_parada, seguranca, responsavel_tecnico, contato_responsavel, itens, materiais_levar, atualizado_por, atualizado_em)
  values (v_card, p_projeto, nullif(p_dados->>'condicoes_local', ''), nullif(p_dados->>'incluido', ''),
          nullif(p_dados->>'nao_incluido', ''), nullif(p_dados->>'resultado_final', ''), nullif(p_dados->>'pontos_parada', ''),
          nullif(p_dados->>'seguranca', ''), nullif(p_dados->>'responsavel_tecnico', ''), nullif(p_dados->>'contato_responsavel', ''),
          case when jsonb_typeof(p_dados->'itens') = 'object' then p_dados->'itens' else '{}'::jsonb end,
          case when jsonb_typeof(p_dados->'materiais_levar') = 'array' then p_dados->'materiais_levar' else '[]'::jsonb end,
          v_quem, now())
  on conflict (card_id) do update set
    projeto_id = coalesce(o.projeto_id, excluded.projeto_id),
    condicoes_local = excluded.condicoes_local, incluido = excluded.incluido, nao_incluido = excluded.nao_incluido,
    resultado_final = excluded.resultado_final, pontos_parada = excluded.pontos_parada, seguranca = excluded.seguranca,
    responsavel_tecnico = excluded.responsavel_tecnico, contato_responsavel = excluded.contato_responsavel,
    itens = excluded.itens, materiais_levar = excluded.materiais_levar,
    atualizado_por = excluded.atualizado_por, atualizado_em = excluded.atualizado_em;
  return v_card;
end $$;
revoke all on function public.bvek_os_contrato_salvar(uuid, jsonb) from public, anon;
grant execute on function public.bvek_os_contrato_salvar(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';

-- Conferência ------------------------------------------------------------------
select 'função bvek_os_contrato' as item,
       case when exists (select 1 from pg_proc where proname = 'bvek_os_contrato') then 'ok' else 'FALTA' end as resultado
union all
select 'função bvek_os_contrato_salvar',
       case when exists (select 1 from pg_proc where proname = 'bvek_os_contrato_salvar') then 'ok' else 'FALTA' end
union all
select 'contratos com proposta ligada (podem ter OS)',
       (select count(*)::text from public.projetos p where public.bvek_os_card_do_contrato(p.id) is not null);
