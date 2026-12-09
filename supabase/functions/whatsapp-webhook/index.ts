// =====================================================================
// CRM Grupo BVEK — função "whatsapp-webhook" (Supabase Edge Function) — v90 / v114
// Recebe as mensagens que chegam no número do WhatsApp da empresa (API
// oficial da Meta) e grava na tabela whatsapp_mensagens. Fotos, áudios e
// documentos vão para a pasta privada "whatsapp". Os administradores recebem
// um aviso no celular/computador (mesmo esquema da função "push").
//
// IMPORTANTE: publicar com a verificação de JWT DESLIGADA (a Meta não manda
// login): supabase functions deploy whatsapp-webhook --no-verify-jwt
// (ou, no painel: Edge Functions → whatsapp-webhook → desligar "Enforce JWT verification").
// Os pedidos do CRM continuam exigindo login — a função confere sozinha.
//
// Chamadas:
//   GET  ?hub.mode=subscribe&hub.verify_token=…&hub.challenge=…  → verificação da Meta
//   POST com cabeçalho X-Hub-Signature-256                        → aviso da Meta (mensagens)
//   POST do CRM (login de Administrador), JSON:
//     { acao: "responder", fone: "5521…", texto: "…" }  → responde (só até 24h depois da última mensagem da pessoa)
//     { acao: "ligar" }                                  → confere/inscreve o app na conta do WhatsApp (WABA)
//
// Token e número: os mesmos de Cronograma → WhatsApp (whatsapp_convocacao_config);
// se faltar, usa os de Financeiro → WhatsApp (whatsapp_config).
//
// v114: foto/PDF que virou pré-lançamento no Financeiro já é lida pela IA
// (função ler-documento) logo que chega; se quem mandou é o dono do cartão,
// a compra vai direto para Saídas e cartões como justificada.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const GRAPH = "https://graph.facebook.com/v24.0";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

const digitos = (t: unknown) => String(t || "").replace(/\D/g, "");
// chave para comparar celulares: DDD + últimos 8 dígitos (ignora 55 e o 9 a mais)
function chaveFone(t: unknown): string {
  let d = digitos(t);
  if ((d.length === 12 || d.length === 13) && d.startsWith("55")) d = d.slice(2);
  if (d.length < 10) return "";
  return d.slice(0, 2) + d.slice(-8);
}
const EXT: Record<string, string> = {
  "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "audio/ogg": "ogg", "audio/mpeg": "mp3",
  "audio/mp4": "m4a", "audio/aac": "aac", "video/mp4": "mp4", "video/3gpp": "3gp", "application/pdf": "pdf",
};

async function hmacHex(segredo: string, corpo: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(segredo), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const s = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(corpo));
  return [...new Uint8Array(s)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// deno-lint-ignore no-explicit-any
async function credenciais(adm: any) {
  const [a, b] = await Promise.all([
    adm.from("whatsapp_convocacao_config").select("*").eq("id", 1).maybeSingle(),
    adm.from("whatsapp_config").select("provedor,meta_token,meta_phone_id").eq("id", 1).maybeSingle(),
  ]);
  const c: Linha = a.data || {}, f: Linha = b.data || {};
  return {
    token: String(c.meta_token || "").trim() || String(f.meta_token || "").trim(),
    phoneId: String(c.meta_phone_id || "").trim() || String(f.meta_phone_id || "").trim(),
    waba: String(c.meta_waba_id || "").trim(),
  };
}

// texto legível de cada tipo de mensagem
function lerMensagem(m: Linha) {
  const t = String(m.type || "");
  let texto = "", midia: Linha | null = null;
  switch (t) {
    case "text": texto = m.text?.body || ""; break;
    case "button": texto = m.button?.text || m.button?.payload || ""; break;
    case "interactive": {
      const i = m.interactive || {};
      texto = i.button_reply?.title || i.list_reply?.title || (i.nfm_reply ? "Formulário respondido: " + (i.nfm_reply.response_json || "") : "");
      if (i.list_reply?.description) texto += " — " + i.list_reply.description;
      break;
    }
    case "image": case "video": case "audio": case "document": case "sticker":
      midia = m[t] || null;
      texto = midia?.caption || "";
      break;
    case "location": {
      const l = m.location || {};
      texto = `Localização: ${[l.name, l.address].filter(Boolean).join(" — ")}${l.name || l.address ? " · " : ""}https://maps.google.com/?q=${l.latitude},${l.longitude}`;
      break;
    }
    case "contacts":
      texto = "Contato compartilhado: " + (m.contacts || []).map((c: Linha) =>
        [c.name?.formatted_name, ...(c.phones || []).map((p: Linha) => p.phone)].filter(Boolean).join(" ")).join("; ");
      break;
    case "reaction": texto = m.reaction?.emoji ? "Reagiu com " + m.reaction.emoji : "Tirou a reação"; break;
    default:
      texto = `(tipo de mensagem que o CRM não mostra: ${t || "desconhecido"})`;
      if (m.errors?.[0]?.message) texto += " — " + m.errors[0].message;
  }
  return { tipo: t, texto, midia, contexto: m.context?.id || m.reaction?.message_id || null };
}

// baixa a mídia da Meta e guarda na pasta "whatsapp"
// deno-lint-ignore no-explicit-any
async function guardarMidia(adm: any, token: string, wamid: string, midia: Linha) {
  if (!token || !midia?.id) return null;
  try {
    const r1 = await fetch(`${GRAPH}/${midia.id}`, { headers: { Authorization: `Bearer ${token}` } });
    if (!r1.ok) { console.error("midia info", await r1.text()); return null; }
    const info = await r1.json();
    const r2 = await fetch(info.url, { headers: { Authorization: `Bearer ${token}` } });
    if (!r2.ok) { console.error("midia download", r2.status); return null; }
    const bytes = new Uint8Array(await r2.arrayBuffer());
    if (bytes.length > 25 * 1024 * 1024) return null;
    const mime = String(midia.mime_type || info.mime_type || "application/octet-stream").split(";")[0].trim();
    const extNome = String(midia.filename || "").match(/\.([A-Za-z0-9]{1,6})$/)?.[1];
    const ext = (extNome || EXT[mime] || mime.split("/")[1] || "bin").toLowerCase();
    const caminho = `${new Date().toISOString().slice(0, 7)}/${wamid.replace(/[^A-Za-z0-9_-]/g, "_")}.${ext}`;
    const { error } = await adm.storage.from("whatsapp").upload(caminho, bytes, { contentType: mime, upsert: true });
    if (error) { console.error("upload", error.message); return null; }
    return caminho;
  } catch (e) { console.error("midia", e); return null; }
}

// aviso no celular/computador dos administradores (mesmas chaves da função "push")
// deno-lint-ignore no-explicit-any
async function avisarAdmins(adm: any, linhas: Linha[]) {
  try {
    const { data: cfg } = await adm.from("push_config").select("publica,privada").eq("id", 1).maybeSingle();
    if (!cfg?.publica || !cfg?.privada) return;
    webpush.setVapidDetails("mailto:andre.lessa@verdebrasilis.com.br", cfg.publica, cfg.privada);
    const { data: adms } = await adm.from("perfis").select("id").eq("perfil", "administrador").eq("ativo", true);
    const ids = (adms || []).map((p: Linha) => p.id);
    if (!ids.length) return;
    const { data: subs } = await adm.from("push_inscricoes").select("endpoint,p256dh,auth").in("user_id", ids);
    if (!subs?.length) return;
    const ult = linhas[linhas.length - 1];
    const quem = ult.nome_mostrar || ult.nome || ult.fone;
    const corpo = linhas.length > 1
      ? `${linhas.length} mensagens novas. Última de ${quem}: ${String(ult.texto || "[arquivo]").slice(0, 90)}`
      : `${quem}: ${String(ult.texto || "[" + (ult.tipo || "arquivo") + "]").slice(0, 120)}`;
    for (const s of subs) {
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          JSON.stringify({ titulo: "WhatsApp da empresa", corpo, url: "/", tag: "whatsapp" }), { TTL: 6 * 3600 });
      } catch (e: unknown) {
        const st = (e as Linha)?.statusCode;
        if (st === 404 || st === 410) await adm.from("push_inscricoes").delete().eq("endpoint", s.endpoint);
      }
    }
  } catch (e) { console.error("aviso", e); }
}

// ------------------------------------------------------------------ aviso da Meta
// deno-lint-ignore no-explicit-any
async function receberDaMeta(adm: any, req: Request) {
  const bruto = await req.text();
  const { data: wcfg } = await adm.from("whatsapp_webhook_config").select("*").eq("id", 1).maybeSingle();
  const segredo = String(wcfg?.app_secret || "").trim();
  if (segredo) {
    const assin = (req.headers.get("x-hub-signature-256") || "").replace(/^sha256=/, "");
    if (assin !== await hmacHex(segredo, bruto)) { console.error("assinatura inválida"); return new Response("assinatura inválida", { status: 401 }); }
  }
  await adm.from("whatsapp_webhook_config").update({ ultimo_aviso: new Date().toISOString() }).eq("id", 1);

  let corpo: Linha = {};
  try { corpo = JSON.parse(bruto); } catch (_) { return new Response("ok"); }
  if (corpo.object !== "whatsapp_business_account") return new Response("ok");

  // junta as mensagens do aviso
  const novas: Linha[] = [];
  for (const en of corpo.entry || []) for (const ch of en.changes || []) {
    if (ch.field !== "messages") continue;
    const v = ch.value || {};
    const nomes = new Map<string, string>((v.contacts || []).map((c: Linha) => [String(c.wa_id), c.profile?.name || ""]));
    for (const m of v.messages || []) novas.push({ m, phoneId: v.metadata?.phone_number_id || null, nome: nomes.get(String(m.from)) || null });
  }
  if (!novas.length) return new Response("ok");

  // a Meta reenvia quando demora: não grava (nem baixa) duas vezes
  const { data: ja } = await adm.from("whatsapp_mensagens").select("wamid").in("wamid", novas.map((n) => String(n.m.id)));
  const jaTem = new Set((ja || []).map((x: Linha) => x.wamid));
  const pendentes = novas.filter((n) => !jaTem.has(String(n.m.id)));
  if (!pendentes.length) return new Response("ok");

  // quem é: funcionário (celular da ficha) ou contato de cliente (telefone)
  const [rf, rc] = await Promise.all([
    adm.from("funcionarios").select("id,nome,celular,ativo"),
    adm.from("contatos").select("id,nome,telefone"),
  ]);
  const funcs = new Map<string, Linha>(), conts = new Map<string, Linha>();
  for (const f of rf.data || []) { const k = chaveFone(f.celular); if (k && (!funcs.has(k) || f.ativo)) funcs.set(k, f); }
  for (const c of rc.data || []) { const k = chaveFone(c.telefone); if (k && !conts.has(k)) conts.set(k, c); }

  const { token } = await credenciais(adm);
  const linhas: Linha[] = [];
  for (const n of pendentes) {
    const m = n.m, lido = lerMensagem(m), k = chaveFone(m.from);
    const f = funcs.get(k), c = f ? null : conts.get(k);
    const arquivo = lido.midia ? await guardarMidia(adm, token, String(m.id), lido.midia) : null;
    linhas.push({
      wamid: String(m.id), direcao: "recebida", phone_number_id: n.phoneId, fone: digitos(m.from), nome: n.nome,
      funcionario_id: f?.id || null, contato_id: c?.id || null, tipo: lido.tipo, texto: lido.texto || null,
      midia_mime: lido.midia?.mime_type || null, midia_nome: lido.midia?.filename || null, arquivo,
      contexto_wamid: lido.contexto, data: m.timestamp ? new Date(Number(m.timestamp) * 1000).toISOString() : new Date().toISOString(),
      bruto: m, nome_mostrar: f?.nome || c?.nome || null,
    });
  }
  const { error } = await adm.from("whatsapp_mensagens").upsert(linhas.map(({ nome_mostrar: _, ...l }) => l), { onConflict: "wamid", ignoreDuplicates: true });
  if (error) { console.error("gravar", error.message); return new Response("erro", { status: 500 }); } // a Meta tenta de novo
  if (wcfg?.notificar !== false) await avisarAdmins(adm, linhas.filter((l) => l.tipo !== "reaction").length ? linhas.filter((l) => l.tipo !== "reaction") : linhas);
  // v114: leitura dos pré-lançamentos em segundo plano (a Meta não espera)
  // v119: também quando chega só o texto (a foto sem legenda veio antes)
  const comArquivo = linhas.filter((l) => (l.arquivo && ["image", "document"].includes(l.tipo)) || l.tipo === "text").map((l) => l.wamid);
  if (comArquivo.length) {
    const tarefa = lerPrelancamentos(adm, comArquivo, [...new Set(linhas.map((l) => l.fone))]).catch((e) => console.error("pré-lançamento", e));
    // deno-lint-ignore no-explicit-any
    const rt = (globalThis as any).EdgeRuntime;
    if (rt?.waitUntil) rt.waitUntil(tarefa); else await tarefa;
  }
  return new Response("ok");
}

// v114: manda para a IA os pré-lançamentos criados por estas mensagens
// deno-lint-ignore no-explicit-any
async function lerPrelancamentos(adm: any, wamids: string[], fones: string[] = []) {
  const { data: ms } = await adm.from("whatsapp_mensagens").select("id").in("wamid", wamids);
  const ids = (ms || []).map((m: Linha) => m.id);
  if (!ids.length) return;
  const { data: p1 } = await adm.from("fin_prelancamentos").select("id").in("whatsapp_id", ids).eq("situacao", "pendente").is("ia", null);
  // v119: foto sem legenda + texto em mensagem separada — o pré-lançamento nasce com o texto
  // e aponta para a foto; pega os da mesma pessoa criados nos últimos 5 minutos ainda sem leitura
  const { data: p2 } = fones.length
    ? await adm.from("fin_prelancamentos").select("id").in("fone", fones).eq("origem", "whatsapp").eq("situacao", "pendente")
        .is("ia", null).is("ia_erro", null).gte("criado_em", new Date(Date.now() - 5 * 60 * 1000).toISOString())
    : { data: [] };
  const pres = [...new Map([...(p1 || []), ...(p2 || [])].map((x: Linha) => [x.id, x])).values()];
  const chave = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  for (const pr of pres || []) {
    const r = await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/ler-documento`, {
      method: "POST",
      headers: { Authorization: `Bearer ${chave}`, apikey: chave, "Content-Type": "application/json" },
      body: JSON.stringify({ pre_id: pr.id }),
    });
    if (!r.ok) console.error("ler-documento", r.status, await r.text().catch(() => ""));
  }
}

// ------------------------------------------------------------------ principal
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    // 1. verificação da Meta (ao cadastrar a URL do webhook)
    if (req.method === "GET") {
      const u = new URL(req.url);
      const { data: wcfg } = await adm.from("whatsapp_webhook_config").select("verify_token").eq("id", 1).maybeSingle();
      if (u.searchParams.get("hub.mode") === "subscribe" && wcfg?.verify_token && u.searchParams.get("hub.verify_token") === wcfg.verify_token)
        return new Response(u.searchParams.get("hub.challenge") || "", { status: 200, headers: { "Content-Type": "text/plain" } });
      return new Response("código de verificação não confere", { status: 403 });
    }
    // 2. aviso da Meta (sempre vem assinado)
    if (req.headers.get("x-hub-signature-256")) return await receberDaMeta(adm, req);

    // 3. pedidos do CRM (só Administrador)
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
    if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo no CRM." }, 401);
    const { data: perfil } = await adm.from("perfis").select("perfil,ativo,nome,email").eq("id", user.id).maybeSingle();
    if (!perfil || !perfil.ativo || perfil.perfil !== "administrador") return json({ erro: "Só o Administrador usa as mensagens do WhatsApp." }, 403);
    const p = await req.json().catch(() => ({}));
    const cred = await credenciais(adm);
    if (!cred.token) return json({ erro: "Falta o token da Meta em Cronograma → WhatsApp." }, 400);

    if (p.acao === "responder") {
      const fone = digitos(p.fone), texto = String(p.texto || "").trim();
      if (!fone || !texto) return json({ erro: "Escreva a resposta." }, 400);
      if (texto.length > 4000) return json({ erro: "Texto muito longo (máximo 4.000 caracteres)." }, 400);
      const { data: ult } = await adm.from("whatsapp_mensagens").select("data,phone_number_id")
        .eq("fone", fone).eq("direcao", "recebida").order("data", { ascending: false }).limit(1).maybeSingle();
      if (!ult) return json({ erro: "Essa pessoa ainda não mandou mensagem para o número da empresa." }, 400);
      if (Date.now() - new Date(ult.data).getTime() > 24 * 3600 * 1000)
        return json({ erro: "Já passaram 24 horas desde a última mensagem dessa pessoa. Nesse caso a Meta só aceita mensagem com modelo aprovado (como a convocação). Fale com ela por outro meio ou espere ela escrever de novo." }, 400);
      const phoneId = ult.phone_number_id || cred.phoneId;
      const r = await fetch(`${GRAPH}/${phoneId}/messages`, {
        method: "POST", headers: { Authorization: `Bearer ${cred.token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ messaging_product: "whatsapp", recipient_type: "individual", to: fone, type: "text", text: { preview_url: true, body: texto } }),
      });
      const j = await r.json().catch(() => ({}));
      if (!r.ok) return json({ erro: "A Meta recusou: " + (j?.error?.error_data?.details || j?.error?.message || r.status) }, 400);
      const { data: ant } = await adm.from("whatsapp_mensagens").select("nome,funcionario_id,contato_id").eq("fone", fone).order("data", { ascending: false }).limit(1).maybeSingle();
      const agora = new Date().toISOString();
      await adm.from("whatsapp_mensagens").insert({
        wamid: j?.messages?.[0]?.id || null, direcao: "enviada", phone_number_id: phoneId, fone, nome: ant?.nome || null,
        funcionario_id: ant?.funcionario_id || null, contato_id: ant?.contato_id || null, tipo: "text", texto, data: agora,
        lida_em: agora, enviada_por: perfil.nome || perfil.email || user.email || "",
      });
      return json({ ok: true });
    }

    if (p.acao === "ligar") {
      if (!cred.waba) return json({ erro: "Preencha o ID da conta do WhatsApp (WABA) em Cronograma → WhatsApp e salve." }, 400);
      const h = { Authorization: `Bearer ${cred.token}` };
      const r1 = await fetch(`${GRAPH}/${cred.waba}/subscribed_apps`, { headers: h });
      const j1 = await r1.json().catch(() => ({}));
      if (!r1.ok) return json({ erro: "A Meta recusou a consulta: " + (j1?.error?.message || r1.status) }, 400);
      if ((j1.data || []).length) return json({ ok: true, ja_estava: true, apps: (j1.data || []).map((a: Linha) => a.whatsapp_business_api_data?.name || a.name || a.id) });
      const r2 = await fetch(`${GRAPH}/${cred.waba}/subscribed_apps`, { method: "POST", headers: h });
      const j2 = await r2.json().catch(() => ({}));
      if (!r2.ok || !j2.success) return json({ erro: "A Meta não deixou ligar: " + (j2?.error?.message || r2.status) }, 400);
      return json({ ok: true, ligado_agora: true });
    }
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    console.error(e);
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
