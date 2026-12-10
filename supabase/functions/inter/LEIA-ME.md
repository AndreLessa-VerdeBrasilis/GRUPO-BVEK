# Função `inter` — extrato do Banco Inter no Sistema Financeiro (v124)

Puxa o extrato e o saldo da conta Inter da Verde Brasilis e lança no livro caixa do /financeiro.
Roda sozinha a cada 3 horas (agendamento criado pela migração v124) e também pelo botão
**Buscar no Inter agora** (Contas bancárias → Ligação com o Inter).
Quando entram linhas novas, o banco liga sozinho os débitos automáticos "a confirmar" das mensalidades.

## Ligar (uma vez só)

1. **Rode a migração** `supabase/migracao_crm_v124_debito_automatico_inter.sql` no SQL Editor do Supabase.
2. **Crie a integração no Inter** (Internet Banking do Inter Empresas, com o usuário master/administrador da conta):
   - menu **Soluções para sua empresa → Nova integração** (em alguns acessos aparece como **API Banking / Integrações**);
   - nome: `CRM Grupo BVEK`;
   - permissões: marque **só "Consultar extrato e saldo"** (leitura). Não marque pagamentos, Pix nem boletos;
   - confirme com o token/código do celular;
   - **baixe o certificado**: vem um arquivo .zip com dois arquivos — um `.crt` (certificado) e um `.key` (chave).
     Guarde o .zip numa pasta segura (não no SharePoint aberto, não no GitHub);
   - anote o **Client ID** e o **Client Secret** que aparecem na integração.
3. **Guarde no Supabase**: Edge Functions → Secrets → Add new secret (um de cada vez):
   - `INTER_CLIENT_ID` = o Client ID
   - `INTER_CLIENT_SECRET` = o Client Secret
   - `INTER_CERT` = abra o arquivo `.crt` no Bloco de Notas, copie **tudo** (de `-----BEGIN CERTIFICATE-----` até `-----END CERTIFICATE-----`) e cole
   - `INTER_KEY` = abra o arquivo `.key` no Bloco de Notas, copie **tudo** (de `-----BEGIN ...` até `-----END ...`) e cole
   - (só se a integração tiver mais de uma conta) `INTER_CONTA` = número da conta corrente, só os números
   Nada disso vai para o código, o GitHub ou o navegador.
4. **Publique a função**: Edge Functions → Deploy a new function → nome `inter`, cole o `index.ts` desta pasta
   (ou, com a CLI: `supabase functions deploy inter`). Deixe a verificação de JWT **ligada** (padrão).
5. No /financeiro → Contas bancárias: confira o **saldo inicial** da conta Inter (o saldo do fim do dia
   anterior ao primeiro dia que vai entrar), clique em **Testar a ligação** e depois em **Buscar agora**.

O certificado do Inter vence (normalmente em 1 ano). Quando vencer, gere outro na mesma integração e troque
`INTER_CERT` e `INTER_KEY`.

## Se der erro

O erro aparece em Contas bancárias e na Visão geral (`fin_config.inter_ultimo_erro`).
- "Falta ligar o Inter": algum segredo do passo 3 não foi criado.
- "O Inter recusou as credenciais": Client ID/Secret errados ou a integração sem a permissão de extrato.
- "O Inter não aceitou o certificado": o `.crt` e o `.key` não são da mesma integração, foram colados pela
  metade ou venceram.
- "A função ainda não foi publicada": faça o passo 4.

Se o extrato já tiver sido importado por OFX antes da ligação, as linhas do Inter podem aparecer repetidas:
na primeira busca, use **de/até** começando no dia seguinte ao último OFX importado.
