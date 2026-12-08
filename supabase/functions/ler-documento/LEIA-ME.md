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
