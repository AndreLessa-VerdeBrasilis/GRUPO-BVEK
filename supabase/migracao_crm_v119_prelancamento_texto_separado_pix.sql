-- =====================================================================
-- CRM v119 — Pré-lançamento pelo WhatsApp: legenda em mensagem separada + Pix
--
-- Problema (09/12/2026): o comprovante de Pix compartilhado pelo app do banco
-- chega no WhatsApp como DUAS mensagens: um texto ("Pix enviado para ...") e a
-- imagem SEM legenda. O gatilho só olhava a legenda da própria imagem, e "pix"
-- nem estava entre as palavras — o comprovante não virou pré-lançamento.
--
-- O que muda:
--   1. "pix" e "transferência" entram nas palavras da legenda (se ainda não estão).
--   2. Foto/PDF sem a palavra na legenda: vale também um TEXTO da mesma pessoa
--      mandado até 3 minutos antes ou depois.
--   3. Recupera os casos dos últimos 7 dias que ficaram de fora por isso.
--
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PALAVRAS: acrescenta pix e transferência (só se a lista não estiver vazia;
--    lista vazia já aceita tudo)
-- ---------------------------------------------------------------------
update public.fin_config
   set whatsapp_palavras = whatsapp_palavras || '|pix'
 where id = 1 and coalesce(whatsapp_palavras, '') <> ''
   and not ('pix' = any (string_to_array(lower(whatsapp_palavras), '|')));
update public.fin_config
   set whatsapp_palavras = whatsapp_palavras || '|transferência|transferencia'
 where id = 1 and coalesce(whatsapp_palavras, '') <> ''
   and not ('transferencia' = any (string_to_array(lower(whatsapp_palavras), '|')));

-- ---------------------------------------------------------------------
-- 2. CRIA O PRÉ-LANÇAMENTO DE UMA MENSAGEM COM ARQUIVO (usado pelos gatilhos)
--    texto_extra = texto mandado em mensagem separada (vai junto na legenda)
-- ---------------------------------------------------------------------
create or replace function public.bvek_fin_pre_de_mensagem(m public.whatsapp_mensagens, texto_extra text)
returns void language plpgsql security definer set search_path = public as $$
declare leg text;
begin
  leg := nullif(trim(concat_ws(' — ', nullif(trim(coalesce(m.texto, '')), ''), nullif(trim(coalesce(texto_extra, '')), ''))), '');
  insert into public.fin_prelancamentos (origem, whatsapp_id, remetente, fone, funcionario_id, bucket, arquivo, mime, nome_arquivo, texto, criado_por)
  values ('whatsapp', m.id, coalesce((select nome from public.funcionarios where id = m.funcionario_id), m.nome), m.fone,
          m.funcionario_id, 'whatsapp', m.arquivo, m.midia_mime, m.midia_nome, leg, 'WhatsApp')
  on conflict (whatsapp_id) do nothing;
end $$;

-- a pessoa é da equipe? (ficha de funcionário ou celular extra da configuração)
create or replace function public.bvek_fin_wa_da_equipe(m public.whatsapp_mensagens, fones text[])
returns boolean language sql stable security definer set search_path = public as $$
  select m.funcionario_id is not null
      or right(regexp_replace(coalesce(m.fone, ''), '\D', '', 'g'), 8) = any (
           select right(regexp_replace(f, '\D', '', 'g'), 8) from unnest(coalesce(fones, '{}')) f)
$$;

-- ---------------------------------------------------------------------
-- 3. GATILHO NOVO (substitui o da v111)
-- ---------------------------------------------------------------------
create or replace function public.bvek_fin_prelanc_whatsapp() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record; padrao text; vizinho text; m public.whatsapp_mensagens;
begin
  if new.direcao <> 'recebida' then return new; end if;
  select whatsapp_ativo, whatsapp_palavras, whatsapp_fones into c from public.fin_config where id = 1;
  if c is null or not c.whatsapp_ativo then return new; end if;
  if not public.bvek_fin_wa_da_equipe(new, c.whatsapp_fones) then return new; end if;
  padrao := '(' || coalesce(c.whatsapp_palavras, '') || ')';

  -- (a) chegou foto/PDF
  if new.arquivo is not null and coalesce(new.tipo, '') in ('image','document') then
    if coalesce(c.whatsapp_palavras, '') = '' or coalesce(new.texto, '') ~* padrao then
      perform public.bvek_fin_pre_de_mensagem(new, null);
      return new;
    end if;
    -- sem a palavra na legenda: procura um texto da mesma pessoa até 3 min antes/depois
    select w.texto into vizinho from public.whatsapp_mensagens w
     where w.direcao = 'recebida' and w.fone = new.fone and w.tipo = 'text' and w.id <> new.id
       and w.data between new.data - interval '3 minutes' and new.data + interval '3 minutes'
       and coalesce(w.texto, '') ~* padrao
     order by abs(extract(epoch from (w.data - new.data))) limit 1;
    if vizinho is not null then perform public.bvek_fin_pre_de_mensagem(new, vizinho); end if;
    return new;
  end if;

  -- (b) chegou texto com a palavra: completa foto/PDF da mesma pessoa até 3 min antes/depois
  --     que ainda não virou pré-lançamento
  if coalesce(new.tipo, '') = 'text' and coalesce(c.whatsapp_palavras, '') <> '' and coalesce(new.texto, '') ~* padrao then
    for m in select w.* from public.whatsapp_mensagens w
              where w.direcao = 'recebida' and w.fone = new.fone and w.arquivo is not null
                and w.tipo in ('image','document')
                and w.data between new.data - interval '3 minutes' and new.data + interval '3 minutes'
                and not exists (select 1 from public.fin_prelancamentos p where p.whatsapp_id = w.id)
    loop
      perform public.bvek_fin_pre_de_mensagem(m, new.texto);
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists bvek_fin_prelanc_whatsapp on public.whatsapp_mensagens;
create trigger bvek_fin_prelanc_whatsapp after insert on public.whatsapp_mensagens for each row execute function public.bvek_fin_prelanc_whatsapp();

-- ---------------------------------------------------------------------
-- 4. RECUPERA OS ÚLTIMOS 7 DIAS (foto/PDF da equipe sem pré-lançamento,
--    com texto da mesma pessoa até 3 min antes/depois com uma das palavras)
-- ---------------------------------------------------------------------
do $$
declare c record; m public.whatsapp_mensagens; vizinho text;
begin
  select whatsapp_ativo, whatsapp_palavras, whatsapp_fones into c from public.fin_config where id = 1;
  if c is null or not c.whatsapp_ativo or coalesce(c.whatsapp_palavras, '') = '' then return; end if;
  for m in select w.* from public.whatsapp_mensagens w
            where w.direcao = 'recebida' and w.arquivo is not null and w.tipo in ('image','document')
              and w.data > now() - interval '7 days'
              and not exists (select 1 from public.fin_prelancamentos p where p.whatsapp_id = w.id)
  loop
    if not public.bvek_fin_wa_da_equipe(m, c.whatsapp_fones) then continue; end if;
    vizinho := null;
    if coalesce(m.texto, '') ~* ('(' || c.whatsapp_palavras || ')') then
      perform public.bvek_fin_pre_de_mensagem(m, null); continue;
    end if;
    select w.texto into vizinho from public.whatsapp_mensagens w
     where w.direcao = 'recebida' and w.fone = m.fone and w.tipo = 'text'
       and w.data between m.data - interval '3 minutes' and m.data + interval '3 minutes'
       and coalesce(w.texto, '') ~* ('(' || c.whatsapp_palavras || ')')
     order by abs(extract(epoch from (w.data - m.data))) limit 1;
    if vizinho is not null then perform public.bvek_fin_pre_de_mensagem(m, vizinho); end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select whatsapp_palavras from public.fin_config where id = 1)                                   as palavras_deve_ter_pix,
       (select count(*) from pg_proc where proname in ('bvek_fin_pre_de_mensagem','bvek_fin_wa_da_equipe')) as funcoes_deve_ser_2,
       (select count(*) from pg_trigger where tgname = 'bvek_fin_prelanc_whatsapp')                      as gatilho_deve_ser_1,
       (select count(*) from public.fin_prelancamentos where situacao = 'pendente' and origem = 'whatsapp') as pre_lancamentos_pendentes;
