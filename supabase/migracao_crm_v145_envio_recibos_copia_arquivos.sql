-- =====================================================================
-- CRM Grupo BVEK — migração v145: ENVIO DOS RECIBOS ASSINADOS + CÓPIA DOS ARQUIVOS
--
-- 1) Recibo assinado vai por e-mail e WhatsApp ao funcionário e à
--    contabilidade (função "recibo-envio"). Histórico em
--    recibos_funcionario.envios; modelo da Meta em
--    whatsapp_convocacao_config.meta_modelo_recibo.
-- 2) Cópia semanal dos arquivos do CRM no SharePoint (função
--    "copia-arquivos"), domingo de madrugada. Só o que é novo ou mudou.
--
-- Publique as duas funções no Supabase (LEIA-ME.md na pasta de cada uma).
-- Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================
begin;

-- 1. RECIBOS ----------------------------------------------------------
alter table public.recibos_funcionario add column if not exists envios jsonb not null default '[]'::jsonb;
alter table public.whatsapp_convocacao_config add column if not exists meta_modelo_recibo text;

-- acrescenta ao histórico; envio à contabilidade que deu certo marca "avisada"
create or replace function public.bvek_recibo_registrar_envio(p_id uuid, p_envios jsonb) returns void
language plpgsql security invoker set search_path = public as $$
begin
  if jsonb_typeof(p_envios) <> 'array' or length(p_envios::text) > 8000 then raise exception 'Envio inválido.'; end if;
  update public.recibos_funcionario r
     set envios = r.envios || p_envios, atualizado_em = now(),
         contabilidade    = case when x.ok and r.contabilidade = 'pendente' then 'avisada' else r.contabilidade end,
         contabilidade_em = case when x.ok and r.contabilidade = 'pendente' then (now() at time zone 'America/Sao_Paulo')::date else r.contabilidade_em end
    from (select exists (select 1 from jsonb_array_elements(p_envios) e
                          where e ->> 'destino' = 'contabilidade' and (e ->> 'ok')::boolean) as ok) x
   where r.id = p_id;
end $$;
revoke all on function public.bvek_recibo_registrar_envio(uuid, jsonb) from public, anon;
grant execute on function public.bvek_recibo_registrar_envio(uuid, jsonb) to authenticated, service_role;

-- 2. CÓPIA DOS ARQUIVOS -----------------------------------------------
create table if not exists public.copia_arquivos (
  bucket      text not null,
  nome        text not null,
  tamanho     bigint,
  alterado_em timestamptz,      -- versão do arquivo que foi copiada
  copiado_em  timestamptz,
  tentado_em  timestamptz,
  erro        text,
  primary key (bucket, nome)
);
create table if not exists public.copia_config (
  id          integer primary key default 1 check (id = 1),
  ultima_em   timestamptz,      -- última vez que rodou
  completa_em timestamptz,      -- última vez que terminou sem faltar nada
  ultimo_erro text
);
insert into public.copia_config (id) values (1) on conflict (id) do nothing;
alter table public.copia_arquivos enable row level security;
alter table public.copia_config   enable row level security;
revoke all on public.copia_arquivos, public.copia_config from anon, authenticated;
grant select, insert, update on public.copia_arquivos, public.copia_config to service_role;

-- o que falta copiar: novo ou alterado (o que deu erro espera 1 hora e vai para o fim)
create or replace function public.bvek_copia_pendentes(p_limite integer default 300, p_todos boolean default false)
returns table (bucket text, nome text, tamanho bigint, tipo text, alterado_em timestamptz, total bigint)
language sql stable security definer set search_path = public as $$
  select o.bucket_id, o.name, (o.metadata ->> 'size')::bigint, o.metadata ->> 'mimetype', o.updated_at, count(*) over ()
    from storage.objects o
    left join public.copia_arquivos c on c.bucket = o.bucket_id and c.nome = o.name
   where o.metadata is not null and o.name not like '%.emptyFolderPlaceholder'
     and (c.copiado_em is null or c.alterado_em is distinct from o.updated_at)
     and (p_todos or c.erro is null or c.tentado_em < now() - interval '1 hour')
   order by (c.erro is not null), o.created_at, o.name
   limit greatest(1, least(p_limite, 1000))
$$;
revoke all on function public.bvek_copia_pendentes(integer, boolean) from public, anon, authenticated;
grant execute on function public.bvek_copia_pendentes(integer, boolean) to service_role;

-- resumo para a tela Usuários (só administrador)
create or replace function public.bvek_copia_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.bvek_pode('{administrador}'::text[]) then raise exception 'Só o administrador.'; end if;
  return (select jsonb_build_object('ultima_em', k.ultima_em, 'completa_em', k.completa_em, 'erro', k.ultimo_erro,
    'arquivos', (select count(*) from storage.objects where metadata is not null and name not like '%.emptyFolderPlaceholder'),
    'copiados', (select count(*) from storage.objects o join public.copia_arquivos c on c.bucket = o.bucket_id and c.nome = o.name
                  where c.copiado_em is not null and c.alterado_em is not distinct from o.updated_at),
    'com_erro', (select count(*) from storage.objects o join public.copia_arquivos c on c.bucket = o.bucket_id and c.nome = o.name where c.erro is not null))
    from public.copia_config k where k.id = 1);
end $$;
revoke all on function public.bvek_copia_status() from public, anon;
grant execute on function public.bvek_copia_status() to authenticated;

commit;

-- agendamento: domingo, das 2h às 5h50 de Brasília (5h–8h50 UTC), a cada 10 min.
-- Cada chamada copia uma parte; quando não falta nada, termina na hora.
do $$
begin
  if exists (select 1 from cron.job where jobname = 'bvek-copia-arquivos') then perform cron.unschedule('bvek-copia-arquivos'); end if;
  perform cron.schedule('bvek-copia-arquivos', '*/10 5-8 * * 0', $job$
    select net.http_post(
      url     := 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/copia-arquivos',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        -- chave pública (a mesma do index.html); a permissão real é o token abaixo
        'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtdXNlbmFzemdrcWtqandibHlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0MTIwNTMsImV4cCI6MjA5Nzk4ODA1M30.IU1Z9ddIUpktjHvWqrSZaEWuo4gbmZfrfmYJ_NoXbWs',
        'x-cron-token', (select token_cron from public.fin_segredos where id = 1)),
      body    := '{"acao":"copiar","automatico":true}'::jsonb,
      timeout_milliseconds := 120000);
  $job$);
end $$;
notify pgrst, 'reload schema';

-- Conferência
select (select count(*) from information_schema.columns where table_schema = 'public' and (table_name, column_name) in
         (('recibos_funcionario','envios'),('whatsapp_convocacao_config','meta_modelo_recibo')))           as colunas_deve_ser_2,
       (select count(*) from information_schema.tables where table_schema = 'public' and table_name in ('copia_arquivos','copia_config')) as tabelas_deve_ser_2,
       (select count(*) from pg_proc where proname in ('bvek_recibo_registrar_envio','bvek_copia_pendentes','bvek_copia_status')) as funcoes_deve_ser_3,
       (select count(*) from cron.job where jobname = 'bvek-copia-arquivos')                               as agendamento_deve_ser_1,
       (select count(*) from public.bvek_copia_pendentes(1000))                                            as arquivos_para_copiar;
