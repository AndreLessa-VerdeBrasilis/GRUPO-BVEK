-- =====================================================================
-- CRM Grupo BVEK — migração v114 (09/12/2026)
-- Nota pelo WhatsApp ligada à compra do cartão (Saídas e cartões)
--
--  1. Cartão ganha o "celular do dono" (WhatsApp). O CRM reconhece o dono
--     por esse celular, pelo termo de equipamentos (cartão entregue ao
--     funcionário e não devolvido) ou pelo e-mail do login = e-mail da ficha.
--  2. Quando o DONO do cartão manda a foto/PDF da nota pelo WhatsApp:
--       - se a fatura já foi importada, a nota é anexada à compra de mesmo
--         valor (até 7 dias de diferença) e a compra fica "justificada";
--       - se ainda não foi, entra como compra "lançada na hora" (justificada);
--         quando a fatura chegar, a importação junta sozinha.
--     Os administradores conferem em Saídas e cartões. Não vira lançamento
--     no caixa nem conta a pagar (a fatura já entra pelas Saídas).
--  3. O financeiro também pode mandar qualquer pré-lançamento para um cartão
--     (botão "Compra no cartão" nos Pré-lançamentos).
--  4. A nota que veio pelo WhatsApp abre direto na saída (sem cópia):
--     quem vê a saída vê a nota.
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- Depois publique de novo as funções ler-documento e whatsapp-webhook.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. COLUNAS NOVAS
-- ---------------------------------------------------------------------
alter table public.cartoes            add column if not exists celular          text;   -- WhatsApp do dono (só números)
alter table public.saidas             add column if not exists prelancamento_id uuid references public.fin_prelancamentos(id) on delete set null;
alter table public.fin_prelancamentos add column if not exists saida_id         uuid references public.saidas(id) on delete set null;
create index if not exists saidas_prelanc_idx on public.saidas (prelancamento_id);

-- ---------------------------------------------------------------------
-- 2. CARTÕES DE QUEM MANDOU O PRÉ-LANÇAMENTO
-- ---------------------------------------------------------------------
create or replace function public.bvek_fin_cartoes_do_remetente(p_pre uuid) returns uuid[]
language plpgsql stable security definer set search_path = public as $$
declare p record; r uuid[] := '{}'; f8 text;
begin
  select fone, funcionario_id into p from public.fin_prelancamentos where id = p_pre;
  if not found then return r; end if;
  f8 := right(regexp_replace(coalesce(p.fone, ''), '\D', '', 'g'), 8);
  -- celular do dono cadastrado no cartão
  if length(f8) = 8 then
    r := r || array(select c.id from public.cartoes c where c.ativo
                      and length(regexp_replace(coalesce(c.celular, ''), '\D', '', 'g')) >= 8
                      and right(regexp_replace(c.celular, '\D', '', 'g'), 8) = f8);
  end if;
  if p.funcionario_id is not null then
    -- cartão entregue ao funcionário (termo de equipamentos) e ainda não devolvido
    if to_regclass('public.equipamento_cautelas') is not null then
      r := r || array(select e.cartao_id from public.equipamento_cautelas e join public.cartoes c on c.id = e.cartao_id
                       where c.ativo and e.funcionario_id = p.funcionario_id and e.devolvido_em is null);
    end if;
    -- login dono do cartão com o mesmo e-mail da ficha do funcionário
    r := r || array(select c.id from public.cartoes c
                     join public.perfis pf on pf.id = c.usuario_id
                     join public.funcionarios f on f.id = p.funcionario_id
                    where c.ativo and coalesce(f.email, '') <> '' and lower(pf.email) = lower(f.email));
  end if;
  return array(select distinct x from unnest(r) x where x is not null);
end $$;
revoke all on function public.bvek_fin_cartoes_do_remetente(uuid) from public, anon;
grant execute on function public.bvek_fin_cartoes_do_remetente(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 3. PRÉ-LANÇAMENTO → COMPRA NO CARTÃO
--    p_cartao vazio = automático (só quando quem mandou é o dono do cartão)
-- ---------------------------------------------------------------------
create or replace function public.bvek_fin_pre_cartao(p_pre uuid, p_cartao uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p record; ia jsonb; v numeric; d date; donos uuid[]; c_id uuid; fin text; forma text;
  s record; sid uuid; juntou boolean := false; nota text; quem text; descr text; emp uuid;
begin
  if auth.uid() is not null and not public.bvek_pode('{administrador,administrativo}'::text[]) then
    raise exception 'Só o Administrador e o Administrativo decidem os pré-lançamentos.';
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
  if found then
    update public.saidas set
      nota_path        = coalesce(nota_path, nota),
      categoria        = coalesce(nullif(categoria, ''), nullif(ia->>'categoria', '')),
      fornecedor       = coalesce(nullif(fornecedor, ''), nullif(ia->>'favorecido', '')),
      descricao        = coalesce(nullif(descricao, ''), descr),
      comprador        = coalesce(nullif(comprador, ''), p.remetente),
      situacao         = case when situacao = 'pendente' then 'justificada' else situacao end,
      prelancamento_id = p.id
    where id = s.id;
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
  return jsonb_build_object('ok', true, 'saida_id', sid, 'juntou', juntou, 'cartao_id', c_id, 'data', d);
end $$;
revoke all on function public.bvek_fin_pre_cartao(uuid, uuid) from public, anon;
grant execute on function public.bvek_fin_pre_cartao(uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 4. NOTA DO WHATSAPP ABERTA PELA SAÍDA (quem vê a saída vê a nota)
-- ---------------------------------------------------------------------
drop policy if exists saidas_nota_whatsapp_ler on storage.objects;
create policy saidas_nota_whatsapp_ler on storage.objects for select to authenticated using (
  bucket_id = 'whatsapp'
  and exists (select 1 from public.saidas s where s.nota_path = 'whatsapp:' || storage.objects.name));

commit;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from information_schema.columns
         where (table_name = 'cartoes' and column_name = 'celular')
            or (table_name = 'saidas' and column_name = 'prelancamento_id')
            or (table_name = 'fin_prelancamentos' and column_name = 'saida_id'))                    as colunas_deve_ser_3,
       (select count(*) from pg_proc where proname in ('bvek_fin_pre_cartao','bvek_fin_cartoes_do_remetente')) as funcoes_deve_ser_2,
       (select count(*) from pg_policies where policyname = 'saidas_nota_whatsapp_ler')                         as regra_nota_deve_ser_1,
       (select count(*) from public.cartoes where ativo and coalesce(celular, '') = '')                       as cartoes_sem_celular_do_dono;
