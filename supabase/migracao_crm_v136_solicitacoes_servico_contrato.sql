-- =====================================================================
-- CRM v136: Solicitações de serviço dentro do contrato ("contrato geral")
-- Pedido do André (15/dez/2026): o cliente assina um contrato geral e pede
-- serviços avulsos, sem proposta e sem valor. Cada pedido vira uma
-- "solicitação de serviço" ligada ao contrato, com OS própria, alocação na
-- Agenda e diário/relatório separados.
--
-- A solicitação é guardada como uma proposta simplificada (cards.solicitacao
-- = true), sem valor, já em execução e ligada ao contrato. Assim a OS, o
-- detalhe da execução, os itens e o inventário funcionam do mesmo jeito.
-- O número segue a sequência das propostas: C###-NNNN-PRP-SSSS → a OS é
-- C###-NNNN-OS-SSSS. Não aparece no funil nem nas contas de vendas.
--
-- Quem cria e altera: Administrador e Comercial (bvek_solicitacao_salvar).
-- Quem vê a lista: todo o escritório que usa a Agenda (bvek_solicitacoes).
-- Pode rodar mais de uma vez. Nada é apagado.
-- =====================================================================

-- 1. Colunas novas -------------------------------------------------------
alter table public.cards add column if not exists solicitacao boolean not null default false;
alter table public.cards add column if not exists solicitante text;          -- quem pediu, no cliente
alter table public.cards add column if not exists solicitado_em date;        -- quando pediu
alter table public.cards add column if not exists referencia_cliente text;   -- nº do chamado / OS / requisição do cliente
alter table public.cards add column if not exists solicitacao_prazo date;    -- prazo pedido pelo cliente
create index if not exists cards_solicitacao_idx on public.cards (projeto_id) where solicitacao;

alter table public.cronograma add column if not exists card_id uuid references public.cards(id) on delete set null; -- solicitação da alocação
alter table public.diarios_obra add column if not exists solicitacoes uuid[] not null default '{}';               -- solicitações do dia (pela Agenda)

-- 2. Lista das solicitações (sem valores) ----------------------------------
create or replace function public.bvek_solicitacoes(p_projeto uuid default null) returns setof jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'id', c.id, 'projeto_id', c.projeto_id, 'cliente_id', c.cliente_id, 'empresa_id', c.empresa_id,
           'numero_proposta', c.numero_proposta,
           'numero_os', case when c.numero_proposta ~ '-PRP-' then regexp_replace(c.numero_proposta, '-PRP-', '-OS-') end,
           'titulo', c.titulo, 'escopo', c.escopo, 'responsavel', c.responsavel,
           'solicitante', c.solicitante, 'solicitado_em', c.solicitado_em, 'referencia_cliente', c.referencia_cliente,
           'solicitacao_prazo', c.solicitacao_prazo, 'etapa', c.etapa, 'criado_em', c.criado_em,
           'itens', coalesce((select jsonb_agg(jsonb_build_object('item', i.item, 'descricao', i.descricao,
                                     'unidade', i.unidade, 'quantidade', i.quantidade) order by i.ordem)
                                from public.itens_proposta i where i.card_id = c.id), '[]'::jsonb),
           'tem_detalhe', exists (select 1 from public.os_detalhes o where o.card_id = c.id))
    from public.cards c
   where c.solicitacao
     and public.bvek_pode('{administrador,comercial,administrativo,contabilidade,estagiario}')
     and (p_projeto is null or c.projeto_id = p_projeto)
   order by c.criado_em desc
$$;
revoke all on function public.bvek_solicitacoes(uuid) from public, anon;
grant execute on function public.bvek_solicitacoes(uuid) to authenticated;

-- 3. Criar / alterar a solicitação --------------------------------------------
-- p_dados: titulo*, escopo, solicitante, solicitado_em, referencia_cliente, solicitacao_prazo,
--          responsavel, contato_id, situacao (execucao | concluida | cancelada), itens [{descricao, unidade, quantidade}]
create or replace function public.bvek_solicitacao_salvar(p_id uuid, p_projeto uuid, p_dados jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_proj record; v_cod text; v_n integer; v_etapa text; i jsonb; v_ord integer := 0;
begin
  if not public.bvek_pode('{administrador,comercial}') then
    raise exception 'Sem permissão para registrar solicitação de serviço';
  end if;
  if coalesce(trim(p_dados->>'titulo'), '') = '' then
    raise exception 'Escreva o serviço pedido (título).';
  end if;
  v_etapa := case p_dados->>'situacao' when 'concluida' then 'concluida' when 'cancelada' then 'perdida' else 'fechada' end;

  if v_id is null then
    select p.id, p.cliente_id, p.empresa_id into v_proj from public.projetos p where p.id = p_projeto;
    if v_proj.id is null then raise exception 'Contrato não encontrado'; end if;
    select codigo into v_cod from public.clientes where id = v_proj.cliente_id;
    if v_cod is null or v_cod !~ '^C[0-9]{3,}$' then
      raise exception 'O cliente do contrato ainda não tem código C###.';
    end if;
    -- mesma sequência das propostas (gerar_numero_proposta_grupo)
    insert into public.bvek_sequencias (nome, ultimo) values ('proposta', 19) on conflict (nome) do nothing;
    loop
      update public.bvek_sequencias set ultimo = ultimo + 1 where nome = 'proposta' returning ultimo into v_n;
      exit when not exists (select 1 from public.cards
                             where split_part(numero_proposta, '-PRP-', 2) = lpad(v_n::text, 4, '0')
                               and numero_proposta ~ '^C[0-9]{3,}-[0-9]{4}-PRP-[0-9]{4}$');
    end loop;
    insert into public.cards (empresa_id, cliente_id, projeto_id, contato_id, titulo, escopo, etapa, valor_estimado,
                              responsavel, numero_proposta, versao, origem, solicitacao, solicitante, solicitado_em,
                              referencia_cliente, solicitacao_prazo)
    values (v_proj.empresa_id, v_proj.cliente_id, v_proj.id, nullif(p_dados->>'contato_id', '')::uuid,
            trim(p_dados->>'titulo'), nullif(p_dados->>'escopo', ''), v_etapa, 0,
            nullif(p_dados->>'responsavel', ''), v_cod || '-0000-PRP-' || lpad(v_n::text, 4, '0'), 1,
            'Solicitação do contrato', true, nullif(p_dados->>'solicitante', ''),
            nullif(p_dados->>'solicitado_em', '')::date, nullif(p_dados->>'referencia_cliente', ''),
            nullif(p_dados->>'solicitacao_prazo', '')::date)
    returning id into v_id;
  else
    if not exists (select 1 from public.cards where id = v_id and solicitacao) then
      raise exception 'Solicitação não encontrada';
    end if;
    update public.cards set
      titulo = trim(p_dados->>'titulo'), escopo = nullif(p_dados->>'escopo', ''),
      responsavel = nullif(p_dados->>'responsavel', ''), contato_id = nullif(p_dados->>'contato_id', '')::uuid,
      solicitante = nullif(p_dados->>'solicitante', ''), solicitado_em = nullif(p_dados->>'solicitado_em', '')::date,
      referencia_cliente = nullif(p_dados->>'referencia_cliente', ''),
      solicitacao_prazo = nullif(p_dados->>'solicitacao_prazo', '')::date, etapa = v_etapa
     where id = v_id;
  end if;

  -- itens a executar (sem valor): regravados a cada salvamento
  if jsonb_typeof(p_dados->'itens') = 'array' then
    delete from public.itens_proposta where card_id = v_id;
    for i in select * from jsonb_array_elements(p_dados->'itens') loop
      continue when coalesce(trim(i->>'descricao'), '') = '';
      v_ord := v_ord + 1;
      insert into public.itens_proposta (card_id, item, descricao, unidade, quantidade, valor_unitario, valor_total, ordem)
      values (v_id, v_ord::text, trim(i->>'descricao'), nullif(i->>'unidade', ''),
              case when coalesce(i->>'quantidade', '') ~ '^-?[0-9]+([.][0-9]+)?$' then (i->>'quantidade')::numeric end,
              0, 0, v_ord);
    end loop;
  end if;
  return v_id;
end $$;
revoke all on function public.bvek_solicitacao_salvar(uuid, uuid, jsonb) from public, anon;
grant execute on function public.bvek_solicitacao_salvar(uuid, uuid, jsonb) to authenticated;

-- 4. OS do contrato não pega solicitação; OS da solicitação por p_card ----------
create or replace function public.bvek_os_card_do_contrato(p_projeto uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select o.card_id from public.os_detalhes o join public.cards c on c.id = o.card_id
      where o.projeto_id = p_projeto and not c.solicitacao order by o.atualizado_em desc limit 1),
    (select c.id from public.cards c where c.projeto_id = p_projeto and not c.solicitacao
      order by (c.etapa in ('fechada','concluida')) desc, c.criado_em desc limit 1),
    (select p.card_id from public.projetos p where p.id = p_projeto));
$$;
revoke all on function public.bvek_os_card_do_contrato(uuid) from public, anon, authenticated;

-- a OS escolhida: a do contrato ou, com p_card, a da solicitação daquele contrato
create or replace function public.bvek_os_card_escolhido(p_projeto uuid, p_card uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select case when p_card is null then public.bvek_os_card_do_contrato(p_projeto)
              else (select c.id from public.cards c where c.id = p_card and c.projeto_id = p_projeto and c.solicitacao) end;
$$;
revoke all on function public.bvek_os_card_escolhido(uuid, uuid) from public, anon, authenticated;

-- bvek_os_do_projeto ganha p_card (mesmas permissões da v122)
drop function if exists public.bvek_os_do_projeto(uuid);
create or replace function public.bvek_os_do_projeto(p_projeto uuid, p_card uuid default null) returns jsonb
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
  v_card := public.bvek_os_card_escolhido(p_projeto, p_card);
  if v_card is null then return null; end if;
  select jsonb_build_object(
           'card_id', c.id,
           'numero_os', case when c.numero_proposta ~ '-PRP-' then regexp_replace(regexp_replace(c.numero_proposta, '-PRP-', '-OS-'), '_R[0-9]+$', '') else null end,
           'servico', c.titulo, 'escopo', c.escopo,
           'solicitacao', c.solicitacao, 'solicitante', c.solicitante, 'solicitado_em', c.solicitado_em,
           'referencia_cliente', c.referencia_cliente,
           'condicoes_local', o.condicoes_local, 'incluido', o.incluido, 'nao_incluido', o.nao_incluido,
           'resultado_final', o.resultado_final, 'pontos_parada', o.pontos_parada, 'seguranca', o.seguranca,
           'responsavel_tecnico', o.responsavel_tecnico, 'contato_responsavel', o.contato_responsavel,
           'itens', coalesce((select jsonb_agg(jsonb_build_object(
                       'ref', public.bvek_chave_item(i.item, i.descricao), 'item', i.item, 'descricao', i.descricao, 'unidade', i.unidade,
                       'quantidade', i.quantidade, 'como', o.itens ->> public.bvek_chave_item(i.item, i.descricao)) order by i.ordem)
                     from public.itens_proposta i where i.card_id = c.id), '[]'::jsonb),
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
revoke all on function public.bvek_os_do_projeto(uuid, uuid) from public, anon;
grant execute on function public.bvek_os_do_projeto(uuid, uuid) to authenticated;

-- bvek_os_contrato / _salvar (v135) ganham p_card
drop function if exists public.bvek_os_contrato(uuid);
create or replace function public.bvek_os_contrato(p_projeto uuid, p_card uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_card uuid; v_pai uuid; r jsonb; cp jsonb;
begin
  if not public.bvek_pode('{administrador,comercial}') then
    raise exception 'Sem permissão para a ordem de serviço do contrato';
  end if;
  v_card := public.bvek_os_card_escolhido(p_projeto, p_card);
  if v_card is null then return null; end if;
  select c.card_pai_id, c.composicao into v_pai, cp from public.cards c where c.id = v_card;

  select jsonb_build_object(
    'card', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(to_jsonb(c)) as x(k, v)
              where k = any(array['id','card_pai_id','numero_proposta','versao','titulo','escopo','responsavel',
                                  'prazo_execucao_meses','prazo_execucao_unidade','observacoes','nota1','nota2',
                                  'contato_id','cliente_id','empresa_id','projeto_id','etapa',
                                  'solicitacao','solicitante','solicitado_em','referencia_cliente','solicitacao_prazo'])),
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
revoke all on function public.bvek_os_contrato(uuid, uuid) from public, anon;
grant execute on function public.bvek_os_contrato(uuid, uuid) to authenticated;

drop function if exists public.bvek_os_contrato_salvar(uuid, jsonb);
create or replace function public.bvek_os_contrato_salvar(p_projeto uuid, p_dados jsonb, p_card uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_card uuid; v_quem text;
begin
  if not public.bvek_pode('{administrador,comercial}') then
    raise exception 'Sem permissão para detalhar a ordem de serviço';
  end if;
  v_card := public.bvek_os_card_escolhido(p_projeto, p_card);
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
revoke all on function public.bvek_os_contrato_salvar(uuid, jsonb, uuid) from public, anon;
grant execute on function public.bvek_os_contrato_salvar(uuid, jsonb, uuid) to authenticated;

-- 5. Login do funcionário: uma OS por contrato e por solicitação ------------------
create or replace function public.bvek_minhas_os() returns setof jsonb
language sql stable security definer set search_path = public as $$
  with minhas as (
    select c.projeto_id, c.card_id,
           min(c.data_inicio) as inicio, max(c.data_fim) as fim,
           jsonb_agg(jsonb_build_object('inicio', c.data_inicio, 'fim', c.data_fim,
                                        'local', c.local, 'observacoes', c.observacoes,
                                        'sabado', c.sabado, 'domingo', c.domingo)
                     order by c.data_inicio) as alocacoes
      from public.cronograma c
     where public.bvek_pode('{funcionario}')
       and c.situacao = 'ativo' and c.projeto_id is not null
       and c.data_fim >= current_date - 30
       and public.bvek_meu_funcionario_id() = any(c.funcionarios)
     group by c.projeto_id, c.card_id
  )
  select jsonb_build_object(
           'projeto_id', p.id, 'projeto_codigo', p.codigo, 'projeto_nome', p.nome, 'projeto_local', p.local,
           'solicitacao_id', m.card_id,
           'cliente_nome', coalesce(cl.nome, ''),
           'empresa_sigla', e.sigla, 'empresa_nome', e.nome,
           'inicio', m.inicio, 'fim', m.fim, 'alocacoes', m.alocacoes,
           'os', public.bvek_os_do_projeto(p.id, m.card_id))
    from minhas m
    join public.projetos p on p.id = m.projeto_id
    left join public.clientes cl on cl.id = p.cliente_id
    left join public.empresas e on e.id = p.empresa_id
   order by (m.fim < current_date), m.inicio
$$;
revoke all on function public.bvek_minhas_os() from public, anon;
grant execute on function public.bvek_minhas_os() to authenticated;

-- 6. Diário: guarda as solicitações do dia (pela Agenda) — mesma função da v105 ------
create or replace function public.bvek_diarios_gerar(p_ini date, p_fim date) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_fim date := least(coalesce(p_fim, current_date), current_date);
  v_ini date := greatest(coalesce(p_ini, current_date - 7), current_date - 400);
  v_func uuid := null;
  v_n integer := 0;
begin
  if public.bvek_pode('{funcionario}') then
    v_func := public.bvek_meu_funcionario_id();
    if v_func is null then return 0; end if;
  elsif not public.bvek_pode('{administrador,comercial,administrativo,contabilidade}') then
    raise exception 'Sem permissão.';
  end if;
  if v_ini > v_fim then return 0; end if;

  with dias as (
    select c.projeto_id, g::date as data, c.id as cron_id, c.funcionarios, c.card_id
      from public.cronograma c
      cross join lateral generate_series(greatest(c.data_inicio, v_ini), least(c.data_fim, v_fim), interval '1 day') g
     where c.situacao = 'ativo' and c.projeto_id is not null
       and c.data_inicio <= v_fim and c.data_fim >= v_ini
       and (extract(isodow from g) < 6 or (extract(isodow from g) = 6 and c.sabado) or (extract(isodow from g) = 7 and c.domingo))
       and (v_func is null or v_func = any(c.funcionarios))
  ), juntos as (
    select d.projeto_id, d.data, array_agg(distinct d.cron_id) as crons, array_agg(distinct u) as equipe,
           coalesce(array_agg(distinct d.card_id) filter (where d.card_id is not null), '{}') as sols
      from dias d cross join lateral unnest(d.funcionarios) u
     where not exists (select 1 from public.diarios_excluidos x
                        where x.projeto_id = d.projeto_id and x.data = d.data)
     group by d.projeto_id, d.data
  ), ins as (
    insert into public.diarios_obra (projeto_id, data, cronograma_ids, equipe, solicitacoes, criado_por)
    select projeto_id, data, crons, equipe, sols, 'Cronograma' from juntos
    on conflict (projeto_id, data) do update
       set cronograma_ids = (select coalesce(array_agg(distinct u), '{}')
                               from unnest(coalesce(diarios_obra.cronograma_ids, '{}') || excluded.cronograma_ids) u),
           equipe = (select coalesce(array_agg(distinct u), '{}')
                       from unnest(coalesce(diarios_obra.equipe, '{}') || excluded.equipe) u),
           solicitacoes = (select coalesce(array_agg(distinct u), '{}')
                             from unnest(coalesce(diarios_obra.solicitacoes, '{}') || excluded.solicitacoes) u),
           situacao = case when diarios_obra.situacao = 'cancelado' then 'pendente' else diarios_obra.situacao end
     where diarios_obra.situacao in ('pendente','cancelado','preenchido')
       and (not (excluded.equipe <@ coalesce(diarios_obra.equipe, '{}'))
            or not (excluded.cronograma_ids <@ coalesce(diarios_obra.cronograma_ids, '{}'))
            or not (excluded.solicitacoes <@ coalesce(diarios_obra.solicitacoes, '{}'))
            or diarios_obra.situacao = 'cancelado')
    returning 1
  )
  select count(*) into v_n from ins;

  if v_func is null then
    update public.diarios_obra d set situacao = 'cancelado'
     where d.situacao = 'pendente' and d.data between v_ini and v_fim and d.criado_por = 'Cronograma'
       and not exists (
         select 1 from public.cronograma c
          where c.situacao = 'ativo' and c.projeto_id = d.projeto_id
            and d.data between c.data_inicio and c.data_fim
            and (extract(isodow from d.data) < 6 or (extract(isodow from d.data) = 6 and c.sabado) or (extract(isodow from d.data) = 7 and c.domingo)));
  end if;
  return v_n;
end $$;
revoke all on function public.bvek_diarios_gerar(date, date) from public, anon;
grant execute on function public.bvek_diarios_gerar(date, date) to authenticated;

-- coluna nova em cards: manter os valores escondidos (regra da v36/v46)
select public.bvek_proteger_valores();

notify pgrst, 'reload schema';

-- Conferência ------------------------------------------------------------------
select 'coluna cards.solicitacao' as item,
       case when exists (select 1 from information_schema.columns where table_schema = 'public'
                          and table_name = 'cards' and column_name = 'solicitacao') then 'ok' else 'FALTA' end as resultado
union all
select 'coluna cronograma.card_id', case when exists (select 1 from information_schema.columns where table_schema = 'public'
                          and table_name = 'cronograma' and column_name = 'card_id') then 'ok' else 'FALTA' end
union all
select 'coluna diarios_obra.solicitacoes', case when exists (select 1 from information_schema.columns where table_schema = 'public'
                          and table_name = 'diarios_obra' and column_name = 'solicitacoes') then 'ok' else 'FALTA' end
union all
select 'função bvek_solicitacao_salvar', case when exists (select 1 from pg_proc where proname = 'bvek_solicitacao_salvar') then 'ok' else 'FALTA' end
union all
select 'bvek_os_do_projeto com solicitação', case when exists (select 1 from pg_proc where proname = 'bvek_os_do_projeto'
                          and pronargs = 2) then 'ok' else 'FALTA' end
union all
select 'solicitações registradas', (select count(*)::text from public.cards where solicitacao);
