-- =====================================================================
-- CRM Grupo BVEK — migração v125 (11/12/2026)
-- Perfil "RH" sem o Sistema Financeiro + nada duplicado no financeiro
--
-- Pedido do André:
--   1. O perfil Administrativo passa a se chamar "RH" na tela (no banco
--      continua 'administrativo': ninguém precisa ser recadastrado). Mantém
--      todos os acessos do CRM (Pagamentos a autorizar, Saídas e cartões,
--      Mensalidades, saídas de dinheiro no calendário do RH), mas NÃO entra
--      no Sistema Financeiro (/financeiro): contas, livro caixa,
--      conciliação, plano de contas e pré-lançamentos ficam só com o
--      Administrador. O RH continua LENDO as contas a pagar/pagas (calendário).
--   2. Nada duplicado:
--      a. lançamento digitado (baixa "lancei no caixa" / "já pago") e depois
--         a mesma linha chega do banco (OFX, CSV, ASAAS, Inter): o banco
--         junta sozinho — fica a linha do banco, com a ligação, a categoria e
--         os anexos do digitado; o digitado sai do saldo (não é apagado,
--         fica marcado "substituído");
--      b. comprovante de Pix/boleto que chega pelo WhatsApp e é de um
--         pagamento já lançado: é anexado ao pagamento (sozinho, quando há um
--         candidato só), sem criar conta a pagar nem lançamento novo;
--      c. nota do cartão: compra parcelada (nota com o total, fatura com a
--         parcela 01/NN) junta; nota repetida (mesma pessoa, valor e data)
--         não vira uma segunda compra — fica para o financeiro decidir.
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. ACESSO: /financeiro só Administrador
-- ---------------------------------------------------------------------
-- tabelas só do Administrador (ler, lançar, alterar, apagar)
do $$
declare t text;
begin
  foreach t in array array['fin_contas','fin_movimentos','fin_categorias','fin_prelancamentos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format($p$create policy bvek_ler on public.%I for select to authenticated using ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
    execute format($p$create policy bvek_inserir on public.%I for insert to authenticated with check ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
    execute format($p$create policy bvek_alterar on public.%I for update to authenticated using ((select public.bvek_pode('{administrador}'::text[]))) with check ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
    execute format($p$create policy bvek_apagar on public.%I for delete to authenticated using ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
  end loop;
  -- contas a pagar/pagas e a configuração: o RH só LÊ (calendário do RH); quem mexe é o Administrador
  foreach t in array array['fin_titulos','fin_config'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format($p$create policy bvek_ler on public.%I for select to authenticated using ((select public.bvek_pode('{administrador,administrativo}'::text[])))$p$, t);
    execute format($p$create policy bvek_inserir on public.%I for insert to authenticated with check ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
    execute format($p$create policy bvek_alterar on public.%I for update to authenticated using ((select public.bvek_pode('{administrador}'::text[]))) with check ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
    execute format($p$create policy bvek_apagar on public.%I for delete to authenticated using ((select public.bvek_pode('{administrador}'::text[])))$p$, t);
  end loop;
end $$;

-- arquivos dos pré-lançamentos (pasta do WhatsApp): só o Administrador
drop policy if exists fin_pre_whatsapp_ler on storage.objects;
create policy fin_pre_whatsapp_ler on storage.objects for select to authenticated using (
  bucket_id = 'whatsapp' and public.bvek_pode('{administrador}'::text[])
  and exists (select 1 from public.fin_prelancamentos p where p.bucket = 'whatsapp' and p.arquivo = storage.objects.name));

-- Mensalidades (RH) escolhem de qual conta sai o débito: só o NOME das contas, sem saldo
create or replace function public.bvek_fin_contas_lista()
returns table (id uuid, nome text, ativo boolean, ordem integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.bvek_pode('{administrador,administrativo}'::text[]) then return; end if;
  return query select c.id, c.nome, c.ativo, c.ordem::integer from public.fin_contas c order by c.ordem;
end $$;
revoke all on function public.bvek_fin_contas_lista() from public, anon;
grant execute on function public.bvek_fin_contas_lista() to authenticated;

-- Saídas e cartões (RH): "achar na fatura" passa a nota do pré-lançamento para a compra da fatura
create or replace function public.bvek_fin_pre_trocar_saida(p_pre uuid, p_saida uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not public.bvek_pode('{administrador,administrativo}'::text[]) then
    raise exception 'Sem permissão.';
  end if;
  if not exists (select 1 from public.saidas where id = p_saida and prelancamento_id = p_pre) then
    return false;   -- só troca quando a compra da fatura já recebeu essa nota
  end if;
  update public.fin_prelancamentos set saida_id = p_saida where id = p_pre;
  return found;
end $$;
revoke all on function public.bvek_fin_pre_trocar_saida(uuid, uuid) from public, anon;
grant execute on function public.bvek_fin_pre_trocar_saida(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 2. DIGITADO × LINHA DO BANCO (junta sozinho)
-- ---------------------------------------------------------------------
alter table public.fin_movimentos add column if not exists substituido_por uuid references public.fin_movimentos(id) on delete set null;
alter table public.fin_movimentos add column if not exists substituido_em  timestamptz;
create index if not exists fin_movimentos_subst_idx on public.fin_movimentos (substituido_por);

-- palavras (4+ letras) do nome, sem acento, sem as palavras genéricas — o mesmo critério do /financeiro
create or replace function public.bvek_fin_palavras(t text) returns text[]
language sql immutable set search_path = public as $$
  select coalesce(array_agg(distinct w), '{}') from regexp_split_to_table(
           translate(lower(coalesce(t, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+') w
   where length(w) >= 4 and w !~ '^[0-9]+$'
     and w <> all (array['pagamento','pagto','transferencia','transf','enviado','enviada','recebido','recebida','debito','credito',
                         'boleto','ltda','servico','servicos','para','conta','valor','referente','nota','fiscal','compra','mensalidade','pago','paga']);
$$;

create or replace function public.bvek_fin_nome_confere(p_digitado text, p_banco text) returns boolean
language sql immutable set search_path = public as $$
  select exists (select 1 from unnest(public.bvek_fin_palavras(p_digitado)) w
                  where position(w in translate(lower(coalesce(p_banco, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn')) > 0);
$$;

-- junta: fica a linha do banco; a digitada sai do saldo (marcada, não apagada)
create or replace function public.fin_juntar_digitado(p_manual uuid, p_banco uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m public.fin_movimentos; b public.fin_movimentos;
begin
  if auth.uid() is not null and not public.bvek_pode('{administrador}'::text[]) then
    raise exception 'Só o Administrador mexe no livro caixa.';
  end if;
  select * into m from public.fin_movimentos where id = p_manual for update;
  select * into b from public.fin_movimentos where id = p_banco  for update;
  if m.id is null or b.id is null then return jsonb_build_object('ok', false, 'motivo', 'Lançamento não encontrado.'); end if;
  if m.origem <> 'manual' or m.transferencia_id is not null then return jsonb_build_object('ok', false, 'motivo', 'O primeiro precisa ser um lançamento digitado.'); end if;
  if b.origem not in ('ofx','csv','asaas','inter') then return jsonb_build_object('ok', false, 'motivo', 'O segundo precisa ser uma linha do banco.'); end if;
  if m.substituido_por is not null or b.substituido_por is not null then return jsonb_build_object('ok', false, 'motivo', 'Um dos dois já foi juntado.'); end if;
  if m.conta_id <> b.conta_id or abs(m.valor - b.valor) >= 0.005 then return jsonb_build_object('ok', false, 'motivo', 'Conta ou valor diferentes.'); end if;

  -- a conta a pagar/receber ligada ao digitado passa para a linha do banco
  update public.fin_titulos set movimento_id = b.id, atualizado_em = now() where movimento_id = m.id;
  update public.fin_movimentos set
    categoria        = coalesce(nullif(b.categoria, ''), m.categoria),
    favorecido       = coalesce(nullif(b.favorecido, ''), m.favorecido),
    cliente_id       = coalesce(b.cliente_id, m.cliente_id),
    projeto_id       = coalesce(b.projeto_id, m.projeto_id),
    competencia      = coalesce(b.competencia, m.competencia),
    documento        = coalesce(nullif(b.documento, ''), m.documento),
    prelancamento_id = coalesce(b.prelancamento_id, m.prelancamento_id),
    anexos           = array(select distinct x from unnest(coalesce(b.anexos, '{}') || coalesce(m.anexos, '{}')) x),
    observacoes      = nullif(concat_ws(' · ', nullif(b.observacoes, ''), nullif(m.observacoes, ''),
                         'Juntado com o lançamento digitado de ' || to_char(m.data, 'DD/MM/YYYY') || coalesce(' por ' || m.criado_por, '')), ''),
    conciliado       = b.conciliado or m.conciliado,
    conciliado_por   = coalesce(b.conciliado_por, m.conciliado_por),
    conciliado_em    = coalesce(b.conciliado_em, m.conciliado_em),
    vinculo_tipo     = coalesce(b.vinculo_tipo, m.vinculo_tipo),
    vinculo_ref      = coalesce(b.vinculo_ref, m.vinculo_ref),
    atualizado_em    = now()
  where id = b.id;
  update public.fin_movimentos set substituido_por = b.id, substituido_em = now(), conciliado = true, atualizado_em = now(),
         observacoes = nullif(concat_ws(' · ', nullif(observacoes, ''), 'Substituído pela linha do banco de ' || to_char(b.data, 'DD/MM/YYYY')), '')
   where id = m.id;
  return jsonb_build_object('ok', true, 'banco', b.id, 'digitado', m.id);
end $$;
revoke all on function public.fin_juntar_digitado(uuid, uuid) from public, anon;
grant execute on function public.fin_juntar_digitado(uuid, uuid) to authenticated, service_role;

-- linha nova do banco: procura o digitado igual (mesma conta e valor, até 5 dias)
--   • junta com o de nome que confere (o mais perto da data);
--   • ou, se só houver um e ele não tiver nome para conferir, junta com ele;
--   • senão não mexe (a Conciliação mostra o botão "Igual ao digitado — juntar").
create or replace function public.fin_movimentos_junta_digitado() returns trigger
language plpgsql security definer set search_path = public as $$
declare alvo uuid; n integer; sem_nome boolean;
begin
  if new.origem not in ('ofx','csv','asaas','inter') or new.substituido_por is not null then return new; end if;
  select m.id into alvo from public.fin_movimentos m
   where m.origem = 'manual' and m.transferencia_id is null and m.substituido_por is null
     and m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5
     and public.bvek_fin_nome_confere(concat_ws(' ', m.favorecido, m.descricao), new.descricao)
   order by abs(m.data - new.data), m.criado_em limit 1;
  if alvo is null then
    select count(*), bool_and(coalesce(array_length(public.bvek_fin_palavras(concat_ws(' ', m.favorecido, m.descricao)), 1), 0) = 0), min(m.id::text)::uuid
      into n, sem_nome, alvo
      from public.fin_movimentos m
     where m.origem = 'manual' and m.transferencia_id is null and m.substituido_por is null
       and m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5;
    if n <> 1 or not sem_nome then alvo := null; end if;
  end if;
  if alvo is not null then
    begin
      perform public.fin_juntar_digitado(alvo, new.id);
    exception when others then
      raise warning 'fin_juntar_digitado: %', sqlerrm;   -- não trava a importação; a Conciliação mostra o botão
    end;
  end if;
  return new;
end $$;
drop trigger if exists fin_movimentos_junta_digitado on public.fin_movimentos;
create trigger fin_movimentos_junta_digitado after insert on public.fin_movimentos
  for each row execute function public.fin_movimentos_junta_digitado();

-- ---------------------------------------------------------------------
-- 3. COMPROVANTE DO WHATSAPP → PAGAMENTO JÁ LANÇADO (só anexa)
-- ---------------------------------------------------------------------
alter table public.pagamentos_autorizacao add column if not exists comprovante text;   -- 'whatsapp:caminho' ou caminho na pasta financeiro
alter table public.fin_prelancamentos     add column if not exists pagamento_id uuid references public.pagamentos_autorizacao(id) on delete set null;
alter table public.fin_prelancamentos     add column if not exists titulo_id    uuid references public.fin_titulos(id) on delete set null;

-- quem vê o pagamento vê o comprovante (Administrador e RH)
drop policy if exists pagamento_comprovante_ler on storage.objects;
create policy pagamento_comprovante_ler on storage.objects for select to authenticated using (
  bucket_id = 'whatsapp' and public.bvek_pode('{administrador,administrativo}'::text[])
  and exists (select 1 from public.pagamentos_autorizacao g where g.comprovante = 'whatsapp:' || storage.objects.name));

-- p_pag / p_tit vazios = automático: só quando há UM candidato
--   (mesmo valor ao centavo, até 10 dias do vencimento/pagamento, ainda sem comprovante)
create or replace function public.bvek_fin_pre_pagamento(p_pre uuid, p_pag uuid default null, p_tit uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p record; ia jsonb; v numeric; d date; forma text; arq text; quem text;
  n_pag integer; n_tit integer; rg record; rt record; descr text;
begin
  if auth.uid() is not null and not public.bvek_pode('{administrador}'::text[]) then
    raise exception 'Só o Administrador decide os pré-lançamentos.';
  end if;
  select * into p from public.fin_prelancamentos where id = p_pre for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'Pré-lançamento não encontrado.'); end if;
  if p.situacao <> 'pendente' then return jsonb_build_object('ok', false, 'motivo', 'Este pré-lançamento já foi decidido.'); end if;
  if p.arquivo is null then return jsonb_build_object('ok', false, 'motivo', 'Sem arquivo para anexar.'); end if;
  ia := coalesce(p.ia, '{}'::jsonb);
  v := case when coalesce(ia->>'valor', '') ~ '^-?[0-9]+(\.[0-9]+)?$' then (ia->>'valor')::numeric end;
  forma := lower(coalesce(ia->>'forma', ''));
  d := coalesce(case when coalesce(ia->>'data_pagamento', '') ~ '^\d{4}-\d{2}-\d{2}$' then (ia->>'data_pagamento')::date end,
                case when coalesce(ia->>'data_emissao', '')   ~ '^\d{4}-\d{2}-\d{2}$' then (ia->>'data_emissao')::date end,
                (p.criado_em at time zone 'America/Sao_Paulo')::date);
  arq := case when p.bucket = 'whatsapp' then 'whatsapp:' || p.arquivo else p.arquivo end;
  quem := coalesce((select nullif(nome, '') from public.perfis where id = auth.uid()),
                   case when p_pag is null and p_tit is null then 'Automático (comprovante do pagamento)' else 'Sistema' end);

  if p_pag is null and p_tit is null then
    -- automático: precisa de valor, não pode ser cartão nem recebimento, e só com um candidato
    if v is null or v <= 0 then return jsonb_build_object('ok', false, 'motivo', 'Sem valor lido.'); end if;
    if coalesce(ia->>'tipo', 'pagar') = 'receber' then return jsonb_build_object('ok', false, 'motivo', 'É um recebimento.'); end if;
    if forma = 'cartao' or coalesce(ia->>'cartao_final', '') <> '' then return jsonb_build_object('ok', false, 'motivo', 'Compra no cartão.'); end if;
    select count(*), min(id::text)::uuid into n_pag, p_pag from public.pagamentos_autorizacao g
     where g.situacao in ('pendente','autorizado') and g.comprovante is null and abs(g.valor - v) < 0.005
       and abs(coalesce(g.vencimento, g.autorizado_em::date, g.criado_em::date) - d) <= 10;
    select count(*), min(id::text)::uuid into n_tit, p_tit from public.fin_titulos t
     where t.tipo = 'pagar' and t.origem = 'manual' and t.situacao <> 'cancelado' and t.prelancamento_id is null
       and coalesce(array_length(t.anexos, 1), 0) = 0
       and abs(coalesce(t.valor_pago, t.valor) - v) < 0.005 and abs(coalesce(t.pago_em, t.vencimento, d) - d) <= 10;
    if n_pag + n_tit <> 1 then
      return jsonb_build_object('ok', false, 'motivo', case when n_pag + n_tit = 0 then 'Nenhum pagamento lançado com este valor.' else 'Mais de um pagamento possível: escolha qual.' end);
    end if;
    if n_pag = 1 then p_tit := null; else p_pag := null; end if;
  end if;

  if p_pag is not null then
    select * into rg from public.pagamentos_autorizacao where id = p_pag for update;
    if not found then return jsonb_build_object('ok', false, 'motivo', 'Pagamento não encontrado.'); end if;
    update public.pagamentos_autorizacao set comprovante = coalesce(comprovante, arq) where id = rg.id;
    -- a saída do contrato (Saídas e cartões) mostra o comprovante
    update public.saidas set nota_path = coalesce(nota_path, arq), atualizado_em = now() where pagamento_id = rg.id;
    -- se o pagamento já teve baixa no /financeiro, o comprovante vai para a baixa e para a linha do extrato
    update public.fin_titulos set anexos = anexos || arq, atualizado_em = now()
     where origem = 'pagamento' and ref = rg.id::text and not (arq = any(anexos));
    update public.fin_movimentos m set anexos = m.anexos || arq, atualizado_em = now()
      from public.fin_titulos t where t.origem = 'pagamento' and t.ref = rg.id::text and t.movimento_id = m.id and not (arq = any(m.anexos));
    descr := coalesce(rg.descricao, rg.favorecido);
    update public.fin_prelancamentos set situacao = 'aprovado', decidido_por = quem, decidido_em = now(), pagamento_id = rg.id where id = p.id;
    return jsonb_build_object('ok', true, 'pagamento_id', rg.id, 'descricao', descr);
  end if;

  select * into rt from public.fin_titulos where id = p_tit for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'Conta não encontrada.'); end if;
  update public.fin_titulos set anexos = case when arq = any(anexos) then anexos else anexos || arq end,
         prelancamento_id = coalesce(prelancamento_id, p.id), atualizado_em = now() where id = rt.id;
  if rt.movimento_id is not null then
    update public.fin_movimentos set anexos = anexos || arq, atualizado_em = now() where id = rt.movimento_id and not (arq = any(anexos));
  end if;
  update public.fin_prelancamentos set situacao = 'aprovado', decidido_por = quem, decidido_em = now(), titulo_id = rt.id where id = p.id;
  return jsonb_build_object('ok', true, 'titulo_id', rt.id, 'descricao', rt.descricao);
end $$;
revoke all on function public.bvek_fin_pre_pagamento(uuid, uuid, uuid) from public, anon;
grant execute on function public.bvek_fin_pre_pagamento(uuid, uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 4. NOTA DO CARTÃO (v114) + nota repetida + compra parcelada
-- ---------------------------------------------------------------------
create or replace function public.bvek_fin_pre_cartao(p_pre uuid, p_cartao uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p record; ia jsonb; v numeric; d date; donos uuid[]; c_id uuid; fin text; forma text;
  s record; sid uuid; juntou boolean := false; nota text; quem text; descr text; emp uuid;
  rep record; np integer := null;
begin
  if auth.uid() is not null and not public.bvek_pode('{administrador}'::text[]) then
    raise exception 'Só o Administrador decide os pré-lançamentos.';
  end if;
  select * into p from public.fin_prelancamentos where id = p_pre for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'Pré-lançamento não encontrado.'); end if;
  if p.situacao <> 'pendente' then return jsonb_build_object('ok', false, 'motivo', 'Este pré-lançamento já foi decidido.'); end if;
  ia := coalesce(p.ia, '{}'::jsonb);
  if coalesce((ia->>'nao_e_documento')::boolean, false) then return jsonb_build_object('ok', false, 'motivo', 'A IA não reconheceu um documento financeiro.'); end if;
  v := case when coalesce(ia->>'valor', '') ~ '^-?[0-9]+(\.[0-9]+)?$' then (ia->>'valor')::numeric end;
  if v is null or v <= 0 then return jsonb_build_object('ok', false, 'motivo', 'Sem valor lido. Use Conta a pagar ou Lançar no caixa.'); end if;
  if coalesce(ia->>'tipo', 'pagar') = 'receber' then return jsonb_build_object('ok', false, 'motivo', 'É um recebimento, não uma compra.'); end if;
  forma := lower(coalesce(ia->>'forma', ''));
  d := coalesce(case when coalesce(ia->>'data_pagamento', '') ~ '^\d{4}-\d{2}-\d{2}$' then (ia->>'data_pagamento')::date end,
                case when coalesce(ia->>'data_emissao', '')   ~ '^\d{4}-\d{2}-\d{2}$' then (ia->>'data_emissao')::date end,
                (p.criado_em at time zone 'America/Sao_Paulo')::date);
  fin := nullif(right(regexp_replace(coalesce(ia->>'cartao_final', ''), '\D', '', 'g'), 4), '');

  if p_cartao is not null then
    c_id := p_cartao;
    if not exists (select 1 from public.cartoes where id = c_id) then return jsonb_build_object('ok', false, 'motivo', 'Cartão não encontrado.'); end if;
  else
    -- automático: só compra no cartão de quem mandou
    if forma in ('pix', 'boleto', 'dinheiro', 'transferencia') then
      return jsonb_build_object('ok', false, 'motivo', 'O documento indica pagamento por ' || forma || '.');
    end if;
    if coalesce(ia->>'vencimento', '') <> '' and not coalesce((ia->>'ja_pago')::boolean, false) then
      return jsonb_build_object('ok', false, 'motivo', 'Documento a vencer (boleto/fatura), não é compra no cartão.');
    end if;
    donos := public.bvek_fin_cartoes_do_remetente(p_pre);
    if coalesce(array_length(donos, 1), 0) = 0 then return jsonb_build_object('ok', false, 'motivo', 'Quem mandou não é dono de cartão.'); end if;
    if fin is not null then
      select id into c_id from public.cartoes where id = any(donos) and final = fin limit 1;
      if c_id is null then return jsonb_build_object('ok', false, 'motivo', 'O cartão do cupom (final ' || fin || ') não é de quem mandou.'); end if;
    elsif array_length(donos, 1) = 1 then
      c_id := donos[1];
    else
      return jsonb_build_object('ok', false, 'motivo', 'Quem mandou tem mais de um cartão: escolha qual.');
    end if;

    -- v125: a mesma nota mandada de novo (mesma pessoa, mesmo valor, mesma data, já lançada no cartão) → não lança outra
    select o.id, o.criado_em into rep from public.fin_prelancamentos o
     where o.id <> p.id and o.situacao = 'aprovado' and o.saida_id is not null
       and coalesce(o.fone, o.remetente, '') = coalesce(p.fone, p.remetente, '')
       and coalesce(o.ia->>'valor', '') ~ '^-?[0-9]+(\.[0-9]+)?$' and abs((o.ia->>'valor')::numeric - v) < 0.005
       and coalesce(o.ia->>'data_pagamento', o.ia->>'data_emissao', '') = coalesce(p.ia->>'data_pagamento', p.ia->>'data_emissao', '')
     limit 1;
    if rep.id is not null then
      return jsonb_build_object('ok', false, 'repetida', true,
        'motivo', 'Parece a mesma nota já lançada em ' || to_char(rep.criado_em at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') || '. Se for outra compra igual, use "Compra no cartão".');
    end if;
  end if;

  select empresa_id into emp from public.cartoes where id = c_id;
  nota  := case when p.arquivo is null then null when p.bucket = 'whatsapp' then 'whatsapp:' || p.arquivo else p.arquivo end;
  quem  := coalesce((select nullif(nome, '') from public.perfis where id = auth.uid()),
                    case when p_cartao is null then 'Automático (dono do cartão)' else 'Sistema' end);
  descr := coalesce(nullif(btrim(p.texto), ''), nullif(ia->>'descricao', ''));

  -- a compra já veio da fatura? mesmo cartão, mesmo valor, até 7 dias
  select * into s from public.saidas
   where cartao_id = c_id and origem = 'extrato' and prelancamento_id is null and situacao <> 'conferida'
     and abs(valor - v) < 0.005 and abs(data - d) <= 7
   order by (nota_path is not null), abs(data - d) limit 1;
  -- v125: compra parcelada — a nota tem o total, a fatura tem a parcela 01/NN
  if not found then
    select * into s from public.saidas
     where cartao_id = c_id and origem = 'extrato' and prelancamento_id is null and situacao <> 'conferida'
       and coalesce(parcela, '') ~ '^0?1/[0-9]{1,2}$' and split_part(parcela, '/', 2)::int > 1
       and abs(valor * split_part(parcela, '/', 2)::int - v) <= 0.01 * split_part(parcela, '/', 2)::int
       and abs(data - d) <= 7
     order by (nota_path is not null), abs(data - d) limit 1;
    if found then np := split_part(s.parcela, '/', 2)::int; end if;
  end if;
  if s.id is not null then
    update public.saidas set
      nota_path        = coalesce(nota_path, nota),
      categoria        = coalesce(nullif(categoria, ''), nullif(ia->>'categoria', '')),
      fornecedor       = coalesce(nullif(fornecedor, ''), nullif(ia->>'favorecido', '')),
      descricao        = coalesce(nullif(descricao, ''), descr),
      comprador        = coalesce(nullif(comprador, ''), p.remetente),
      situacao         = case when situacao = 'pendente' then 'justificada' else situacao end,
      prelancamento_id = p.id,
      observacoes      = case when np is null then observacoes
                              else nullif(concat_ws(' · ', nullif(observacoes, ''), 'Compra parcelada: nota de R$ ' || replace(to_char(v, 'FM9999999990.00'), '.', ',') || ' em ' || np || '×'), '') end
    where id = s.id;
    -- parcelas seguintes que já vieram em outras faturas: levam a mesma nota e justificativa
    if np is not null then
      update public.saidas x set
        nota_path  = coalesce(x.nota_path, nota),
        categoria  = coalesce(nullif(x.categoria, ''), nullif(ia->>'categoria', '')),
        fornecedor = coalesce(nullif(x.fornecedor, ''), nullif(ia->>'favorecido', '')),
        descricao  = coalesce(nullif(x.descricao, ''), descr),
        comprador  = coalesce(nullif(x.comprador, ''), p.remetente),
        situacao   = case when x.situacao = 'pendente' then 'justificada' else x.situacao end
       where x.cartao_id = c_id and x.origem = 'extrato' and x.id <> s.id
         and coalesce(x.parcela, '') ~ ('^[0-9]{1,2}/0?' || np || '$') and abs(x.valor - s.valor) < 0.005
         and x.data = s.data;
    end if;
    sid := s.id; juntou := true; d := s.data;
  else
    insert into public.saidas (cartao_id, forma, data, valor, origem, categoria, fornecedor, descricao, comprador,
                               nota_path, situacao, empresa_id, prelancamento_id, criado_por, observacoes)
    values (c_id, 'cartao', d, round(v, 2), 'manual', nullif(ia->>'categoria', ''), nullif(ia->>'favorecido', ''), descr,
            p.remetente, nota, 'justificada', emp, p.id, 'WhatsApp',
            'Nota enviada por ' || coalesce(p.remetente, 'WhatsApp') || ' (pré-lançamento). A importação da fatura junta com a compra.')
    returning id into sid;
  end if;

  update public.fin_prelancamentos
     set situacao = 'aprovado', decidido_por = quem, decidido_em = now(), saida_id = sid
   where id = p.id;
  return jsonb_build_object('ok', true, 'saida_id', sid, 'juntou', juntou, 'cartao_id', c_id, 'data', d, 'parcelas', np);
end $$;
revoke all on function public.bvek_fin_pre_cartao(uuid, uuid) from public, anon;
grant execute on function public.bvek_fin_pre_cartao(uuid, uuid) to authenticated, service_role;

commit;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'quem lê fin_movimentos' as item, (select string_agg(qual, ' | ') from pg_policies where tablename = 'fin_movimentos' and policyname = 'bvek_ler') as valor
union all select 'quem lê fin_titulos', (select string_agg(qual, ' | ') from pg_policies where tablename = 'fin_titulos' and policyname = 'bvek_ler')
union all select 'coluna substituido_por', (select count(*)::text from information_schema.columns where table_name = 'fin_movimentos' and column_name = 'substituido_por')
union all select 'coluna comprovante (pagamentos)', (select count(*)::text from information_schema.columns where table_name = 'pagamentos_autorizacao' and column_name = 'comprovante')
union all select 'gatilho junta digitado', (select count(*)::text from pg_trigger where tgname = 'fin_movimentos_junta_digitado')
union all select 'funções novas', (select string_agg(proname, ', ') from pg_proc where proname in ('fin_juntar_digitado','bvek_fin_pre_pagamento','bvek_fin_contas_lista','bvek_fin_pre_trocar_saida'))
union all select 'digitados já repetidos hoje (confira na Conciliação)', (select count(*)::text from public.fin_movimentos m
   where m.origem = 'manual' and m.substituido_por is null and m.transferencia_id is null
     and exists (select 1 from public.fin_movimentos b where b.origem in ('ofx','csv','asaas','inter') and b.substituido_por is null
                  and b.conta_id = m.conta_id and abs(b.valor - m.valor) < 0.005 and abs(b.data - m.data) <= 5))
union all select 'perfis RH (administrativo)', (select count(*)::text from public.perfis where perfil = 'administrativo');
