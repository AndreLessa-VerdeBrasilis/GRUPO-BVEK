-- =====================================================================
-- CRM Grupo BVEK — migração v129 (11/12/2026)
-- Várias notas fiscais por compra (Saídas e cartões), cada uma com o seu valor
--
-- Pedido do André: em 2027 a empresa vai cobrar nota de tudo o que compra.
-- No Mercado Livre uma compra pode ter vários vendedores (várias notas) ou
-- nota de só parte dos itens. Agora:
--   • cada compra guarda uma LISTA de notas (saidas.notas), cada uma com o
--     arquivo, o valor e uma descrição opcional;
--   • a tela mostra quanto as notas cobrem do valor da compra e marca
--     "nota parcial" quando falta;
--   • a coluna antiga saidas.nota_path continua existindo (= a primeira nota),
--     para as funções que já gravam nela (nota do WhatsApp, parcelas,
--     pagamentos) continuarem funcionando: quando alguma delas grava uma nota
--     nova em nota_path, o banco acrescenta essa nota na lista sozinho.
--
-- Como usar: Supabase → SQL Editor → New query → colar TUDO → Run.
-- Pode rodar mais de uma vez sem duplicar nada. Nada é apagado.
-- =====================================================================

begin;

-- 1. Lista de notas: [{"path": "...", "valor": 123.45, "desc": "...", "em": "...", "por": "..."}]
--    valor vazio = nota da compra inteira (quando é a única nota)
alter table public.saidas add column if not exists notas jsonb not null default '[]'::jsonb;

-- 2. As notas que já existem entram na lista (sem valor = nota da compra inteira)
update public.saidas
   set notas = jsonb_build_array(jsonb_build_object('path', nota_path))
 where nota_path is not null and nota_path <> ''
   and (notas is null or notas = '[]'::jsonb);

-- 3. Mantém nota_path (= primeira nota) e lista sempre em acordo
create or replace function public.bvek_saidas_notas() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.notas is null or jsonb_typeof(new.notas) <> 'array' then
    new.notas := '[]'::jsonb;
  end if;
  -- quem ainda grava só em nota_path (WhatsApp, parcelas, pagamentos): a nota entra na lista
  if new.nota_path is not null and new.nota_path <> ''
     and (tg_op = 'INSERT' or new.nota_path is distinct from old.nota_path)
     and not exists (select 1 from jsonb_array_elements(new.notas) e where e->>'path' = new.nota_path) then
    new.notas := new.notas || jsonb_build_array(jsonb_build_object('path', new.nota_path, 'em', now()));
  end if;
  -- nota_path = a primeira nota da lista (ou vazio)
  new.nota_path := (select e->>'path' from jsonb_array_elements(new.notas) with ordinality x(e, i)
                     where coalesce(e->>'path', '') <> '' order by i limit 1);
  return new;
end $$;
drop trigger if exists bvek_saidas_notas on public.saidas;
create trigger bvek_saidas_notas before insert or update on public.saidas
  for each row execute function public.bvek_saidas_notas();

-- 4. Nota que veio pelo WhatsApp: quem vê a compra abre o arquivo, seja a 1ª nota ou outra da lista
drop policy if exists saidas_nota_whatsapp_ler on storage.objects;
create policy saidas_nota_whatsapp_ler on storage.objects for select to authenticated using (
  bucket_id = 'whatsapp'
  and exists (select 1 from public.saidas s
               where s.nota_path = 'whatsapp:' || storage.objects.name
                  or s.notas @> jsonb_build_array(jsonb_build_object('path', 'whatsapp:' || storage.objects.name))));

commit;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select (select count(*) from information_schema.columns
         where table_schema = 'public' and table_name = 'saidas' and column_name = 'notas')        as coluna_criada_deve_ser_1,
       (select count(*) from pg_trigger where tgname = 'bvek_saidas_notas')                        as gatilho_deve_ser_1,
       (select count(*) from public.saidas where nota_path is not null)                            as compras_com_nota,
       (select count(*) from public.saidas where jsonb_array_length(notas) > 0)                    as compras_com_lista_de_notas_deve_ser_igual,
       (select count(*) from public.saidas where nota_path is null and jsonb_array_length(notas) > 0) as diferencas_deve_ser_0;
