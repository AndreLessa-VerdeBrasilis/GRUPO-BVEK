-- =====================================================================
-- CRM Grupo BVEK — migração v103 (07/12/2026)
-- OS PREENCHIDA (E OUTROS DOCUMENTOS) ANEXADA AO DIÁRIO DE OBRA
-- ---------------------------------------------------------------------
-- Pedido do André (07/dez/2026):
--   • Anexar a ordem de serviço preenchida (PDF ou foto) ao diário do dia.
--   • Quem anexa: o escritório (no diário) e o encarregado (no login por
--     CPF, na tela da Ordem de Serviço — ele continua sem ver o diário,
--     como decidido na v57).
--   • A OS fica só guardada no CRM e no SharePoint: NÃO entra no relatório
--     do diário e o cliente NÃO vê (o portal mostra o diário, não a OS).
--
-- O que esta migração faz:
--   1. Coluna diarios_obra.documentos: lista dos arquivos anexados ao dia
--      [{id, tipo (os|outro), caminho, nome, nome_original, mime, tamanho,
--        enviado_por, enviado_uid, enviado_em, sp_url, sp_caminho, sp_em}].
--      Os arquivos ficam no bucket privado "diarios", na pasta
--      <id do diário>/docs/ (separada das fotos).
--   2. Diário fechado aceita anexar documento (só a lista de documentos
--      muda; o resto do diário continua travado).
--   3. Funções:
--      bvek_os_doc_diario(projeto, data)  → o encarregado escalado acha (ou
--                                           cria) o diário do dia para anexar
--      bvek_diario_doc_registrar(id, doc) → grava o anexo (sem duplicar)
--      bvek_diario_doc_tirar(id, doc_id)  → escritório tira da lista (fica marcado
--                                           "removido"; o arquivo continua guardado)
--      bvek_minha_os_docs(projeto)        → o encarregado vê o que já enviou
--   4. Armazenamento: o encarregado só ENVIA para <diário>/docs/ dos dias em
--      que está escalado (não lê nem apaga nada).
--   5. O nome padrão do arquivo é montado aqui:
--      C###-NNNN-OS-PREENCHIDA_AAAAMMDD_01.pdf  (outros: -DOC-DIARIO_…)
--      e a função "sharepoint" (ação diario_documento) copia para
--      <pasta do contrato>/DIARIO DE OBRA/OS PREENCHIDAS/AAAA-MM/
--      (outros documentos: …/DIARIO DE OBRA/OUTROS DOCUMENTOS/AAAA-MM/).
--
-- Precisa da v51, v52, v57 e v88. Como usar: Supabase → SQL Editor →
-- New query → colar TUDO → Run. Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

-- 1. COLUNA ----------------------------------------------------------------------
alter table public.diarios_obra add column if not exists documentos jsonb not null default '[]'::jsonb;

-- 2. TRAVA DO DIÁRIO FECHADO: deixa anexar documento --------------------------------
create or replace function public.bvek_diario_trava() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if; -- funções internas
  if (old.situacao = 'fechado' or new.situacao = 'fechado')
     and not public.bvek_pode('{administrador,administrativo}') then
    -- v103: no diário fechado só a lista de documentos pode mudar
    if not (old.situacao = 'fechado' and new.situacao = 'fechado'
            and (to_jsonb(new) - 'documentos' - 'atualizado_em') = (to_jsonb(old) - 'documentos' - 'atualizado_em')) then
      raise exception 'Só o Administrador ou o Administrativo fecham ou alteram um diário fechado.';
    end if;
  end if;
  new.atualizado_em := now();
  return new;
end $$;

-- 3. FUNÇÕES -----------------------------------------------------------------------

-- o funcionário (login CPF) está escalado no Cronograma neste contrato neste dia?
-- (até 30 dias para trás, nunca dia futuro)
create or replace function public.bvek_escalado_no_dia(p_projeto uuid, p_data date) returns boolean
language sql stable security definer set search_path = public as $$
  select public.bvek_pode('{funcionario}')
     and p_data is not null and p_data <= current_date and p_data >= current_date - 30
     and exists (select 1 from public.cronograma c
                  where c.projeto_id = p_projeto and c.situacao = 'ativo'
                    and p_data between c.data_inicio and c.data_fim
                    and public.bvek_meu_funcionario_id() = any(c.funcionarios))
$$;
revoke all on function public.bvek_escalado_no_dia(uuid, date) from public, anon;
grant execute on function public.bvek_escalado_no_dia(uuid, date) to authenticated;

-- o funcionário pode anexar documento a este diário?
create or replace function public.bvek_diario_doc_pode(p_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.diarios_obra d
                  where d.id = p_id and public.bvek_escalado_no_dia(d.projeto_id, d.data))
$$;
revoke all on function public.bvek_diario_doc_pode(uuid) from public, anon;
grant execute on function public.bvek_diario_doc_pode(uuid) to authenticated;

-- o encarregado acha (ou cria) o diário do dia para anexar a OS
create or replace function public.bvek_os_doc_diario(p_projeto uuid, p_data date) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_func uuid := public.bvek_meu_funcionario_id(); v_nome text;
begin
  if not public.bvek_escalado_no_dia(p_projeto, p_data) then
    raise exception 'Você não está escalado neste contrato nesse dia (só dá para enviar dos últimos 30 dias até hoje).';
  end if;
  select id into v_id from public.diarios_obra where projeto_id = p_projeto and data = p_data;
  if v_id is null then
    select nome into v_nome from public.funcionarios where id = v_func;
    insert into public.diarios_obra (projeto_id, data, equipe, cronograma_ids, criado_por)
    values (p_projeto, p_data, array[v_func],
            coalesce((select array_agg(c.id) from public.cronograma c
                       where c.projeto_id = p_projeto and c.situacao = 'ativo'
                         and p_data between c.data_inicio and c.data_fim), '{}'),
            'OS enviada por ' || coalesce(v_nome, 'funcionário'))
    on conflict (projeto_id, data) do nothing
    returning id into v_id;
    if v_id is null then
      select id into v_id from public.diarios_obra where projeto_id = p_projeto and data = p_data;
    end if;
    -- o dia volta a existir: tira a marca de "excluído" (v88) para não confundir
    delete from public.diarios_excluidos where projeto_id = p_projeto and data = p_data;
  end if;
  return v_id;
end $$;
revoke all on function public.bvek_os_doc_diario(uuid, date) from public, anon;
grant execute on function public.bvek_os_doc_diario(uuid, date) to authenticated;

-- grava o anexo no diário (sem duplicar pelo id) e monta o nome padrão
create or replace function public.bvek_diario_doc_registrar(p_id uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d public.diarios_obra;
  v_id text := coalesce(nullif(p_doc->>'id',''), gen_random_uuid()::text);
  v_tipo text := case when p_doc->>'tipo' = 'outro' then 'outro' else 'os' end;
  v_cam text := coalesce(p_doc->>'caminho','');
  v_ext text; v_cod text; v_seq int; v_nome text; v_quem text; v_doc jsonb;
begin
  if not (public.bvek_pode('{administrador,comercial,administrativo,contabilidade}') or public.bvek_diario_doc_pode(p_id)) then
    raise exception 'Sem permissão para anexar documento a este diário.';
  end if;
  select * into d from public.diarios_obra where id = p_id for update;
  if not found then raise exception 'Diário não encontrado.'; end if;
  if split_part(v_cam, '/', 1) <> p_id::text or split_part(v_cam, '/', 2) <> 'docs' or v_cam like '%..%' then
    raise exception 'Arquivo fora da pasta do diário.';
  end if;
  -- reenvio (internet caiu): devolve o que já está gravado
  select e into v_doc from jsonb_array_elements(d.documentos) e where e->>'id' = v_id limit 1;
  if v_doc is not null then return v_doc; end if;

  v_ext := lower(coalesce(nullif(substring(v_cam from '\.([A-Za-z0-9]{2,5})$'), ''), 'pdf'));
  select p.codigo into v_cod from public.projetos p where p.id = d.projeto_id;
  select count(*) + 1 into v_seq from jsonb_array_elements(d.documentos) e where coalesce(e->>'tipo','os') = v_tipo;
  v_nome := coalesce(v_cod, 'C000-0000')
            || case when v_tipo = 'os' then '-OS-PREENCHIDA_' else '-DOC-DIARIO_' end
            || to_char(d.data, 'YYYYMMDD') || '_' || lpad(v_seq::text, 2, '0') || '.' || v_ext;
  if public.bvek_pode('{funcionario}') then
    select nome into v_quem from public.funcionarios where id = public.bvek_meu_funcionario_id();
  else
    select coalesce(nullif(nome,''), email) into v_quem from public.perfis where id = auth.uid();
  end if;
  v_doc := jsonb_strip_nulls(jsonb_build_object(
    'id', v_id, 'tipo', v_tipo, 'caminho', v_cam, 'nome', v_nome,
    'nome_original', left(nullif(p_doc->>'nome_original',''), 150),
    'mime', nullif(p_doc->>'mime',''), 'tamanho', nullif(p_doc->>'tamanho','')::bigint,
    'obs', left(nullif(p_doc->>'obs',''), 300),
    'enviado_por', coalesce(v_quem, 'CRM'), 'enviado_uid', auth.uid(),
    'enviado_em', to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS')));
  update public.diarios_obra set documentos = documentos || jsonb_build_array(v_doc) where id = p_id;
  return v_doc;
end $$;
revoke all on function public.bvek_diario_doc_registrar(uuid, jsonb) from public, anon;
grant execute on function public.bvek_diario_doc_registrar(uuid, jsonb) to authenticated;

-- o escritório tira um anexo da lista: ele só fica marcado como "removido" (nada é apagado;
-- o arquivo continua guardado no CRM e no SharePoint, e o número _01, _02… nunca se repete)
create or replace function public.bvek_diario_doc_tirar(p_id uuid, p_doc_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; v_quem text;
begin
  if not public.bvek_pode('{administrador,comercial,administrativo,contabilidade}') then
    raise exception 'Só o escritório tira documentos do diário.';
  end if;
  select coalesce(nullif(nome,''), email) into v_quem from public.perfis where id = auth.uid();
  update public.diarios_obra
     set documentos = (select coalesce(jsonb_agg(case when e->>'id' = p_doc_id and not (e ? 'removido')
                                                     then e || jsonb_build_object('removido', true, 'removido_por', coalesce(v_quem, 'CRM'),
                                                               'removido_em', to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS'))
                                                     else e end order by o), '[]'::jsonb)
                         from jsonb_array_elements(documentos) with ordinality as x(e, o))
   where id = p_id
  returning documentos into r;
  return coalesce(r, '[]'::jsonb);
end $$;
revoke all on function public.bvek_diario_doc_tirar(uuid, text) from public, anon;
grant execute on function public.bvek_diario_doc_tirar(uuid, text) to authenticated;

-- o encarregado vê o que ele mesmo já enviou neste contrato (sem abrir os arquivos)
create or replace function public.bvek_minha_os_docs(p_projeto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('data', d.data, 'tipo', e->>'tipo', 'nome', e->>'nome',
                                               'nome_original', e->>'nome_original', 'enviado_em', e->>'enviado_em',
                                               'no_sharepoint', (e->>'sp_url') is not null)
                            order by d.data desc, e->>'enviado_em' desc), '[]'::jsonb)
    from public.diarios_obra d
    cross join lateral jsonb_array_elements(coalesce(d.documentos, '[]'::jsonb)) e
   where public.bvek_pode('{funcionario}')
     and d.projeto_id = p_projeto
     and d.data >= current_date - 60
     and e->>'enviado_uid' = auth.uid()::text
     and not (e ? 'removido')
$$;
revoke all on function public.bvek_minha_os_docs(uuid) from public, anon;
grant execute on function public.bvek_minha_os_docs(uuid) to authenticated;

-- 4. ARMAZENAMENTO: o encarregado só envia para <diário>/docs/ ------------------------
-- (compara como texto: nome de arquivo de outro bucket nunca dá erro de conversão)
create or replace function public.bvek_diario_doc_pasta(p_nome text) returns boolean
language sql stable security definer set search_path = public as $$
  select split_part(coalesce(p_nome, ''), '/', 2) = 'docs'
     and p_nome not like '%..%'
     and exists (select 1 from public.diarios_obra d
                  where d.id::text = split_part(p_nome, '/', 1)
                    and public.bvek_escalado_no_dia(d.projeto_id, d.data))
$$;
revoke all on function public.bvek_diario_doc_pasta(text) from public, anon;
grant execute on function public.bvek_diario_doc_pasta(text) to authenticated;
drop policy if exists diarios_docs_funcionario on storage.objects;
create policy diarios_docs_funcionario on storage.objects for insert to authenticated
  with check (bucket_id = 'diarios'
              and public.bvek_diario_doc_pasta(name));

-- bucket: garante PDF e fotos (já vinham da v51/v52; aqui só confere)
update storage.buckets
   set allowed_mime_types = (select array_agg(distinct x) from unnest(coalesce(allowed_mime_types, '{}') ||
                               array['application/pdf','image/jpeg','image/png','image/webp']) x)
 where id = 'diarios';

-- 5. CONFERÊNCIA -------------------------------------------------------------------
select 'coluna diarios_obra.documentos' as item,
       case when exists (select 1 from information_schema.columns where table_schema = 'public'
                          and table_name = 'diarios_obra' and column_name = 'documentos') then 'ok' else 'FALTA' end as resultado
union all
select 'função ' || f, case when exists (select 1 from pg_proc where proname = f) then 'ok' else 'FALTA' end
  from unnest(array['bvek_escalado_no_dia','bvek_diario_doc_pode','bvek_os_doc_diario','bvek_diario_doc_registrar',
                    'bvek_diario_doc_tirar','bvek_minha_os_docs','bvek_diario_doc_pasta','bvek_diario_trava']) f
union all
select 'regra de envio do encarregado (storage)',
       case when exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'diarios_docs_funcionario') then 'ok' else 'FALTA' end
union all
select 'bucket diarios aceita PDF',
       coalesce((select ('application/pdf' = any(allowed_mime_types))::text from storage.buckets where id = 'diarios'), 'bucket não existe');
