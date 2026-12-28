# Função `copia-arquivos` — cópia semanal dos arquivos no SharePoint (v145)

1. Rode a migração `supabase/migracao_crm_v145_envio_recibos_copia_arquivos.sql`.
2. Supabase → Edge Functions → Deploy a new function → nome `copia-arquivos`, cole o `index.ts`. JWT **ligado**. Sem segredo novo.
3. No CRM: Usuários → Cópia de segurança dos arquivos → **Copiar agora** (a 1ª vez leva alguns minutos; deixe a tela aberta).

Depois roda sozinha todo domingo de madrugada. Destino: Grupo BVEK › 00_GESTAO › 00.6_BACKUPS › CRM ARQUIVOS (RESTRITO), só para os
administradores do CRM. Nunca apaga nada no SharePoint. Copia só os **arquivos**; os dados das tabelas dependem do backup do Supabase (plano Pro).
