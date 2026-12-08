-- =====================================================================
-- CRM Grupo BVEK — v111: Sistema Financeiro — ideias do Mais Controle
-- escolhidas pelo André (08/dez/2026):
--   1. Plano de contas (categorias em grupos) + Resultados (DRE)
--   2. Bloqueio de período fechado
--   3. Competência, parcelas, retenções (ISS, INSS, IR…) e anexos
--   4. Pré-lançamentos pelo WhatsApp (foto/PDF de nota, recibo, boleto)
--   5. Preencher com IA pelo arquivo (função "ler-documento")
-- Precisa da v110. Pode rodar mais de uma vez sem duplicar nada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PLANO DE CONTAS
--    grupo = linha do Demonstrativo de Resultados (DRE)
-- ---------------------------------------------------------------------
create table if not exists public.fin_categorias (
  id         uuid primary key default gen_random_uuid(),
  nome       text not null,
  grupo      text not null,
  ordem      integer not null default 0,
  ativo      boolean not null default true,
  criado_em  timestamptz not null default now()
);
alter table public.fin_categorias drop constraint if exists fin_categorias_grupo_chk;
alter table public.fin_categorias add constraint fin_categorias_grupo_chk check (grupo in
  ('receita_bruta','impostos','despesa_variavel','despesa_operacional','receita_financeira','despesa_financeira','fora_resultado'));
create unique index if not exists fin_categorias_nome_unq on public.fin_categorias (lower(nome));

insert into public.fin_categorias (nome, grupo, ordem)
select x.nome, x.grupo, x.ordem from (values
  -- receitas
  ('Recebimento de cliente','receita_bruta',10),
  ('Impostos sobre notas','impostos',20),
  ('Taxas, documentos e impostos','impostos',21),
  -- custos diretos dos serviços (despesas variáveis)
  ('Salário','despesa_variavel',30),('Folha de pagamento','despesa_variavel',31),('Benefícios (VA, VT, saúde)','despesa_variavel',32),
  ('Encargos (FGTS, INSS)','despesa_variavel',33),('Serviço de terceiros','despesa_variavel',34),('Material de obra','despesa_variavel',35),
  ('Material de limpeza','despesa_variavel',36),('Mudas, adubo e insumos de jardinagem','despesa_variavel',37),('EPI e uniforme','despesa_variavel',38),
  ('Ferramentas e equipamentos','despesa_variavel',39),('Aluguel de equipamento','despesa_variavel',40),('Combustível','despesa_variavel',41),
  ('Pedágio e estacionamento','despesa_variavel',42),('Transporte e frete','despesa_variavel',43),('Alimentação','despesa_variavel',44),
  ('Hospedagem','despesa_variavel',45),('Descarte de resíduos / caçamba','despesa_variavel',46),('Manutenção de veículos','despesa_variavel',47),
  ('Estorno / devolução','despesa_variavel',48),
  -- despesas operacionais (escritório)
  ('Pró-labore','despesa_operacional',60),('Aluguel e condomínio','despesa_operacional',61),('Água, luz, telefone e internet','despesa_operacional',62),
  ('Escritório e papelaria','despesa_operacional',63),('Software e assinaturas','despesa_operacional',64),('Contabilidade','despesa_operacional',65),
  ('Propaganda e marketing','despesa_operacional',66),('Cursos e treinamentos','despesa_operacional',67),('Farmácia / remédios','despesa_operacional',68),
  ('Outros','despesa_operacional',69),
  -- resultado financeiro
  ('Rendimento de aplicação','receita_financeira',80),('Outras entradas','receita_financeira',81),
  ('Tarifas bancárias','despesa_financeira',85),('Juros e multas','despesa_financeira',86),
  -- fora do resultado (só mexem no caixa)
  ('Transferência entre contas','fora_resultado',90),('Fatura do cartão','fora_resultado',91),('Aporte de sócio','fora_resultado',92),
  ('Distribuição de lucros / retirada de sócio','fora_resultado',93),('Empréstimo recebido','fora_resultado',94),('Pagamento de empréstimo','fora_resultado',95),
  ('Antecipação de recebíveis','fora_resultado',96)
) as x(nome, grupo, ordem)
where not exists (select 1 from public.fin_categorias c where lower(c.nome) = lower(x.nome));

-- ---------------------------------------------------------------------
-- 2. COMPETÊNCIA, RETENÇÕES E ANEXOS
-- ---------------------------------------------------------------------
alter table public.fin_movimentos add column if not exists competencia      date;           -- vazio = a própria data
alter table public.fin_movimentos add column if not exists anexos           text[] not null default '{}';  -- pasta "financeiro"
alter table public.fin_movimentos add column if not exists prelancamento_id uuid;
alter table public.fin_titulos    add column if not exists valor_bruto      numeric(14,2);  -- antes das retenções
alter table public.fin_titulos    add column if not exists retencoes        jsonb not null default '[]'::jsonb;  -- [{tipo:'ISS', valor:10}]
alter table public.fin_titulos    add column if not exists documento        text;
alter table public.fin_titulos    add column if not exists anexos           text[] not null default '{}';
alter table public.fin_titulos    add column if not exists prelancamento_id uuid;

-- ---------------------------------------------------------------------
-- 3. BLOQUEIO DE PERÍODO FECHADO
--    Lançamentos com data até fin_config.bloqueado_ate (e contas pagas
--    até essa data) não podem ser criados, alterados nem apagados por
--    ninguém pelo site. A busca automática do ASAAS (sem login) continua
--    gravando o que o banco informar.
-- ---------------------------------------------------------------------
alter table public.fin_config add column if not exists bloqueado_ate date;
alter table public.fin_config add column if not exists bloqueado_por text;
alter table public.fin_config add column if not exists bloqueado_em  timestamptz;
alter table public.fin_config add column if not exists whatsapp_ativo    boolean not null default true;
alter table public.fin_config add column if not exists whatsapp_palavras text not null default 'nota|recibo|comprovante|boleto|cupom|fatura|paguei|pagar|despesa|gasto|compra';
alter table public.fin_config add column if not exists whatsapp_fones    text[] not null default '{}';  -- celulares extras (além dos funcionários)

create or replace function public.bvek_fin_bloqueio() returns trigger
language plpgsql security definer set search_path = public as $$
declare b date; d_old date; d_new date;
begin
  if auth.uid() is null then return coalesce(new, old); end if;          -- agendamento / funções do servidor
  select bloqueado_ate into b from public.fin_config where id = 1;
  if b is null then return coalesce(new, old); end if;
  if tg_table_name = 'fin_movimentos' then
    if tg_op <> 'INSERT' then d_old := old.data; end if;
    if tg_op <> 'DELETE' then d_new := new.data; end if;
  else
    if tg_op <> 'INSERT' and old.situacao = 'pago' then d_old := old.pago_em; end if;
    if tg_op <> 'DELETE' and new.situacao = 'pago' then d_new := new.pago_em; end if;
  end if;
  if (d_old is not null and d_old <= b) or (d_new is not null and d_new <= b) then
    raise exception 'Período fechado até %: lançamentos dessa data para trás não podem ser criados, alterados ou apagados. Peça ao administrador para reabrir o período.', to_char(b, 'DD/MM/YYYY');
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists bvek_fin_bloqueio on public.fin_movimentos;
create trigger bvek_fin_bloqueio before insert or update or delete on public.fin_movimentos for each row execute function public.bvek_fin_bloqueio();
drop trigger if exists bvek_fin_bloqueio on public.fin_titulos;
create trigger bvek_fin_bloqueio before insert or update or delete on public.fin_titulos for each row execute function public.bvek_fin_bloqueio();

-- só o administrador fecha ou reabre o período
create or replace function public.bvek_fin_config_bloqueio() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.bloqueado_ate is distinct from old.bloqueado_ate then
    if auth.uid() is not null and not public.bvek_pode('{administrador}'::text[]) then
      raise exception 'Só o administrador fecha ou reabre o período.';
    end if;
    new.bloqueado_em := now();
  end if;
  return new;
end $$;
drop trigger if exists bvek_fin_config_bloqueio on public.fin_config;
create trigger bvek_fin_config_bloqueio before update on public.fin_config for each row execute function public.bvek_fin_config_bloqueio();

-- ---------------------------------------------------------------------
-- 4. PRÉ-LANÇAMENTOS (o financeiro confere e aprova)
-- ---------------------------------------------------------------------
create table if not exists public.fin_prelancamentos (
  id             uuid primary key default gen_random_uuid(),
  origem         text not null default 'manual',   -- whatsapp · manual
  whatsapp_id    uuid unique,                      -- mensagem do WhatsApp que gerou
  remetente      text,
  fone           text,
  funcionario_id uuid references public.funcionarios(id) on delete set null,
  bucket         text not null default 'financeiro',
  arquivo        text,                             -- caminho do arquivo no bucket
  mime           text,
  nome_arquivo   text,
  texto          text,                             -- legenda / mensagem
  ia             jsonb,                            -- o que a IA leu do arquivo
  ia_em          timestamptz,
  ia_erro        text,
  situacao       text not null default 'pendente', -- pendente · aprovado · recusado
  motivo         text,
  movimento_id   uuid references public.fin_movimentos(id) on delete set null,
  titulo_id      uuid references public.fin_titulos(id) on delete set null,
  decidido_por   text,
  decidido_em    timestamptz,
  criado_por     text,
  criado_em      timestamptz not null default now()
);
alter table public.fin_prelancamentos drop constraint if exists fin_pre_sit_chk;
alter table public.fin_prelancamentos add constraint fin_pre_sit_chk check (situacao in ('pendente','aprovado','recusado'));
alter table public.fin_prelancamentos drop constraint if exists fin_pre_origem_chk;
alter table public.fin_prelancamentos add constraint fin_pre_origem_chk check (origem in ('whatsapp','manual'));
create index if not exists fin_pre_sit_idx on public.fin_prelancamentos (situacao, criado_em);

-- foto/PDF que chega no WhatsApp da empresa vinda de um funcionário (celular da ficha) ou
-- de um celular extra da lista, com uma das palavras na legenda → vira pré-lançamento
create or replace function public.bvek_fin_prelanc_whatsapp() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  if new.direcao <> 'recebida' or new.arquivo is null or coalesce(new.tipo, '') not in ('image','document') then return new; end if;
  select whatsapp_ativo, whatsapp_palavras, whatsapp_fones into c from public.fin_config where id = 1;
  if c is null or not c.whatsapp_ativo then return new; end if;
  if new.funcionario_id is null and not (right(regexp_replace(new.fone, '\D', '', 'g'), 8) = any (
       select right(regexp_replace(f, '\D', '', 'g'), 8) from unnest(c.whatsapp_fones) f)) then return new; end if;
  if coalesce(c.whatsapp_palavras, '') <> '' and coalesce(new.texto, '') !~* ('(' || c.whatsapp_palavras || ')') then return new; end if;
  insert into public.fin_prelancamentos (origem, whatsapp_id, remetente, fone, funcionario_id, bucket, arquivo, mime, nome_arquivo, texto, criado_por)
  values ('whatsapp', new.id, coalesce((select nome from public.funcionarios where id = new.funcionario_id), new.nome), new.fone,
          new.funcionario_id, 'whatsapp', new.arquivo, new.midia_mime, new.midia_nome, new.texto, 'WhatsApp')
  on conflict (whatsapp_id) do nothing;
  return new;
end $$;
drop trigger if exists bvek_fin_prelanc_whatsapp on public.whatsapp_mensagens;
create trigger bvek_fin_prelanc_whatsapp after insert on public.whatsapp_mensagens for each row execute function public.bvek_fin_prelanc_whatsapp();

-- quem cuida do financeiro abre o arquivo do pré-lançamento (a pasta do WhatsApp é só do administrador)
drop policy if exists fin_pre_whatsapp_ler on storage.objects;
create policy fin_pre_whatsapp_ler on storage.objects for select to authenticated using (
  bucket_id = 'whatsapp' and public.bvek_pode('{administrador,administrativo}')
  and exists (select 1 from public.fin_prelancamentos p where p.bucket = 'whatsapp' and p.arquivo = storage.objects.name));

-- ---------------------------------------------------------------------
-- 5. REGRAS DE ACESSO (Administrador e Administrativo; apagar: Administrador)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['fin_categorias','fin_prelancamentos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists bvek_ler on public.%I', t);
    execute format('drop policy if exists bvek_inserir on public.%I', t);
    execute format('drop policy if exists bvek_alterar on public.%I', t);
    execute format('drop policy if exists bvek_apagar on public.%I', t);
    execute format($p$create policy bvek_ler on public.%I for select to authenticated using (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_inserir on public.%I for insert to authenticated with check (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_alterar on public.%I for update to authenticated using (public.bvek_pode('{administrador,administrativo}'::text[])) with check (public.bvek_pode('{administrador,administrativo}'::text[]))$p$, t);
    execute format($p$create policy bvek_apagar on public.%I for delete to authenticated using (public.bvek_pode('{administrador}'::text[]))$p$, t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from public.fin_categorias)                                       as categorias_do_plano,
       (select count(*) from information_schema.columns where table_name = 'fin_titulos' and column_name in ('valor_bruto','retencoes','documento','anexos')) as colunas_titulos_deve_ser_4,
       (select count(*) from pg_trigger where tgname in ('bvek_fin_bloqueio','bvek_fin_config_bloqueio','bvek_fin_prelanc_whatsapp')) as gatilhos_deve_ser_4,
       (select count(*) from pg_policies where tablename in ('fin_categorias','fin_prelancamentos')) as regras_deve_ser_8;
