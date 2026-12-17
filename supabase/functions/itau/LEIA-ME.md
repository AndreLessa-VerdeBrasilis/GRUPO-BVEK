# Função `itau` — extrato do Itaú Empresas no Sistema Financeiro (v138)

Puxa o extrato da conta corrente do Itaú da Verde Brasilis (API de Extrato Conta Corrente do Itaú)
e lança no livro caixa do /financeiro. Roda sozinha a cada 3 horas (agendamento criado pela migração v138)
e pelos botões **Buscar no Itaú agora** e **Conferir desde o início** (Contas bancárias → Ligação com o Itaú).

**Nada entra duas vezes:**
- cada lançamento do Itaú tem um código fixo → guardado em `id_externo` (`itau:<código>`);
- o que já entrou por OFX/CSV é reconhecido por **dia + valor** (o OFX do Itaú troca o código a cada download):
  a linha do OFX fica como está e só ganha o selo **API** (`conferido_api_id`); só entra o que faltava;
- pagamentos em lote (ex.: **SISPAG SALARIOS**) vêm da API como um resumo sem código, com o número de
  pagamentos, e **sem** os pagamentos separados: entram como uma linha, igual ao extrato;
- por segurança, a trava de repetidos (v132) também vale para as linhas do Itaú.

## Ligar (uma vez só)

O certificado já foi gerado em 17/12/2026 (pasta **Itaú** na área de trabalho do computador da Aila,
seguindo o PDF "Obter Certificado e Solicitar Access Token" do Itaú). Guarde a pasta em lugar seguro: a chave `.key`
não tem como ser recuperada.

1. **Rode a migração** `supabase/migracao_crm_v138_itau_extrato_api.sql` no SQL Editor do Supabase.
2. **Guarde no Supabase**: Edge Functions → Secrets → Add new secret (um de cada vez):
   - `ITAU_CLIENT_ID` = o Client ID (planilha "Credencial e Token" / `credenciais.txt`)
   - `ITAU_CLIENT_SECRET` = o Client Secret (`credenciais.txt`; é a 1ª linha do `resposta_itau.txt`)
   - `ITAU_CERT` = abra o `certificado.crt` no Bloco de Notas e copie **tudo**, de `-----BEGIN CERTIFICATE-----` até `-----END CERTIFICATE-----`
   - `ITAU_KEY` = abra o `itau_verde_brasilis.key` no Bloco de Notas e copie **tudo**, de `-----BEGIN ...` até `-----END ...`
   - `ITAU_CONTA` = agência (4) + `00` + conta (5) + dígito (1), só números (12 ao todo)
   Nada disso vai para o código, o GitHub ou o navegador.
3. **Publique a função**: Edge Functions → Deploy a new function → nome `itau`, cole o `index.ts` desta pasta
   (ou, com a CLI: `supabase functions deploy itau`). Deixe a verificação de JWT **ligada** (padrão).
4. No /financeiro → Contas bancárias → Ligação com o Itaú: **Testar a ligação** e depois **Conferir desde o início**.

## Renovar o certificado (vale 1 ano — vence por volta de 17/12/2027)

Uns 30 dias antes de vencer, gere um certificado novo pelo mesmo PDF do Itaú (novo CSR + novo `.key`) e troque
`ITAU_CERT`, `ITAU_KEY` e `ITAU_CLIENT_SECRET` no Supabase.

## Se der erro

O erro aparece em Contas bancárias e na Visão geral (`fin_config.itau_ultimo_erro`).
- "Falta ligar o Itaú": algum segredo do passo 2 não foi criado.
- "ITAU_CONTA precisa ter 12 números": confira agência + 00 + conta + dígito.
- "O Itaú recusou as credenciais": Client ID ou Client Secret errados.
- "o Itaú ainda não liberou a consulta" (401/403): os escopos levam até 2 dias úteis depois de gerar o certificado.
- "O Itaú não aceitou o certificado": o `.crt` e o `.key` não são do mesmo CSR, foram colados pela metade ou venceram.
- "A função ainda não foi publicada": faça o passo 3.

## Testado no Git Bash (17/12/2026)

- token: `POST https://sts.itau.com.br/api/oauth/token` com certificado (no Git Bash do Windows só funcionou com `.pfx` e `--tls-max 1.2`; a função usa o `.crt` + `.key`);
- extrato: `GET https://account-statement.api.itau.com/account-statement/v1/statements/<ITAU_CONTA>?type=current_account&start_date=AAAA-MM-DD&end_date=AAAA-MM-DD`
  com `Authorization: Bearer`, `x-itau-apikey` (Client ID) e `x-itau-correlationID`; **exige o certificado** (sem ele a conexão cai);
- resposta: `data[].events[]` (lançamentos: `id`, `date.accounting/event`, `literal.complete/shortened`, `amount.value` com sinal,
  `counterpart.name`), `data[].balances[]` (saldos) e `pagination` (`page`, `total_pages`, `links.next`).
