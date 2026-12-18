# Função `site-orcamento` — pedidos de orçamento dos sites (v140)

Recebe o formulário de orçamento dos sites da Engekat, Verde Brasilis, BrasiLimp, Kat Seguros e Grupo BVEK,
grava em `site_orcamentos` e manda um e-mail para o comercial da marca, com cópia para comercial@bvek.com.br.
Responder o e-mail responde direto ao cliente.

## Publicar (uma vez)

1. Rode a migração `migracao_crm_v140_orcamentos_dos_sites.sql` no SQL Editor do Supabase.
2. Supabase → Edge Functions → Deploy a new function → nome `site-orcamento`, cole o `index.ts` desta pasta.
3. **Desligue a verificação de JWT** (Enforce JWT verification = off): o visitante do site não faz login.
4. Os segredos do Microsoft 365 (`MS_TENANT_ID`, `MS_CLIENT_ID`, `MS_CLIENT_SECRET`, `MS_REMETENTE`) já existem.
   Opcional: `SITE_ORCAMENTO_COPIA` muda o e-mail que recebe cópia de todos os pedidos.

## Destinos

| Marca | E-mail |
| --- | --- |
| engekat | comercial@engekat.com.br |
| verdebrasilis | comercial@verdebrasilis.com.br |
| brasilimp | comercial@brasilimp.com.br |
| katseguros | comercial@katseguros.com.br |
| bvek | comercial@bvek.com.br |

## Proteções

Só aceita pedidos dos domínios das marcas (e prévias `*.vercel.app`), campo-isca contra robôs,
até 200 pedidos por marca a cada 24 h e tamanho máximo por campo. Se o e-mail falhar, o pedido fica
gravado com `email_enviado = false` e o motivo em `erro_email`. Se a função estiver fora do ar,
o site abre o e-mail do visitante já preenchido, para o pedido não se perder.
