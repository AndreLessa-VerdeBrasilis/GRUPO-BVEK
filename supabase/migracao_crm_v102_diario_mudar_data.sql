-- =====================================================================
-- CRM Grupo BVEK — migração v102: mudar a data do diário de obra
-- ---------------------------------------------------------------------
-- Pedido do André (07/dez/2026): poder editar a data de um diário de obra
-- (ex.: o diário foi lançado no dia errado).
--
-- Função bvek_diario_mudar_data(id, nova_data):
--   * quem pode: os mesmos perfis que preenchem o diário no CRM
--     (administrador, comercial, administrativo, contabilidade);
--   * diário fechado não muda de data (reabra antes);
--   * a nova data não pode ser depois de hoje;
--   * se já existe diário do mesmo contrato na nova data:
--       - vazio (criado sozinho pelo Cronograma, sem nada preenchido) → é
--         substituído pelo diário que está mudando de data;
--       - com qualquer coisa preenchida → a troca é recusada (nada se perde);
--   * a data antiga fica marcada em diarios_excluidos, para o Cronograma não
--     criar de novo um diário vazio naquele dia (o administrador pode criar
--     um "+ Diário avulso" naquele dia, que tira a marca, como na v88).
--
-- Pode rodar mais de uma vez: só usa "create or replace".
-- =====================================================================

create or replace function public.bvek_diario_mudar_data(p_id uuid, p_data date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d public.diarios_obra;
  o public.diarios_obra;
  v_quem text;
  v_substituiu boolean := false;
begin
  if not public.bvek_pode('{administrador,comercial,administrativo,contabilidade}') then
    raise exception 'Sem permissão para mudar a data do diário.';
  end if;
  if p_data is null then
    raise exception 'Informe a nova data do diário.';
  end if;
  if p_data > current_date then
    raise exception 'A data do diário não pode ser depois de hoje.';
  end if;

  select * into d from public.diarios_obra where id = p_id for update;
  if not found then
    raise exception 'Diário não encontrado.';
  end if;
  if d.data = p_data then
    return jsonb_build_object('ok', true, 'mudou', false);
  end if;
  if d.situacao = 'fechado' then
    raise exception 'Diário fechado: reabra antes de mudar a data.';
  end if;

  begin v_quem := coalesce(auth.jwt() ->> 'email', null); exception when others then v_quem := null; end;

  -- já existe diário do mesmo contrato na nova data?
  select * into o from public.diarios_obra
   where projeto_id = d.projeto_id and data = p_data and id <> d.id
   for update;
  if found then
    if o.situacao in ('pendente','cancelado')
       and coalesce(trim(o.atividades), '')   = ''
       and coalesce(trim(o.divergencias), '') = ''
       and coalesce(trim(o.ocorrencias), '')  = ''
       and coalesce(trim(o.pendencias), '')   = ''
       and coalesce(trim(o.seguranca), '')    = ''
       and coalesce(trim(o.visitas), '')      = ''
       and coalesce(jsonb_array_length(o.registros), 0) = 0
       and coalesce(jsonb_array_length(o.fotos), 0)     = 0
       and coalesce(jsonb_array_length(o.servicos), 0)  = 0
       and o.hora_inicio is null and o.hora_fim is null
       and o.condicao is null and o.clima_manha is null and o.clima_tarde is null
    then
      -- diário vazio: o que está mudando de data fica no lugar dele e herda a equipe do Cronograma
      d.equipe := (select coalesce(array_agg(distinct u), '{}') from unnest(d.equipe || o.equipe) u);
      d.cronograma_ids := (select coalesce(array_agg(distinct u), '{}') from unnest(d.cronograma_ids || o.cronograma_ids) u);
      delete from public.diarios_obra where id = o.id;
      v_substituiu := true;
    else
      raise exception 'Já existe um diário preenchido deste contrato em %. Abra aquele diário (ou exclua um dos dois) antes de mudar a data.', to_char(p_data, 'DD/MM/YYYY');
    end if;
  end if;

  -- a data antiga não volta a ser criada pelo Cronograma
  insert into public.diarios_excluidos (projeto_id, data, copia, excluido_por, excluido_em)
  values (d.projeto_id, d.data,
          jsonb_build_object('motivo', 'data do diário mudada para ' || to_char(p_data, 'DD/MM/YYYY'), 'diario_id', d.id),
          v_quem, now())
  on conflict (projeto_id, data) do update
     set copia = excluded.copia, excluido_por = excluded.excluido_por, excluido_em = now();

  -- a nova data passa a valer (se estava marcada como excluída, a marca sai)
  delete from public.diarios_excluidos where projeto_id = d.projeto_id and data = p_data;

  update public.diarios_obra
     set data = p_data,
         equipe = d.equipe,
         cronograma_ids = d.cronograma_ids,
         atualizado_em = now()
   where id = d.id;

  return jsonb_build_object('ok', true, 'mudou', true, 'de', d.data, 'para', p_data, 'substituiu_vazio', v_substituiu);
end $$;
revoke all on function public.bvek_diario_mudar_data(uuid, date) from public, anon;
grant execute on function public.bvek_diario_mudar_data(uuid, date) to authenticated;

-- Conferência: a função deve aparecer abaixo
select p.proname as funcao, 'ok' as situacao
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname = 'bvek_diario_mudar_data';
