-- =====================================================================
-- CRM v141: login da contabilidade só para CONSULTAR o Sistema Financeiro
--
-- Pedido do André (22/dez/2026), combinado na reunião de 21/12 com a Innove
-- (ata 005-2026): a contabilidade entra no sistema só para olhar — vê,
-- filtra, abre detalhes e baixa Excel, sem alterar nada.
--
-- Como fica:
--   • perfil novo "contabilidade_fin" (na tela: "Contabilidade — só consulta
--     do Financeiro"). O perfil "Contabilidade" antigo (RH e documentos, que
--     também cria alocações na Agenda) NÃO muda e continua existindo;
--   • enxerga: contas bancárias, livro caixa, plano de contas, compras dos
--     cartões, os comprovantes ligados a eles e a lista de pessoas usada para
--     identificar os Pix (nome, CPF, cargo, contrato, admissão, desligamento);
--   • não enxerga: RH, contracheques, clientes, contratos, propostas, notas
--     fiscais, documentos, contas a pagar/receber, configurações;
--   • não grava nada: nenhuma regra de gravação para ele + trava expressa nas
--     tabelas do financeiro e nos arquivos + gatilho que recusa a gravação
--     mesmo por dentro de uma função do banco.
-- Nada é apagado. Pode rodar mais de uma vez.
-- =====================================================================

-- 1) perfil novo
alter table public.perfis drop constraint if exists perfis_perfil_check;
do $$ declare r record; begin
  for r in select conname from pg_constraint where conrelid = 'public.perfis'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) like '%administrador%' loop
    execute format('alter table public.perfis drop constraint %I', r.conname);
  end loop;
end $$;
alter table public.perfis add constraint perfis_perfil_chk check (perfil in
  ('pendente','administrador','comercial','administrativo','contabilidade','contabilidade_fin','estagiario','consultoria_iso','funcionario','cliente'));

-- 2) não conta como "pessoal do escritório" (não vê empresas, documentos, lista de logins…)
create or replace function public.bvek_ativo() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.bvek_perfil() not in ('funcionario','consultoria_iso','cliente','contabilidade_fin'), false)
$$;

-- 3) leitura
drop policy if exists bvek_cfin_ler on public.fin_contas;
create policy bvek_cfin_ler on public.fin_contas for select to authenticated
  using ((select public.bvek_pode('{contabilidade_fin}'::text[])));
drop policy if exists bvek_cfin_ler on public.fin_movimentos;
create policy bvek_cfin_ler on public.fin_movimentos for select to authenticated
  using ((select public.bvek_pode('{contabilidade_fin}'::text[])));
drop policy if exists bvek_cfin_ler on public.fin_categorias;
create policy bvek_cfin_ler on public.fin_categorias for select to authenticated
  using ((select public.bvek_pode('{contabilidade_fin}'::text[])));
-- das Saídas, só as compras de cartão (é o detalhe das faturas)
drop policy if exists bvek_cfin_ler on public.saidas;
create policy bvek_cfin_ler on public.saidas for select to authenticated
  using (cartao_id is not null and (select public.bvek_pode('{contabilidade_fin}'::text[])));
-- comprovantes anexados aos lançamentos (pasta fin/ do Financeiro)
drop policy if exists bvek_cfin_ler_anexos on storage.objects;
create policy bvek_cfin_ler_anexos on storage.objects for select to authenticated
  using (bucket_id = 'financeiro' and (storage.foldername(name))[1] = 'fin' and public.bvek_pode('{contabilidade_fin}'::text[]));

-- 4) trava de gravação (restritiva: vale por cima de qualquer outra regra, de hoje ou futura)
do $$ declare t text; begin
  foreach t in array array['fin_contas','fin_movimentos','fin_categorias','fin_titulos','fin_config','fin_prelancamentos',
                           'saidas','cartoes','mensalidades','notas_fiscais','pagamentos_autorizacao','push_inscricoes'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    execute format('drop policy if exists bvek_cfin_trava_inc on public.%I', t);
    execute format('drop policy if exists bvek_cfin_trava_alt on public.%I', t);
    execute format('drop policy if exists bvek_cfin_trava_apa on public.%I', t);
    execute format('create policy bvek_cfin_trava_inc on public.%I as restrictive for insert to authenticated with check (not (select public.bvek_pode(''{contabilidade_fin}''::text[])))', t);
    execute format('create policy bvek_cfin_trava_alt on public.%I as restrictive for update to authenticated using (not (select public.bvek_pode(''{contabilidade_fin}''::text[])))', t);
    execute format('create policy bvek_cfin_trava_apa on public.%I as restrictive for delete to authenticated using (not (select public.bvek_pode(''{contabilidade_fin}''::text[])))', t);
  end loop;
end $$;
drop policy if exists bvek_cfin_trava_inc on storage.objects;
drop policy if exists bvek_cfin_trava_alt on storage.objects;
drop policy if exists bvek_cfin_trava_apa on storage.objects;
create policy bvek_cfin_trava_inc on storage.objects as restrictive for insert to authenticated with check (not public.bvek_pode('{contabilidade_fin}'::text[]));
create policy bvek_cfin_trava_alt on storage.objects as restrictive for update to authenticated using (not public.bvek_pode('{contabilidade_fin}'::text[]));
create policy bvek_cfin_trava_apa on storage.objects as restrictive for delete to authenticated using (not public.bvek_pode('{contabilidade_fin}'::text[]));

-- 5) gatilho: recusa mesmo quando a gravação vem de dentro de uma função do banco
create or replace function public.bvek_cfin_so_consulta() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.bvek_perfil() = 'contabilidade_fin' then
    raise exception 'Este login é só de consulta: nada pode ser alterado.' using errcode = '42501';
  end if;
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['fin_contas','fin_movimentos','fin_categorias','fin_titulos','fin_config','fin_prelancamentos',
                           'saidas','cartoes','mensalidades','notas_fiscais','pagamentos_autorizacao','iso_obrigacoes','iso_avaliacoes'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    execute format('drop trigger if exists bvek_cfin_so_consulta on public.%I', t);
    execute format('create trigger bvek_cfin_so_consulta before insert or update or delete on public.%I for each statement execute function public.bvek_cfin_so_consulta()', t);
  end loop;
end $$;

-- 6) leituras prontas (sem abrir as tabelas inteiras)
-- pessoas para identificar os Pix: sem telefone, e-mail, salário nem código interno
create or replace function public.bvek_fin_pessoas()
returns table (nome text, cpf text, cargo text, tipo_contrato text, data_admissao date, data_desligamento date, ativo boolean)
language sql stable security definer set search_path = public as $$
  select f.nome, regexp_replace(coalesce(f.cpf,''), '\D', '', 'g'), f.cargo, r.tipo_contrato, f.data_admissao, f.data_desligamento, coalesce(f.ativo, true)
    from public.funcionarios f
    left join lateral (select x.tipo_contrato from public.funcionario_rh x where x.funcionario_id = f.id limit 1) r on true
   where public.bvek_pode('{administrador,contabilidade_fin}'::text[])
   order by f.nome
$$;
-- cartões: sem o celular do dono
create or replace function public.bvek_fin_cartoes()
returns table (id uuid, nome text, final text, banco text, titular text)
language sql stable security definer set search_path = public as $$
  select c.id, c.nome, c.final, c.banco, c.titular from public.cartoes c
   where public.bvek_pode('{administrador,contabilidade_fin}'::text[]) order by c.nome
$$;
revoke all on function public.bvek_fin_pessoas() from public, anon;
revoke all on function public.bvek_fin_cartoes() from public, anon;
grant execute on function public.bvek_fin_pessoas() to authenticated;
grant execute on function public.bvek_fin_cartoes() to authenticated;

notify pgrst, 'reload schema';

-- CONFERÊNCIA (esperado: 4 | 1 | 36 | 3 | 13 | 0)
select
  (select count(*) from pg_policies where schemaname='public'  and policyname='bvek_cfin_ler')                       as leituras_deve_ser_4,
  (select count(*) from pg_policies where schemaname='storage' and policyname='bvek_cfin_ler_anexos')                as anexos_deve_ser_1,
  (select count(*) from pg_policies where schemaname='public'  and policyname like 'bvek_cfin_trava%')               as travas_deve_ser_36,
  (select count(*) from pg_policies where schemaname='storage' and policyname like 'bvek_cfin_trava%')               as travas_arquivos_deve_ser_3,
  (select count(*) from pg_trigger where tgname='bvek_cfin_so_consulta' and not tgisinternal)                        as gatilhos_deve_ser_13,
  (select count(*) from pg_policies where cmd in ('INSERT','UPDATE','DELETE','ALL') and permissive='PERMISSIVE'
      and coalesce(qual,'')||coalesce(with_check,'') like '%contabilidade_fin%')                                     as regras_que_deixam_gravar_deve_ser_0;
