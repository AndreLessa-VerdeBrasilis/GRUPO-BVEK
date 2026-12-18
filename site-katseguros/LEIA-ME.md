# Site da Kat Corretora de Seguros (www.katseguros.com.br)

> Versão 2 do site (18/12/2026). Gerada pelo script build_v2.py; fotos carregadas da Unsplash (licença livre).

Site estático (HTML + CSS). Tudo nesta pasta `site-katseguros/`.

## Publicar (uma vez só)
1. Vercel → **Add New → Project** → repositório `GRUPO-BVEK`.
2. **Root Directory** = `site-katseguros`, Framework *Other*, **Deploy**. Projeto separado do CRM e do site do grupo.
3. **Settings → Domains**: `www.katseguros.com.br` (principal), `katseguros.com.br`, `katcorretora.com.br` e `www.katcorretora.com.br` (os três redirecionam para o www, também pelo `vercel.json`).
4. No DNS do domínio (Microsoft 365): `A` @ → `76.76.21.21` e `CNAME` www → `cname.vercel-dns.com` (ou os valores que a Vercel mostrar). Não apagar os registros de e-mail.

## Mudar textos
Edite os arquivos `.html` desta pasta e faça o commit: a Vercel publica sozinha.
Medição: Google Tag Manager GTM-5BB39HBN.
