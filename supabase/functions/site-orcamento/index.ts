// =====================================================================
// CRM Grupo BVEK — função "site-orcamento" (Supabase Edge Function), v140
//
// Recebe o formulário de orçamento dos sites das marcas (sem login),
// grava em public.site_orcamentos e manda um e-mail para o comercial da
// marca pelo Microsoft 365, com resposta direta para o e-mail do visitante.
//
// Usa os MESMOS segredos das outras funções de e-mail:
//   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET, MS_REMETENTE
// Sai da caixa compartilhada site@bvek.com.br (ou SITE_ORCAMENTO_REMETENTE). Se o
// Microsoft 365 recusar essa caixa, o aviso sai pela MS_REMETENTE, para não perder pedido.
// Opcional: SITE_ORCAMENTO_COPIA (e-mail que recebe cópia de todos os pedidos;
// se não existir, vai cópia para comercial@bvek.com.br).
//
// Publicar SEM verificação de JWT (o visitante do site não faz login).
// Proteções: só aceita os domínios das marcas, campo-isca contra robôs,
// limite de 200 pedidos por marca por dia, tamanho máximo de cada campo.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const MARCAS: Record<string, { nome: string; email: string; cor: string }> = {
  engekat: { nome: "Engekat Construções", email: "comercial@engekat.com.br", cor: "#24425A" },
  verdebrasilis: { nome: "Verde Brasilis", email: "comercial@verdebrasilis.com.br", cor: "#004506" },
  brasilimp: { nome: "BrasiLimp", email: "comercial@brasilimp.com.br", cor: "#1B5FAD" },
  katseguros: { nome: "Kat Seguros", email: "comercial@katseguros.com.br", cor: "#0C4982" },
  bvek: { nome: "Grupo BVEK", email: "comercial@bvek.com.br", cor: "#0C4982" },
};

// sites que podem mandar pedidos (com e sem www) + prévias da Vercel do grupo
const ORIGENS = /^https:\/\/((www\.)?(engekat|verdebrasilis|brasilimp|katseguros|bvek)\.com\.br|[a-z0-9-]+\.vercel\.app)$/i;

const EMAIL_OK = /^[^\s@;,<>]+@[^\s@;,<>]+\.[^\s@;,<>]+$/;
const LIMITE_DIA = 200;

function cors(origem: string | null) {
  return {
    "Access-Control-Allow-Origin": origem && ORIGENS.test(origem) ? origem : "https://www.bvek.com.br",
    "Access-Control-Allow-Headers": "content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}
const esc = (t: string) => t.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
const corta = (v: unknown, n: number) => (typeof v === "string" ? v.trim().slice(0, n) : "") || null;

Deno.serve(async (req) => {
  const origem = req.headers.get("Origin");
  const H = cors(origem);
  const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...H, "Content-Type": "application/json" } });
  if (req.method === "OPTIONS") return new Response("ok", { headers: H });
  if (req.method !== "POST") return json({ ok: false, erro: "Use POST." }, 405);
  if (origem && !ORIGENS.test(origem)) return json({ ok: false, erro: "Origem não permitida." }, 403);

  // deno-lint-ignore no-explicit-any
  let corpo: any;
  try { corpo = await req.json(); } catch { return json({ ok: false, erro: "Pedido inválido." }, 400); }

  const marca = String(corpo?.marca || "").toLowerCase();
  const m = MARCAS[marca];
  if (!m) return json({ ok: false, erro: "Marca desconhecida." }, 400);
  const c = corpo?.campos || {};
  if (c.site_url) return json({ ok: true }); // campo-isca preenchido: robô, finge que deu certo

  const reg = {
    marca,
    nome: corta(c.nome, 160),
    cargo: corta(c.cargo, 120),
    empresa: corta(c.empresa, 200),
    email: corta(c.email, 200),
    telefone: corta(c.telefone, 60),
    servico: corta(c.servico, 200),
    local: corta(c.local ?? c.cidade, 200),
    mensagem: corta(c.mensagem, 6000),
    pagina: corta(corpo?.pagina, 300),
    origem: corta(corpo?.origem, 500),
    utm: typeof corpo?.utm === "object" && corpo.utm ? corpo.utm : {},
  };
  if (!reg.nome && !reg.empresa) return json({ ok: false, erro: "Informe o nome ou a empresa." }, 400);
  if (!reg.email && !reg.telefone) return json({ ok: false, erro: "Informe um e-mail ou telefone." }, 400);
  if (reg.email && !EMAIL_OK.test(reg.email)) return json({ ok: false, erro: "E-mail inválido." }, 400);

  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  // limite diário por marca
  const desde = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
  const { count } = await adm.from("site_orcamentos").select("id", { count: "exact", head: true })
    .eq("marca", marca).gte("criado_em", desde);
  if ((count ?? 0) >= LIMITE_DIA) return json({ ok: false, erro: "Muitos pedidos hoje. Ligue (21) 3040-3700." }, 429);

  const { data: novo, error: erroGravar } = await adm.from("site_orcamentos").insert(reg).select("id").single();
  if (erroGravar) return json({ ok: false, erro: "Não foi possível registrar o pedido." }, 500);

  // e-mail para o comercial da marca
  let enviado = false, erroEmail: string | null = null;
  try {
    const tenant = Deno.env.get("MS_TENANT_ID"), clientId = Deno.env.get("MS_CLIENT_ID");
    const segredo = Deno.env.get("MS_CLIENT_SECRET"), remetente = Deno.env.get("MS_REMETENTE");
    if (!tenant || !clientId || !segredo || !remetente) throw new Error("segredos do Microsoft 365 não configurados");
    const copia = Deno.env.get("SITE_ORCAMENTO_COPIA") || "comercial@bvek.com.br";
    const token = await tokenM365(tenant, clientId, segredo);
    const linhas: [string, string | null][] = [
      ["Empresa", reg.empresa], ["Nome", reg.nome], ["Cargo", reg.cargo], ["E-mail", reg.email],
      ["Telefone", reg.telefone], ["Serviço", reg.servico], ["Local", reg.local], ["Página", reg.pagina],
      ["Veio de", reg.origem], ["Campanha", Object.keys(reg.utm).length ? JSON.stringify(reg.utm) : null],
    ];
    const html = `<div style="font-family:Calibri,Arial,sans-serif;font-size:15px;color:#222;max-width:640px">
  <div style="border-bottom:3px solid ${m.cor};padding-bottom:8px;margin-bottom:16px">
    <div style="font-size:12px;letter-spacing:.12em;color:${m.cor};font-weight:700">${esc(m.nome.toUpperCase())} · PEDIDO DE ORÇAMENTO PELO SITE</div>
    <div style="font-size:20px;font-weight:700;color:#222;margin-top:4px">${esc(reg.empresa || reg.nome || "Novo pedido")}</div>
  </div>
  <table style="border-collapse:collapse;font-size:14px">${linhas.filter(([, v]) => v).map(([k, v]) =>
      `<tr><td style="padding:4px 14px 4px 0;color:#777;vertical-align:top">${k}</td><td style="padding:4px 0">${esc(String(v))}</td></tr>`).join("")}</table>
  ${reg.mensagem ? `<div style="margin-top:16px;padding:14px;background:#f5f6f4;line-height:1.5">${esc(reg.mensagem).replace(/\n/g, "<br>")}</div>` : ""}
  <p style="margin-top:20px;font-size:12px;color:#777">Responda este e-mail para falar direto com o cliente. O pedido também está no CRM: Funil de Propostas, em Pedidos do site.</p></div>`;
    const msg: Record<string, unknown> = {
      subject: `Orçamento pelo site ${m.nome} — ${reg.empresa || reg.nome}`,
      body: { contentType: "HTML", content: html },
      toRecipients: [{ emailAddress: { address: m.email } }],
    };
    if (copia && copia.toLowerCase() !== m.email) msg.ccRecipients = [{ emailAddress: { address: copia } }];
    if (reg.email) msg.replyTo = [{ emailAddress: { address: reg.email, name: reg.nome || reg.email } }];
    const enviar = (caixa: string) => fetch(`https://graph.microsoft.com/v1.0/users/${encodeURIComponent(caixa)}/sendMail`, {
      method: "POST",
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: JSON.stringify({ message: msg, saveToSentItems: true }),
    });
    const caixaSite = Deno.env.get("SITE_ORCAMENTO_REMETENTE") || "site@bvek.com.br";
    let rs = await enviar(caixaSite);
    if (rs.status !== 202 && caixaSite.toLowerCase() !== remetente.toLowerCase()) {
      console.error(`Caixa ${caixaSite} recusada (${rs.status}): ` + (await rs.text()).slice(0, 200));
      rs = await enviar(remetente);
    }
    if (rs.status !== 202) throw new Error("Microsoft 365 respondeu " + rs.status + ": " + (await rs.text()).slice(0, 200));
    enviado = true;
  } catch (e) {
    erroEmail = String((e as Error).message || e).slice(0, 500);
  }
  await adm.from("site_orcamentos").update({ email_enviado: enviado, erro_email: erroEmail }).eq("id", novo.id);

  // o pedido está gravado mesmo se o e-mail falhar
  return json({ ok: true, id: novo.id });
});

async function tokenM365(tenant: string, clientId: string, segredo: string): Promise<string> {
  const rt = await fetch(`https://login.microsoftonline.com/${encodeURIComponent(tenant)}/oauth2/v2.0/token`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: clientId, client_secret: segredo, scope: "https://graph.microsoft.com/.default" }),
  });
  const tok = await rt.json().catch(() => ({}));
  if (!rt.ok || !tok.access_token) throw new Error("O Microsoft 365 recusou o aplicativo: " + (tok.error_description || tok.error || rt.status));
  return tok.access_token;
}
