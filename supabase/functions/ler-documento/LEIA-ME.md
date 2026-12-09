# Função `ler-documento` — preencher lançamento com IA (v111)

Lê uma foto ou PDF de boleto, nota fiscal, recibo, cupom ou comprovante e devolve os campos para o
Sistema Financeiro (/financeiro): valor, vencimento, data de pagamento, favorecido, categoria do plano
de contas, retenções, número do documento e linha digitável. Não grava nada: a pessoa confere e salva.

Usada pelo botão **Preencher com IA pelo arquivo** (lançamentos e contas) e pelos **Pré-lançamentos**.

## Publicar

1. O segredo `ANTHROPIC_API_KEY` já existe (é o mesmo da leitura de propostas).
2. Supabase → Edge Functions → Deploy a new function → nome `ler-documento`, cole o `index.ts` desta pasta
   (ou `supabase functions deploy ler-documento`). Deixe a verificação de JWT ligada.

Só Administrador e Administrativo usam. Da pasta do WhatsApp só lê arquivos que viraram pré-lançamento.

## v114: pré-lançamento e compra no cartão

- `{ pre_id }`: lê o arquivo do pré-lançamento, grava a leitura nele (`ia`) e, se quem mandou é o dono do
  cartão, põe a compra em Saídas e cartões (função do banco `bvek_fin_pre_cartao`, migração v114).
- O `whatsapp-webhook` chama assim que a foto chega, com a chave de serviço (não precisa de login).
- Depois de atualizar o código, publique de novo esta função **e** a `whatsapp-webhook`
  (esta continua sem verificação de JWT).
