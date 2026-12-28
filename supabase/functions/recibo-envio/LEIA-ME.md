# Função `recibo-envio` — recibo assinado por e-mail e WhatsApp (v145)

1. Rode a migração `supabase/migracao_crm_v145_envio_recibos_copia_arquivos.sql`.
2. Supabase → Edge Functions → Deploy a new function → nome `recibo-envio`, cole o `index.ts`. JWT **ligado**. Sem segredo novo.
3. WhatsApp automático (opcional; sem isto o CRM abre o WhatsApp com a mensagem pronta): no Gerenciador do WhatsApp crie o modelo
   - nome `recibo_assinado`, categoria **Utilidade**, idioma Português (BR), cabeçalho **Documento**, sem botões
   - corpo: `Olá, {{1}}! Segue em anexo o recibo {{2}} assinado, referente a {{3}}. Em caso de dúvida, fale com o RH do Grupo BVEK.`
   - exemplos: `Maria`, `REC-2026-001`, `reembolso de despesa`

   Depois de aprovado, escreva `recibo_assinado` em Agenda → WhatsApp → Modelo do recibo assinado.
