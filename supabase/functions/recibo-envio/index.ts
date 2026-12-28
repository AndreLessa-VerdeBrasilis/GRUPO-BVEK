// =====================================================================
// CRM Grupo BVEK — função "recibo-envio" (Supabase Edge Function) · v145
// RH → Recibos: manda a via ASSINADA do recibo ao funcionário e à
// contabilidade, por e-mail (Microsoft 365) e WhatsApp (Meta).
//
// Usa o que já existe, sem segredo novo:
//   e-mail:   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET, MS_REMETENTE
//   WhatsApp: tabela whatsapp_convocacao_config (Agenda → WhatsApp), com o
//             modelo meta_modelo_recibo: cabeçalho DOCUMENTO e 3 variáveis
//             ({{1}} nome, {{2}} número do recibo, {{3}} do que se trata).
//             Sem o modelo, devolve um link de 7 dias para o CRM abrir o
//             WhatsApp com a mensagem pronta.
//
// Pedido (POST com JSON), só o que for para enviar:
//   { recibo_id, func_email, func_fone, cont_emails: ["…"], cont_fone }
//
// Só Administrador e RH. Só recibo emitido, com a via assinada em PDF.
// Cada envio fica em recibos_funcionario.envios.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const EMAIL_OK = /^[^\s@;,<>]+@[^\s@;,<>]+\.[^\s@;,<>]+$/;
const LIMITE = 3 * 1024 * 1024;
const escHtml = (t: string) => t.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
function base64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}
function foneMeta(t: unknown): string {
  const d = String(t || "").replace(/\D/g, "");
  if (d.length === 10 || d.length === 11) return "55" + d;
  if ((d.length === 12 || d.length === 13) && d.startsWith("55")) return d;
  return "";
}
const primeiroNome = (n: string) => {
  const p = String(n || "").trim().split(/\s+/)[0] || "";
  return p ? p.charAt(0).toUpperCase() + p.slice(1).toLowerCase() : "";
};
const dataBr = (iso: string) => (iso ? iso.slice(8, 10) + "/" + iso.slice(5, 7) + "/" + iso.slice(0, 4) : "");
const reais = (v: unknown) => "R$ " + Number(v || 0).toLocaleString("pt-BR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
// a Meta não aceita quebra de linha nem variável vazia
const param = (t: string) => ({ type: "text", text: String(t || "-").replace(/\s+/g, " ").trim().slice(0, 300) || "-" });
type Envio = { canal: string; destino: string; para: string; ok: boolean; erro?: string | null; em: string; por: string };

async function tokenM365(): Promise<string> {
  const tenant = Deno.env.get("MS_TENANT_ID"), clientId = Deno.env.get("MS_CLIENT_ID"), segredo = Deno.env.get("MS_CLIENT_SECRET");
  if (!tenant || !clientId || !segredo || !Deno.env.get("MS_REMETENTE")) throw new Error("Falta configurar o envio pelo Microsoft 365 (segredos MS_…).");
  const r = await fetch(`https://login.microsoftonline.com/${encodeURIComponent(tenant)}/oauth2/v2.0/token`, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: clientId, client_secret: segredo, scope: "https://graph.microsoft.com/.default" }),
  });
  const b = await r.json().catch(() => ({}));
  if (!r.ok || !b.access_token) throw new Error("O Microsoft 365 recusou o aplicativo: " + (b.error_description || b.error || r.status));
  return b.access_token;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
    if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo no CRM." }, 401);
    const { data: perfil } = await adm.from("perfis").select("perfil,ativo,nome,email").eq("id", user.id).maybeSingle();
    if (!perfil || !perfil.ativo || !["administrador", "administrativo"].includes(perfil.perfil)) return json({ erro: "Seu perfil não pode enviar recibos." }, 403);
    const quem = perfil.nome || perfil.email || user.email || "";

    // 1. confere o pedido
    const p = await req.json().catch(() => ({}));
    const funcEmail = String(p.func_email || "").trim(), funcPediuFone = !!String(p.func_fone || "").trim(), contPediuFone = !!String(p.cont_fone || "").trim();
    const contEmails: string[] = (Array.isArray(p.cont_emails) ? p.cont_emails : []).map((x: unknown) => String(x).trim()).filter(Boolean).slice(0, 6);
    const ruim = [funcEmail, ...contEmails].find((e) => e && !EMAIL_OK.test(e));
    if (ruim) return json({ erro: "E-mail inválido: " + ruim }, 400);
    const funcFone = foneMeta(p.func_fone), contFone = foneMeta(p.cont_fone);
    if ((funcPediuFone && !funcFone) || (contPediuFone && !contFone)) return json({ erro: "Celular inválido: informe com DDD." }, 400);
    if (!funcEmail && !funcFone && !contEmails.length && !contFone) return json({ erro: "Escolha para quem enviar." }, 400);

    // 2. o recibo e a via assinada
    const { data: r } = await adm.from("recibos_funcionario").select("*").eq("id", String(p.recibo_id || "")).maybeSingle();
    if (!r) return json({ erro: "Recibo não encontrado." }, 404);
    if (r.situacao !== "emitido") return json({ erro: "Este recibo foi cancelado." }, 400);
    const caminho = String(r.assinado_arquivo || "");
    if (!caminho) return json({ erro: "Anexe primeiro o recibo assinado." }, 400);
    if (!caminho.startsWith(`recibos/${r.id}/`) || caminho.includes("..")) return json({ erro: "Arquivo fora da pasta do recibo." }, 400);
    if (!/\.pdf$/i.test(caminho)) return json({ erro: "A via assinada precisa estar em PDF. Anexe o arquivo de novo." }, 400);
    const { data: f } = await adm.from("funcionarios").select("nome").eq("id", r.funcionario_id).maybeSingle();
    const { data: arq, error: ea } = await adm.storage.from("rh").download(caminho);
    if (ea || !arq) return json({ erro: "Não foi possível ler o recibo assinado." }, 404);
    const bytes = new Uint8Array(await arq.arrayBuffer());
    const nomeFunc = String(f?.nome || ""), arquivo = `RECIBO_${r.numero}_ASSINADO.pdf`;
    const assuntoRec = (Array.isArray(r.itens) ? r.itens : []).map((i: { descricao?: string }) => i.descricao).filter(Boolean).join("; ") || "pagamento";
    const envios: Envio[] = [], links: { destino: string; fone: string; url: string }[] = [];
    const reg = (canal: string, destino: string, para: string, erro: string | null) =>
      envios.push({ canal, destino, para, ok: !erro, erro: erro ? erro.slice(0, 300) : null, em: new Date().toISOString(), por: quem });

    // 3. e-mail (um para o funcionário, outro para a contabilidade)
    const mails = [
      ...(funcEmail ? [{ destino: "funcionario", para: [funcEmail], ola: `Olá, ${primeiroNome(nomeFunc)}!`,
        texto: `Segue em anexo a sua via assinada do recibo ${r.numero}, de ${reais(r.valor)}, pago em ${dataBr(String(r.pago_em || ""))}. Guarde este e-mail.` }] : []),
      ...(contEmails.length ? [{ destino: "contabilidade", para: contEmails, ola: "Prezados,",
        texto: `Segue em anexo o recibo ${r.numero} assinado por ${nomeFunc}, de ${reais(r.valor)}, pago em ${dataBr(String(r.pago_em || ""))}, para conhecimento e providências na folha ou na rescisão, se for o caso.` }] : []),
    ];
    if (mails.length) {
      let tok = "", falha: string | null = bytes.length > LIMITE ? "O arquivo assinado passa de 3 MB." : null;
      if (!falha) try { tok = await tokenM365(); } catch (e) { falha = String((e as Error).message || e); }
      for (const m of mails) {
        let erro = falha;
        if (!erro) try {
          const html = `<div style="font-family:Calibri,Arial,sans-serif;font-size:15px;color:#222;max-width:640px;line-height:1.55">
            <p>${escHtml(m.ola)}</p><p>${escHtml(m.texto)}</p><p><strong>Referente a:</strong> ${escHtml(assuntoRec)}<br><strong>Motivo:</strong> ${escHtml(String(r.motivo || ""))}</p>
            <p>Em caso de dúvida, fale com o RH.</p><p>RH — Grupo BVEK</p></div>`;
          const rs = await fetch(`https://graph.microsoft.com/v1.0/users/${encodeURIComponent(Deno.env.get("MS_REMETENTE")!)}/sendMail`, {
            method: "POST", headers: { Authorization: "Bearer " + tok, "Content-Type": "application/json" },
            body: JSON.stringify({ message: { subject: `Recibo ${r.numero} assinado${m.destino === "contabilidade" ? " — " + nomeFunc : ""}`, body: { contentType: "HTML", content: html },
              toRecipients: m.para.map((address) => ({ emailAddress: { address } })),
              attachments: [{ "@odata.type": "#microsoft.graph.fileAttachment", name: arquivo, contentType: "application/pdf", contentBytes: base64(bytes) }] }, saveToSentItems: true }),
          });
          if (rs.status !== 202) { const t = await rs.text(); erro = t; try { erro = JSON.parse(t).error.message; } catch (_) { /* texto puro */ } erro = "O Microsoft 365 não enviou: " + erro; }
        } catch (e) { erro = String((e as Error).message || e); }
        reg("email", m.destino, m.para.join("; "), erro);
      }
    }

    // 4. WhatsApp
    const zaps = [
      ...(funcFone ? [{ destino: "funcionario", fone: funcFone, nome: primeiroNome(nomeFunc), sobre: assuntoRec }] : []),
      ...(contFone ? [{ destino: "contabilidade", fone: contFone, nome: "equipe da contabilidade", sobre: `${nomeFunc}: ${assuntoRec}` }] : []),
    ];
    if (zaps.length) {
      const { data: s, error: es } = await adm.storage.from("rh").createSignedUrl(caminho, 7 * 86400);
      if (es || !s) throw new Error("Não foi possível gerar o link do recibo.");
      const { data: cfg } = await adm.from("whatsapp_convocacao_config").select("*").eq("id", 1).maybeSingle();
      const modelo = String(cfg?.meta_modelo_recibo || "").trim(), pronto = !!(cfg && cfg.ativo !== false && cfg.meta_token && cfg.meta_phone_id && modelo);
      for (const z of zaps) {
        if (!pronto) { links.push({ destino: z.destino, fone: z.fone, url: s.signedUrl }); continue; }
        let erro: string | null = null;
        try {
          const rs = await fetch(`https://graph.facebook.com/v24.0/${encodeURIComponent(String(cfg.meta_phone_id).trim())}/messages`, {
            method: "POST", headers: { Authorization: "Bearer " + String(cfg.meta_token).trim(), "Content-Type": "application/json" },
            body: JSON.stringify({ messaging_product: "whatsapp", to: z.fone, type: "template", template: { name: modelo, language: { code: cfg.meta_idioma || "pt_BR" },
              components: [{ type: "header", parameters: [{ type: "document", document: { link: s.signedUrl, filename: arquivo } }] },
                { type: "body", parameters: [z.nome, r.numero, z.sobre].map(param) }] } }),
          });
          if (!rs.ok) { const t = await rs.text(); erro = t; try { const e = JSON.parse(t).error; erro = `${e.error_data?.details || e.message} [Meta: código ${e.code}]`; } catch (_) { /* texto puro */ } }
        } catch (e) { erro = String((e as Error).message || e); }
        reg("whatsapp", z.destino, z.fone, erro);
        if (erro) links.push({ destino: z.destino, fone: z.fone, url: s.signedUrl });   // o CRM oferece abrir o WhatsApp
      }
    }

    // 5. histórico (e marca a contabilidade como avisada quando algum envio a ela deu certo)
    if (envios.length) {
      const { error } = await adm.rpc("bvek_recibo_registrar_envio", { p_id: r.id, p_envios: envios });
      if (error) return json({ ok: envios.some((e) => e.ok), envios, links, aviso: "O envio saiu, mas não ficou registrado: " + error.message });
    }
    return json({ ok: envios.every((e) => e.ok), envios, links });
  } catch (e) {
    return json({ erro: String((e as Error)?.message || e) }, 500);
  }
});
