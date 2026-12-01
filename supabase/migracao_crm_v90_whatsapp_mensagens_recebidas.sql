-- =====================================================================
-- CRM Grupo BVEK — migração v90 (01/12/2026)
-- MENSAGENS RECEBIDAS NO WHATSAPP DA EMPRESA (número da API oficial da Meta)
--
-- O número da Meta só enviava (convocação, eventos do escritório, lembrete
-- de pagamentos). Quando alguém respondia, a mensagem se perdia: a Meta não
-- tem caixa de entrada para esse número. A partir desta versão a Meta avisa
-- a função "whatsapp-webhook" a cada mensagem recebida, e ela grava aqui.
--
--   • whatsapp_mensagens        = conversa (recebidas e respostas enviadas pelo CRM)
--   • whatsapp_webhook_config   = código de verificação do webhook e chave secreta do app
--   • pasta privada "whatsapp"  = fotos, áudios e documentos recebidos
--
-- Só o Administrador vê. Quem grava é só a função (chave de serviço).
-- Pode rodar mais de uma vez. Nada é apagado.
-- =====================================================================
begin;

create table if not exists public.whatsapp_mensagens (
  id              uuid primary key default gen_random_uuid(),
  wamid           text unique,                       -- id da mensagem na Meta (evita gravar duas vezes)
  direcao         text not null default 'recebida',  -- recebida | enviada
  phone_number_id text,                              -- número da empresa que recebeu / enviou
  fone            text not null,                     -- celular da pessoa (só números, com 55)
  nome            text,                              -- nome do perfil do WhatsApp da pessoa
  funcionario_id  uuid references public.funcionarios(id) on delete set null,
  contato_id      uuid references public.contatos(id) on delete set null,
  tipo            text,                              -- text, image, audio, document, button…
  texto           text,
  midia_mime      text,
  midia_nome      text,
  arquivo         text,                              -- caminho na pasta "whatsapp"
  contexto_wamid  text,                              -- mensagem que a pessoa respondeu
  data            timestamptz not null default now(),
  lida_em         timestamptz,
  lida_por        text,
  enviada_por     text,                              -- quem respondeu pelo CRM
  bruto           jsonb,
  criado_em       timestamptz not null default now()
);
alter table public.whatsapp_mensagens drop constraint if exists whatsapp_mensagens_direcao_ck;
alter table public.whatsapp_mensagens add constraint whatsapp_mensagens_direcao_ck check (direcao in ('recebida', 'enviada'));
create index if not exists whatsapp_mensagens_fone_idx on public.whatsapp_mensagens (fone, data desc);
create index if not exists whatsapp_mensagens_nao_lidas_idx on public.whatsapp_mensagens (data) where lida_em is null and direcao = 'recebida';

alter table public.whatsapp_mensagens enable row level security;
drop policy if exists bvek_ler     on public.whatsapp_mensagens;
drop policy if exists bvek_alterar on public.whatsapp_mensagens;
create policy bvek_ler     on public.whatsapp_mensagens for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.whatsapp_mensagens for update to authenticated
  using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
grant select, update on public.whatsapp_mensagens to authenticated;
revoke all on public.whatsapp_mensagens from anon;

-- configuração do webhook (uma linha só)
create table if not exists public.whatsapp_webhook_config (
  id            integer primary key default 1,
  verify_token  text not null default replace(gen_random_uuid()::text, '-', ''),
  app_secret    text,                               -- Chave secreta do app (Meta) — confere que o aviso veio mesmo da Meta
  notificar     boolean not null default true,      -- aviso no celular/computador dos administradores
  ultimo_aviso  timestamptz,                        -- última vez que a Meta chamou o webhook
  atualizado_em timestamptz not null default now()
);
alter table public.whatsapp_webhook_config drop constraint if exists whatsapp_webhook_config_uma_linha;
alter table public.whatsapp_webhook_config add constraint whatsapp_webhook_config_uma_linha check (id = 1);
insert into public.whatsapp_webhook_config (id) values (1) on conflict (id) do nothing;

alter table public.whatsapp_webhook_config enable row level security;
drop policy if exists bvek_ler     on public.whatsapp_webhook_config;
drop policy if exists bvek_alterar on public.whatsapp_webhook_config;
create policy bvek_ler     on public.whatsapp_webhook_config for select to authenticated using (public.bvek_pode('{administrador}'::text[]));
create policy bvek_alterar on public.whatsapp_webhook_config for update to authenticated
  using (public.bvek_pode('{administrador}'::text[])) with check (public.bvek_pode('{administrador}'::text[]));
grant select, update on public.whatsapp_webhook_config to authenticated;
revoke all on public.whatsapp_webhook_config from anon;

-- pasta privada para fotos, áudios e documentos recebidos
insert into storage.buckets (id, name, public, file_size_limit)
values ('whatsapp', 'whatsapp', false, 26214400)
on conflict (id) do update set public = false;
drop policy if exists whatsapp_ler on storage.objects;
create policy whatsapp_ler on storage.objects for select to authenticated using (bucket_id = 'whatsapp' and public.bvek_pode('{administrador}'));

commit;

-- Conferência
select 'tabela whatsapp_mensagens' as item,
       case when to_regclass('public.whatsapp_mensagens') is not null then 'ok' else 'FALTA' end as situacao
union all
select 'configuração do webhook',
       case when exists (select 1 from public.whatsapp_webhook_config where id = 1) then 'ok' else 'FALTA' end
union all
select 'pasta privada "whatsapp"',
       case when exists (select 1 from storage.buckets where id = 'whatsapp' and not public) then 'ok' else 'FALTA' end;
