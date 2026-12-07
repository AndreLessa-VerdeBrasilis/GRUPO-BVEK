-- =====================================================================
-- CRM v104: Registro de Empregado na ficha + Política de privacidade
-- =====================================================================
-- 1) funcionario_rh.registro (jsonb): dados do Registro de Empregado
--    (matrícula eSocial, nascimento, filiação, RG, CTPS, título, endereço,
--    estado civil, escolaridade, CBO, horário, FGTS, banco do PIS,
--    alterações de salário/cargo, férias, ocorrências etc.). Fica na mesma
--    linha do salário, então só chega a quem já vê o RH completo
--    (administrador, administrativo e contabilidade).
-- 2) Tipo de documento "Política de privacidade e monitoramento"
--    (veículos, equipamentos, sistemas e cartão corporativo), gerado pela
--    ficha do funcionário → Admissão e guardado em Documentos.
-- Pode rodar mais de uma vez.
-- =====================================================================

alter table public.funcionario_rh
  add column if not exists registro jsonb not null default '{}'::jsonb;

insert into public.tipos_documento (nome, categoria, orgao, validade_dias, dias_aviso, ordem)
values ('Política de privacidade e monitoramento', 'funcionario', 'RH', null, 0, 209)
on conflict (nome) do nothing;

-- ---------------------------------------------------------------------
-- Conferência
-- ---------------------------------------------------------------------
select 'coluna funcionario_rh.registro' as item,
       exists(select 1 from information_schema.columns where table_schema='public'
              and table_name='funcionario_rh' and column_name='registro')::text as resultado
union all select 'tipo "Política de privacidade e monitoramento" (deve ser 1)',
       (select count(*) from public.tipos_documento where nome = 'Política de privacidade e monitoramento')::text
union all select 'funcionários com registro preenchido',
       (select count(*) from public.funcionario_rh where registro <> '{}'::jsonb)::text;
