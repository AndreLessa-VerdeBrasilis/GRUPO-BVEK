# Função `sinapi` — atualização mensal da SINAPI no orçamento (v115)

A Caixa publica a SINAPI todo mês (por volta do dia 10 a 15 do mês seguinte) no endereço
`https://www.caixa.gov.br/Downloads/sinapi-relatorios-mensais/SINAPI-AAAA-MM-formato-xlsx.zip`.
O navegador não consegue baixar direto do site da Caixa; esta função faz a ponte.
Quem lê o Excel e grava no banco é o próprio CRM (no navegador de quem está logado).

## Ligar (uma vez só)

1. Rode a migração `supabase/migracao_crm_v115_orcamento_bases_sinapi.sql` no SQL Editor.
2. Publique a função: Edge Functions → Deploy a new function → nome `sinapi`, cole o `index.ts`
   desta pasta (ou `supabase functions deploy sinapi`). Deixe a verificação de JWT **ligada** (padrão).
   Não precisa de segredo.
3. Abra o CRM como Administrador: na primeira vez ele percebe que não há SINAPI no banco
   e começa a importar sozinho (uma faixa no pé da tela mostra o andamento; leva alguns minutos).

## Como fica atualizada

- Toda vez que um Administrador ou Administrativo abre o CRM (no máximo uma vez por dia),
  o CRM pergunta à função qual é o mês mais novo publicado. Se for mais novo que o último
  importado (tabela `orc_sinapi_importacoes`), a importação começa sozinha.
- Também dá para atualizar à mão: Fornecedores → Insumos e composições → Atualizar SINAPI.
- Só o RJ é gravado, com e sem desoneração. Os itens (coeficientes) de meses antigos saem
  na importação do mês novo; os insumos e composições são atualizados pelo código.

## Se a Caixa recusar o servidor (403)

O site da Caixa bloqueia muitos servidores. O CRM chama a função pela região de São Paulo do Supabase;
se ainda vier 403, aparece no pé da tela a faixa "SINAPI MM/AAAA: atualize em 2 cliques": baixar o arquivo
pela ligação (abre no navegador, que a Caixa aceita) e enviar o arquivo baixado. A faixa volta toda vez
que o CRM abre enquanto a SINAPI estiver atrasada.

## Se der erro

O erro aparece na faixa da importação e fica em `orc_sinapi_importacoes.erro`.
- "A função ainda não foi publicada": faça o passo 2.
- "A Caixa não entregou o arquivo": o site da Caixa pode estar fora do ar; tente mais tarde.
- Se a Caixa mudar o formato do arquivo, o CRM avisa qual aba ou coluna não achou.
