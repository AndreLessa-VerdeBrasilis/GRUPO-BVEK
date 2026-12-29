-- =====================================================================
-- CRM v151: nota fiscal enviada por e-mail → card "A receber", ordem de
--           compra do cliente no contrato e card da obra no Diário
-- Pedido do André (29/dez/2026). RODE A v150 ANTES DESTA.
--
--   1. O pedido do cliente (OC) passa a saber de qual PROPOSTA é: o e-mail do
--      cliente traz o PDF da nossa proposta anexado (C###-NNNN-PRP-SSSS).
--      O número da OC aparece no contrato.
--   2. A nota que o financeiro manda ao cliente (com o XML) é lida no e-mail e
--      registrada sozinha quando tudo bate: CNPJ nosso, número da OC levando a
--      um lugar só, CNPJ do cliente igual, proposta fechada e com contrato.
--      Senão fica em "Notas do e-mail" para conferir, com o motivo.
--   3. Um card por obra em andamento na aba Diário de obra (sem valores).
--
-- Nada é apagado. Só preenche campos em branco dos pedidos que já existem.
-- Pode rodar mais de uma vez.
-- =====================================================================
do $$ begin
  if to_regclass('public.recebimentos_proposta') is null then
    raise exception 'Rode antes a migração v150 (migracao_crm_v150_a_receber_recebimentos.sql).';
  end if;
end $$;

begin;

-- 1. Colunas e tabela -----------------------------------------------------------
alter table public.pedidos_cliente add column if not exists card_id uuid references public.cards(id) on delete set null;
create index if not exists pedidos_cliente_card_idx on public.pedidos_cliente (card_id);
alter table public.projetos add column if not exists ordem_compra text;  -- números dos pedidos do cliente (preenchido sozinho)
alter table public.pedidos_config add column if not exists caixas_notas text[] not null default '{financeiro@engekat.com.br,financeiro@verdebrasilis.com.br}';
alter table public.pedidos_config add column if not exists notas_lidas jsonb not null default '{}'::jsonb;  -- {caixa: até quando já leu}
alter table public.pedidos_config add column if not exists notas_resultado text;
grant select (caixas_notas, notas_lidas, notas_resultado) on public.pedidos_config to authenticated;
-- e-mail da Engekat é interno: a nossa nota não é pedido do cliente
update public.pedidos_config set ignorar_dominios = array_append(ignorar_dominios, 'engekat.com.br') where not ('engekat.com.br' = any(ignorar_dominios));

create table if not exists public.notas_email (
  id             uuid primary key default gen_random_uuid(),
  chave          text not null,             -- chave da NFS-e (a mesma nota nunca entra duas vezes)
  numero         text,
  serie          text,
  codigo         text,
  emissao        date,
  competencia    date,
  valor          numeric(14,2),
  valor_liquido  numeric(14,2),
  descricao      text,
  prestador_doc  text,
  tomador_doc    text,
  tomador_nome   text,
  oc             text,                      -- número da OC citado no assunto ou na nota
  numeros        text[] not null default '{}',  -- todos os números citados (para achar o pedido)
  pdf_caminho    text,                      -- pasta "portal"
  xml_caminho    text,
  email_id       text,
  email_caixa    text,
  email_de       text,
  email_assunto  text,
  email_data     timestamptz,
  email_link     text,
  situacao       text not null default 'a_conferir',  -- a_conferir · registrada · descartada
  motivo         text,                      -- por que não entrou sozinha
  aviso          text,                      -- entrou, mas falta conferir algo
  nota_id        uuid references public.notas_fiscais(id) on delete set null,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
create unique index if not exists notas_email_chave_uk on public.notas_email (chave);
create index if not exists notas_email_sit_idx on public.notas_email (situacao);
alter table public.notas_email drop constraint if exists notas_email_sit_chk;
alter table public.notas_email add constraint notas_email_sit_chk check (situacao in ('a_conferir','registrada','descartada'));

alter table public.notas_email enable row level security;
revoke all on public.notas_email from anon, authenticated;
grant select, update on public.notas_email to authenticated;
drop policy if exists bvek_ler     on public.notas_email;
drop policy if exists bvek_alterar on public.notas_email;
create policy bvek_ler     on public.notas_email for select to authenticated using ((select public.bvek_pode('{administrador}'::text[])));
create policy bvek_alterar on public.notas_email for update to authenticated using ((select public.bvek_pode('{administrador}'::text[]))) with check ((select public.bvek_pode('{administrador}'::text[])));
drop trigger if exists bvek_cfin_so_consulta on public.notas_email;
create trigger bvek_cfin_so_consulta before insert or update or delete on public.notas_email
  for each statement execute function public.bvek_cfin_so_consulta();

-- 2. De qual proposta é este texto? -----------------------------------------------
-- Usa o cliente (C###) e a sequência (SSSS): o NNNN do meio muda quando o contrato
-- é criado. Entre as versões vale a que foi fechada. Dois números diferentes = não decide.
create or replace function public.bvek_card_da_proposta(p_texto text) returns uuid
language sql stable security definer set search_path = public as $$
  with n as (
    select distinct upper(m[1]) as cli, m[2] as seq from regexp_matches(coalesce(p_texto, ''), '(C[0-9]{3,})-[0-9]{4}-PRP-([0-9]{4})', 'gi') m
  )
  select c.id from public.cards c join n on split_part(c.numero_proposta, '-', 1) = n.cli and split_part(c.numero_proposta, '-PRP-', 2) = n.seq
   where (select count(*) from n) = 1 and not c.solicitacao and c.etapa <> 'perdida'
   order by (c.etapa in ('fechada','a_receber','concluida')) desc, (c.etapa <> 'revisada') desc, c.versao desc nulls last limit 1
$$;
revoke all on function public.bvek_card_da_proposta(text) from public, anon, authenticated;

create or replace function public.bvek_pedido_texto(p public.pedidos_cliente) returns text
language sql immutable as $$
  select concat_ws(' ', p.email_assunto, p.email_trecho, (select string_agg(a->>'nome', ' ') from jsonb_array_elements(coalesce(p.arquivos, '[]'::jsonb)) a))
$$;

create or replace function public.bvek_pedido_ligar() returns trigger
language plpgsql security definer set search_path = public as $$
declare c public.cards;
begin
  if tg_op = 'INSERT' and new.card_id is null and new.origem = 'email' then
    new.card_id := public.bvek_card_da_proposta(public.bvek_pedido_texto(new));
  end if;
  if new.card_id is not null then
    select * into c from public.cards where id = new.card_id;
    new.projeto_id := case when tg_op = 'INSERT' and new.origem = 'email' then coalesce(c.projeto_id, new.projeto_id) else coalesce(new.projeto_id, c.projeto_id) end;
    new.cliente_id := case when tg_op = 'INSERT' and new.origem = 'email' then coalesce(c.cliente_id, new.cliente_id) else coalesce(new.cliente_id, c.cliente_id) end;
    new.empresa_id := coalesce(new.empresa_id, c.empresa_id);
    -- o cliente mandou o número e a nossa proposta: já está classificado
    if tg_op = 'INSERT' and new.origem = 'email' and new.situacao = 'a_classificar' and new.numero ~ '[0-9]{4,}' then
      new.situacao := 'ativo'; new.classificado_por := 'Automático (proposta citada no e-mail)'; new.classificado_em := now();
    end if;
  end if;
  return new;
end $$;
drop trigger if exists pedido_ligar on public.pedidos_cliente;
create trigger pedido_ligar before insert or update of card_id, projeto_id on public.pedidos_cliente
  for each row execute function public.bvek_pedido_ligar();

-- 3. Registrar a nota que veio do e-mail --------------------------------------------
-- p_projeto/p_card preenchidos = escolha feita à mão na tela
create or replace function public.bvek_nota_email_registrar(p_id uuid, p_projeto uuid default null, p_card uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  e public.notas_email; c public.cards; pj public.projetos; cli public.clientes; pd public.pedidos_cliente;
  v_emp uuid; v_nota uuid; v_motivo text; v_aviso text; v_qtd integer; v_doc text; v_prazo integer; v_parc uuid; v_portal uuid; v_nums text[];
begin
  select * into e from public.notas_email where id = p_id for update;
  if not found or e.situacao <> 'a_conferir' then return e.situacao; end if;
  select id into v_emp from public.empresas where regexp_replace(coalesce(cnpj, ''), '\D', '', 'g') = e.prestador_doc and e.prestador_doc <> '' order by id limit 1;

  -- números para achar o pedido: a OC citada; sem ela, os outros números da nota com 5 algarismos ou mais
  v_nums := array[regexp_replace(coalesce(e.oc, ''), '\D', '', 'g')];
  if not exists (select 1 from public.pedidos_cliente where situacao <> 'descartado' and length(v_nums[1]) >= 4 and regexp_replace(coalesce(numero, ''), '\D', '', 'g') = v_nums[1]) then
    select coalesce(array_agg(x), '{}') into v_nums from unnest(e.numeros) x where length(x) >= 5;
  end if;

  -- já registrada à mão? completa os arquivos e pronto
  select n.id into v_nota from public.notas_fiscais n
   where n.chave_acesso = e.chave
      or (ltrim(n.numero, '0') = ltrim(e.numero, '0') and (v_emp is null or n.empresa_id is null or n.empresa_id = v_emp)
          and (n.valor = e.valor or (e.valor is null and n.data_emissao between date_trunc('month', e.emissao) and date_trunc('month', e.emissao) + interval '1 month')))
   order by (n.chave_acesso = e.chave) desc nulls last limit 1;
  if v_nota is not null then
    update public.notas_fiscais set chave_acesso = coalesce(chave_acesso, e.chave), pdf_caminho = coalesce(pdf_caminho, e.pdf_caminho), xml_caminho = coalesce(xml_caminho, e.xml_caminho),
           valor_liquido = coalesce(valor_liquido, e.valor_liquido), atualizado_em = now() where id = v_nota;
    update public.notas_email set situacao = 'registrada', nota_id = v_nota, motivo = null, aviso = 'já estava registrada', atualizado_em = now() where id = p_id;
    return 'registrada';
  end if;

  if v_emp is null then v_motivo := 'O CNPJ de quem emitiu não é de nenhuma empresa cadastrada.';
  elsif e.valor is null or e.numero is null or e.emissao is null then v_motivo := 'O e-mail veio sem o XML: preencha a nota à mão.';
  elsif p_projeto is not null then
    select * into pj from public.projetos where id = p_projeto;
    if p_card is not null then select * into c from public.cards where id = p_card and projeto_id = p_projeto; end if;
    select * into pd from public.pedidos_cliente p where p.projeto_id = p_projeto and p.situacao <> 'descartado' and regexp_replace(coalesce(p.numero, ''), '\D', '', 'g') = any(v_nums) order by p.criado_em limit 1;
  else
    -- pelo número da OC (o mesmo número pode ter vindo em vários e-mails: vale o destino, não a quantidade)
    select count(distinct coalesce(card_id, projeto_id)) into v_qtd from public.pedidos_cliente
     where situacao <> 'descartado' and coalesce(card_id, projeto_id) is not null and length(regexp_replace(coalesce(numero, ''), '\D', '', 'g')) >= 4
       and regexp_replace(numero, '\D', '', 'g') = any(v_nums);
    if v_qtd > 1 then v_motivo := 'O número da ordem de compra aparece em mais de um contrato ou proposta.';
    elsif v_qtd = 1 then
      select * into pd from public.pedidos_cliente
       where situacao <> 'descartado' and coalesce(card_id, projeto_id) is not null and regexp_replace(numero, '\D', '', 'g') = any(v_nums) order by criado_em limit 1;
      select * into c from public.cards where id = pd.card_id;
    else
      -- ou pelo número da nossa proposta citado na nota
      select * into c from public.cards where id = public.bvek_card_da_proposta(concat_ws(' ', e.email_assunto, e.descricao));
    end if;
    if v_motivo is null then
      if c.id is not null and c.etapa not in ('fechada','a_receber','concluida') then v_motivo := 'A proposta ' || coalesce(c.numero_proposta, c.titulo) || ' ainda não está em Fechadas.';
      elsif coalesce(c.projeto_id, pd.projeto_id) is null then
        v_motivo := case when c.id is not null then 'A proposta ' || coalesce(c.numero_proposta, c.titulo) || ' ainda não tem contrato.'
                         when e.oc is not null then 'Não achei a ordem de compra ' || e.oc || ' em nenhum pedido do cliente.' else 'A nota não cita ordem de compra nem proposta.' end;
      else select * into pj from public.projetos where id = coalesce(c.projeto_id, pd.projeto_id); end if;
    end if;
  end if;
  if v_motivo is null and pj.id is null then v_motivo := 'Contrato não encontrado.'; end if;
  if v_motivo is null then
    select * into cli from public.clientes where id = pj.cliente_id;
    v_doc := regexp_replace(coalesce(cli.documento, ''), '\D', '', 'g');
    -- matriz e filial têm a mesma raiz (8 primeiros números)
    if p_projeto is null and v_doc <> '' and coalesce(e.tomador_doc, '') <> '' and left(v_doc, 8) <> left(e.tomador_doc, 8) then
      v_motivo := 'A nota é para ' || coalesce(e.tomador_nome, e.tomador_doc) || ', mas o contrato ' || pj.codigo || ' é de ' || cli.nome || '.';
    end if;
  end if;
  if v_motivo is not null then
    update public.notas_email set motivo = v_motivo, atualizado_em = now() where id = p_id and motivo is distinct from v_motivo;
    return 'a_conferir';
  end if;

  -- contrato com uma proposta só: é ela
  if c.id is null then
    select count(*) into v_qtd from public.cards where projeto_id = pj.id and etapa in ('fechada','a_receber','concluida') and not solicitacao;
    if v_qtd = 1 then select * into c from public.cards where projeto_id = pj.id and etapa in ('fechada','a_receber','concluida') and not solicitacao; end if;
  end if;

  begin
    update public.notas_email set situacao = 'registrada', motivo = null, atualizado_em = now() where id = p_id; -- antes de tudo: os gatilhos abaixo não tentam de novo
    if pd.id is null and e.oc is not null then
      insert into public.pedidos_cliente (projeto_id, card_id, cliente_id, empresa_id, tipo, numero, data_pedido, situacao, origem, criado_por, observacoes)
      values (pj.id, c.id, pj.cliente_id, v_emp, 'Ordem de compra', e.oc, e.emissao, 'ativo', 'manual', 'Captura no e-mail', 'Número lido na nota fiscal ' || e.numero) returning * into pd;
    end if;
    -- prazo: o da proposta; senão o da última nota deste cliente; senão 30 dias
    v_prazo := case when c.pagamento->>'dias' ~ '^[0-9]{1,3}$' and (c.pagamento->>'dias')::int > 0 then (c.pagamento->>'dias')::int end;
    if v_prazo is null then select prazo_dias into v_prazo from public.notas_fiscais where cliente_id = pj.cliente_id and prazo_dias > 0 order by data_emissao desc limit 1; end if;
    v_prazo := coalesce(v_prazo, 30);
    if e.pdf_caminho is not null and v_doc <> '' and left(v_doc, 8) = left(coalesce(e.tomador_doc, ''), 8) then
      insert into public.portal_arquivos (projeto_id, categoria, titulo, numero, data_documento, caminho, arquivo_nome, visivel, criado_por)
      values (pj.id, 'nota_fiscal', 'Nota fiscal ' || e.numero, e.numero, e.emissao, e.pdf_caminho, 'NF ' || e.numero || '.pdf', true, 'Captura no e-mail') returning id into v_portal;
    end if;
    insert into public.notas_fiscais (projeto_id, cliente_id, empresa_id, pedido_id, numero, serie, codigo_verificacao, chave_acesso, data_emissao, competencia, valor, valor_liquido,
                                      descricao, prazo_dias, vencimento, situacao, tomador_nome, tomador_doc, prestador_doc, pdf_caminho, xml_caminho, portal_arquivo_id, observacoes, criado_por)
    values (pj.id, pj.cliente_id, v_emp, pd.id, e.numero, e.serie, e.codigo, e.chave, e.emissao, e.competencia, e.valor, e.valor_liquido,
            left(e.descricao, 200), v_prazo, e.emissao + v_prazo, 'emitida', e.tomador_nome, e.tomador_doc, e.prestador_doc, e.pdf_caminho, e.xml_caminho, v_portal,
            'Lida no e-mail de ' || coalesce(e.email_de, '') || '. Vencimento calculado (' || v_prazo || ' dias): confira.', 'Captura no e-mail') returning id into v_nota;

    -- card "A receber": o recebimento certo é o da proposta da OC (a v150 liga pelo valor dentro do contrato)
    if c.id is not null and not exists (select 1 from public.contratos_recorrentes k where k.card_id = c.id) then
      update public.recebimentos_proposta set nota_id = null, atualizado_em = now() where nota_id = v_nota and card_id <> c.id;
      if not exists (select 1 from public.recebimentos_proposta where nota_id = v_nota) then
        select id into v_parc from public.recebimentos_proposta where card_id = c.id and nota_id is null and abs(valor - e.valor) < 0.01 order by vencimento nulls last, ordem limit 1;
        if v_parc is not null then update public.recebimentos_proposta set nota_id = v_nota, atualizado_em = now() where id = v_parc;
        -- sem lista ainda, ou tudo o que há na lista já tem nota e ainda cabe no valor da proposta: acrescenta esta nota
        elsif not exists (select 1 from public.recebimentos_proposta where card_id = c.id and nota_id is null and situacao = 'prevista')
              and (select coalesce(sum(valor), 0) from public.recebimentos_proposta where card_id = c.id) + e.valor <= greatest(coalesce(c.valor_estimado, 0), e.valor) + 0.01 then
          insert into public.recebimentos_proposta (card_id, ordem, descricao, forma, valor, vencimento, nota_id, criado_por)
          values (c.id, (select coalesce(max(ordem), 0) + 1 from public.recebimentos_proposta where card_id = c.id), 'Nota fiscal ' || e.numero, 'parcela', e.valor, e.emissao + v_prazo, v_nota, 'Captura no e-mail');
        else v_aviso := 'O valor da nota não é igual ao de nenhum recebimento da proposta: ligue à mão.'; end if;
      end if;
    elsif c.id is null and not exists (select 1 from public.recebimentos_proposta where nota_id = v_nota) then
      v_aviso := 'O contrato não tem uma proposta única: confira de qual recebimento é.';
    end if;
    update public.notas_email set nota_id = v_nota, aviso = v_aviso, atualizado_em = now() where id = p_id;
    return 'registrada';
  exception when others then
    update public.notas_email set situacao = 'a_conferir', motivo = 'Não deu para registrar: ' || sqlerrm, atualizado_em = now() where id = p_id;
    return 'a_conferir';
  end;
end $$;
revoke all on function public.bvek_nota_email_registrar(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.bvek_nota_email_registrar(uuid, uuid, uuid) to service_role;

-- tenta de novo as que estão esperando (OC classificada, proposta fechada, contrato criado…)
create or replace function public.bvek_notas_email_tentar() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in select id from public.notas_email where situacao = 'a_conferir' order by emissao, numero loop
    if public.bvek_nota_email_registrar(r.id) = 'registrada' then n := n + 1; end if;
  end loop;
  return n;
end $$;
revoke all on function public.bvek_notas_email_tentar() from public, anon, authenticated;
grant execute on function public.bvek_notas_email_tentar() to service_role;

-- a tela: registrar escolhendo o contrato (ou só tentar de novo)
create or replace function public.bvek_nota_email_confirmar(p_id uuid default null, p_projeto uuid default null, p_card uuid default null) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not public.bvek_pode('{administrador}'::text[]) then raise exception 'Só o Administrador registra notas.'; end if;
  if p_id is null then perform public.bvek_notas_email_tentar(); return 'ok'; end if;
  return public.bvek_nota_email_registrar(p_id, p_projeto, p_card);
end $$;
revoke all on function public.bvek_nota_email_confirmar(uuid, uuid, uuid) from public, anon;
grant execute on function public.bvek_nota_email_confirmar(uuid, uuid, uuid) to authenticated;

-- 4. Número da OC no contrato + acompanhar a proposta ----------------------------------
create or replace function public.bvek_projeto_oc(p_projeto uuid) returns void
language sql security definer set search_path = public as $$
  update public.projetos p set ordem_compra = x.ocs
    from (select string_agg(numero, ', ' order by numero) as ocs from (select distinct trim(numero) as numero from public.pedidos_cliente
           where projeto_id = p_projeto and situacao in ('ativo','encerrado') and coalesce(trim(numero), '') <> '') d) x
   where p.id = p_projeto and p.ordem_compra is distinct from x.ocs
$$;
revoke all on function public.bvek_projeto_oc(uuid) from public, anon, authenticated;

create or replace function public.bvek_pedido_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op <> 'INSERT' and old.projeto_id is not null then perform public.bvek_projeto_oc(old.projeto_id); end if;
  if tg_op <> 'DELETE' and new.projeto_id is not null then perform public.bvek_projeto_oc(new.projeto_id); end if;
  if tg_op <> 'DELETE' and coalesce(new.card_id, new.projeto_id) is not null then perform public.bvek_notas_email_tentar(); end if;
  return null;
end $$;
drop trigger if exists pedido_mudou on public.pedidos_cliente;
create trigger pedido_mudou after insert or delete or update of projeto_id, card_id, numero, situacao on public.pedidos_cliente
  for each row execute function public.bvek_pedido_mudou();

create or replace function public.bvek_card_contrato_pedidos() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.projeto_id is distinct from old.projeto_id and new.projeto_id is not null then
    update public.pedidos_cliente set projeto_id = new.projeto_id, atualizado_em = now()
     where card_id = new.id and (projeto_id is null or projeto_id = old.projeto_id);
  end if;
  perform public.bvek_notas_email_tentar();
  return null;
end $$;
drop trigger if exists cards_contrato_pedidos on public.cards;
create trigger cards_contrato_pedidos after update of projeto_id, etapa on public.cards
  for each row when (new.projeto_id is distinct from old.projeto_id or new.etapa is distinct from old.etapa)
  execute function public.bvek_card_contrato_pedidos();

-- pedidos que já vieram do e-mail: só preenche a proposta que está em branco
update public.pedidos_cliente p set card_id = x.card
  from (select q.id, public.bvek_card_da_proposta(public.bvek_pedido_texto(q)) as card from public.pedidos_cliente q
         where q.card_id is null and q.origem = 'email' and q.situacao <> 'descartado') x
 where p.id = x.id and x.card is not null;
do $$ declare r record; begin for r in select id from public.projetos loop perform public.bvek_projeto_oc(r.id); end loop; end $$;

-- 5. Obras em andamento para a aba Diário (sem valores, para quem usa o diário) ----------
create or replace function public.bvek_obras_diario()
returns table (projeto_id uuid, servico text, inicio date, termino date, diarios integer, pendentes integer, ultimo date)
language sql stable security definer set search_path = public as $$
  select p.id, c.titulo, c.aceite_em, c.termino_servico,
         coalesce(d.n, 0)::int, coalesce(d.pend, 0)::int, d.ult
    from public.projetos p
    left join lateral (select k.titulo, k.aceite_em, k.termino_servico from public.cards k
                        where k.projeto_id = p.id and not k.solicitacao and k.etapa = 'fechada' order by k.data_fechamento_real desc nulls last limit 1) c on true
    left join lateral (select count(*) filter (where o.situacao <> 'cancelado') as n,
                              count(*) filter (where o.situacao = 'pendente' and o.data < (now() at time zone 'America/Sao_Paulo')::date) as pend,
                              max(o.data) filter (where o.situacao in ('preenchido','fechado')) as ult
                         from public.diarios_obra o where o.projeto_id = p.id) d on true
   where public.bvek_pode('{administrador,comercial,administrativo,contabilidade}'::text[])
     and p.status = 'Em andamento'
     and (c.titulo is not null                                                        -- proposta fechada, serviço em execução
          or exists (select 1 from public.cards s where s.projeto_id = p.id and s.solicitacao and s.etapa = 'fechada')
          or exists (select 1 from public.cronograma g where g.projeto_id = p.id and g.situacao = 'ativo' and g.data_fim >= current_date - 7))
   order by coalesce(d.ult, c.aceite_em, p.criado_em::date) desc nulls last
$$;
revoke all on function public.bvek_obras_diario() from public, anon;
grant execute on function public.bvek_obras_diario() to authenticated;

commit;
notify pgrst, 'reload schema';

-- CONFERÊNCIA (esperado: ok | 4; depois, o que já foi ligado)
select
  case when to_regclass('public.notas_email') is not null then 'ok' else 'FALTA' end                                      as tabela_notas_email,
  (select count(*) from pg_trigger where not tgisinternal and tgname in ('pedido_ligar','pedido_mudou','cards_contrato_pedidos','receb_nota_mudou')) as gatilhos_deve_ser_4,
  (select count(*) from public.pedidos_cliente where card_id is not null)                                               as pedidos_ligados_a_proposta,
  (select count(*) from public.projetos where ordem_compra is not null)                                                 as contratos_com_ordem_de_compra,
  (select caixas from public.pedidos_config where id = 1)                                                               as caixas_dos_pedidos,
  (select caixas_notas from public.pedidos_config where id = 1)                                                         as caixas_das_notas;
