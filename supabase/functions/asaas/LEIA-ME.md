# Função `asaas` — extrato do ASAAS no Sistema Financeiro (v110)

Puxa o extrato e o saldo da conta ASAAS da Verde Brasilis e lança no livro caixa do /financeiro.
Roda sozinha a cada 3 horas (agendamento criado pela migração v110) e também pelo botão
**Buscar no ASAAS agora** (Contas bancárias → Ligação com o ASAAS).

## Ligar (uma vez só)

1. **Rode a migração** `supabase/migracao_crm_v110_sistema_financeiro_contas_asaas.sql` no SQL Editor do Supabase.
2. **Gere a chave no ASAAS**: Integrações → Chaves de API → Gerar chave. Se o ASAAS oferecer escolher
   permissões, basta a de **leitura do extrato/financeiro** (`FINANCIAL_TRANSACTION:READ`) e de leitura de
   cobranças e clientes (para pôr o nome do cliente na descrição). Copie a chave: ela aparece uma vez só.
3. **Guarde a chave no Supabase**: Edge Functions → Secrets → Add new secret
   - nome: `ASAAS_API_KEY`
   - valor: a chave do ASAAS
   (A chave fica só lá. Nunca no código, no GitHub ou no navegador.)
4. **Publique a função**: Edge Functions → Deploy a new function → nome `asaas`, cole o `index.ts` desta pasta
   (ou, com a CLI: `supabase functions deploy asaas`). Deixe a verificação de JWT **ligada** (padrão).
5. No /financeiro → Contas bancárias: informe o **saldo inicial** da conta ASAAS (o saldo do fim do dia
   anterior ao primeiro dia que vai entrar), clique em **Testar a chave** e depois em **Buscar agora**.

Para testar no ambiente de testes do ASAAS, crie também o segredo `ASAAS_URL` = `https://api-sandbox.asaas.com/v3`.

## Se der erro

O erro aparece em Contas bancárias e na Visão geral (`fin_config.asaas_ultimo_erro`).
- "O ASAAS recusou a chave": gere outra chave e salve de novo o segredo.
- "Falta a chave do ASAAS": o segredo `ASAAS_API_KEY` não foi criado.
- "A função ainda não foi publicada": faça o passo 4.
