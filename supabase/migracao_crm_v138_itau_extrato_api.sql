-- =====================================================================
-- CRM v138: extrato do Itaú pela API (conta corrente da Verde Brasilis)
--
-- Pedido do André (17/dez/2026): o Itaú liberou a "API de Extrato Conta
-- Corrente" (certificado dinâmico gerado em 17/12/2026). Decisões dele:
--   • o extrato entra sozinho a cada 3 horas E pelo botão "Buscar no Itaú
--     agora" no /financeiro (função "itau");
--   • buscar desde o começo do controle (jan/2026) só para CONFERIR: o que
--     já entrou por OFX não pode duplicar.
--
-- Como fica:
--   • fin_contas.integracao e fin_movimentos.origem aceitam 'itau';
--   • a conta "Itaú Empresas" passa a ser automática (se ainda for manual);
--   • fin_movimentos.conferido_api_id / conferido_api_em: linha do OFX que a
--     API do Itaú confirmou (o OFX do Itaú muda o código a cada download, por
--     isso a função casa por dia + valor e só marca, sem gravar de novo);
--   • fin_config.itau_*: liga/desliga, última busca, resumo e erro;
--   • a trava de repetidos (v132) e a junção com o digitado (v125) passam a
--     valer também para as linhas do Itaú;
--   • agendamento "bvek-itau-extrato" a cada 3 horas.
-- Nada é apagado. Pode rodar mais de uma vez.
-- =====================================================================

-- 1) Itaú como ligação automática
alter table public.fin_contas drop constraint if exists fin_contas_integ_chk;
alter table public.fin_contas add constraint fin_contas_integ_chk check (integracao in ('manual','asaas','inter','itau'));
alter table public.fin_movimentos drop constraint if exists fin_movimentos_origem_chk;
alter table public.fin_movimentos add constraint fin_movimentos_origem_chk check (origem in ('manual','ofx','csv','asaas','inter','itau','transferencia'));

-- a conta do Itaú passa a ser automática (só se ainda for manual e não houver outra ligada ao Itaú)
update public.fin_contas set integracao = 'itau', atualizado_em = now()
 where id = (select id from public.fin_contas
              where integracao = 'manual'
                and (translate(lower(nome), 'áàâãéêíóôõúç', 'aaaaeeiooouc') like 'itau%'
                     or translate(lower(coalesce(banco, '')), 'áàâãéêíóôõúç', 'aaaaeeiooouc') like 'itau%')
              order by ordem limit 1)
   and not exists (select 1 from public.fin_contas x where x.integracao = 'itau');

-- 2) linha do OFX conferida pela API
alter table public.fin_movimentos add column if not exists conferido_api_id text;
alter table public.fin_movimentos add column if not exists conferido_api_em timestamptz;
create unique index if not exists fin_movimentos_conferido_api_unq on public.fin_movimentos (conta_id, conferido_api_id) where conferido_api_id is not null;

-- 3) situação da ligação
alter table public.fin_config add column if not exists itau_ativo          boolean not null default true;
alter table public.fin_config add column if not exists itau_ultima_sync    timestamptz;
alter table public.fin_config add column if not exists itau_ultimo_erro    text;
alter table public.fin_config add column if not exists itau_ultimo_resumo  text;

-- 4) trava de repetidos (v132) também para o Itaú
create or replace function public.fin_movimentos_marca_repetido() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  n_antes integer; n_agora integer; alvo uuid;
  arq text := coalesce(new.dados->>'arquivo', '');
begin
  if new.repetido_ok or new.repetido_de is not null or new.substituido_por is not null then return new; end if;

  if new.origem in ('ofx','csv','asaas','inter','itau') then
    -- linhas de extrato já gravadas com a mesma conta, data e valor
    with iguais as (
      select m.id, m.criado_em,
             (m.origem <> new.origem
              or coalesce(m.dados->>'arquivo','') <> arq
              or m.criado_em < now() - interval '5 minutes') as de_antes
        from public.fin_movimentos m
       where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
         and m.origem in ('ofx','csv','asaas','inter','itau')
         and m.substituido_por is null
         -- ASAAS, Inter e Itaú já têm código fixo por lançamento: entre eles mesmos não há o que conferir, só contra arquivo (OFX/CSV)
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
         and (m.repetido_de is null or m.repetido_ok)
    )
    select count(*) filter (where de_antes), count(*) filter (where not de_antes) into n_antes, n_agora from iguais;
    -- as já marcadas desta mesma importação também contam como "desta vez"
    n_agora := n_agora + (select count(*) from public.fin_movimentos m
                           where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
                             and m.repetido_de is not null and not m.repetido_ok
                             and m.origem = new.origem and coalesce(m.dados->>'arquivo','') = arq
                             and m.criado_em >= now() - interval '5 minutes');
    if n_agora + 1 <= n_antes then
      -- aponta para a linha antiga que ainda não foi apontada por outro repetido
      select m.id into alvo from public.fin_movimentos m
       where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
         and m.origem in ('ofx','csv','asaas','inter','itau') and m.substituido_por is null
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
         and (m.repetido_de is null or m.repetido_ok)
         and (m.origem <> new.origem or coalesce(m.dados->>'arquivo','') <> arq or m.criado_em < now() - interval '5 minutes')
         and not exists (select 1 from public.fin_movimentos r where r.repetido_de = m.id and not r.repetido_ok)
       order by m.criado_em limit 1;
      if alvo is null then   -- todas já apontadas: aponta para a mais antiga mesmo assim (melhor avisar do que deixar passar)
        select m.id into alvo from public.fin_movimentos m
         where m.conta_id = new.conta_id and m.data = new.data and abs(m.valor - new.valor) < 0.005
           and m.origem in ('ofx','csv','asaas','inter','itau') and m.substituido_por is null
         and (new.origem in ('ofx','csv') or m.origem in ('ofx','csv'))
           and (m.origem <> new.origem or coalesce(m.dados->>'arquivo','') <> arq or m.criado_em < now() - interval '5 minutes')
         order by m.criado_em limit 1;
      end if;
      new.repetido_de := alvo;
    end if;

  elsif new.origem = 'transferencia' then
    select m.id into alvo from public.fin_movimentos m
     where m.conta_id = new.conta_id and abs(m.valor - new.valor) < 0.005 and abs(m.data - new.data) <= 5
       and m.origem in ('ofx','csv','asaas','inter','itau') and m.substituido_por is null
       and m.transferencia_id is null   -- linha do extrato que ainda não é ponta de nenhuma transferência
     order by abs(m.data - new.data), m.criado_em limit 1;
    new.repetido_de := alvo;
  end if;
  return new;
end $$;

-- 5) junção com o lançamento digitado (v125/v132) também para o Itaú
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
  if b.origem not in ('ofx','csv','asaas','inter','itau') then return jsonb_build_object('ok', false, 'motivo', 'O segundo precisa ser uma linha do banco.'); end if;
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

create or replace function public.fin_movimentos_junta_digitado() returns trigger
language plpgsql security definer set search_path = public as $$
declare alvo uuid; n integer; sem_nome boolean;
begin
  if new.origem not in ('ofx','csv','asaas','inter','itau') or new.substituido_por is not null then return new; end if;
  if new.repetido_de is not null and not new.repetido_ok then return new; end if;   -- v132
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
      raise warning 'fin_juntar_digitado: %', sqlerrm;
    end;
  end if;
  return new;
end $$;

-- 6) agendamento (rodar de novo esta migração atualiza o endereço): extrato do Itaú a cada 3 horas (minuto 47, para não bater com o Inter)
do $$
begin
  if exists (select 1 from cron.job where jobname = 'bvek-itau-extrato') then
    perform cron.unschedule('bvek-itau-extrato');
  end if;
  perform cron.schedule('bvek-itau-extrato', '47 */3 * * *', $job$
    select net.http_post(
      -- v138.1: região de São Paulo (o Itaú recusa servidores fora do Brasil)
      url     := 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/itau?forceFunctionRegion=sa-east-1',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        -- chave pública (a mesma do index.html); a permissão real é o token abaixo
        'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtdXNlbmFzemdrcWtqandibHlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0MTIwNTMsImV4cCI6MjA5Nzk4ODA1M30.IU1Z9ddIUpktjHvWqrSZaEWuo4gbmZfrfmYJ_NoXbWs',
        'x-cron-token', (select token_cron from public.fin_segredos where id = 1)),
      body    := '{"acao":"sincronizar","automatico":true}'::jsonb,
      timeout_milliseconds := 150000);
  $job$);
end $$;

-- 7) recarrega o cache da API do Supabase
notify pgrst, 'reload schema';

-- Conferência: a conta do Itaú deve aparecer com (itau); agendamento = 1; colunas novas = 2
select
  (select string_agg(nome || ' (' || integracao || ')', ', ' order by ordem) from public.fin_contas) as contas,
  (select count(*) from public.fin_movimentos m join public.fin_contas c on c.id = m.conta_id
    where c.integracao = 'itau' and m.origem in ('ofx','csv'))                                     as linhas_ofx_do_itau_para_conferir,
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'fin_movimentos'
     and column_name in ('conferido_api_id','conferido_api_em'))                                    as colunas_novas_2,
  (select count(*) from cron.job where jobname = 'bvek-itau-extrato')                               as agendamento_1;
