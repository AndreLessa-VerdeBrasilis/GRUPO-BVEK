// =====================================================================
// CRM Grupo BVEK — função "copia-arquivos" (Supabase Edge Function) · v145
// Cópia de segurança dos arquivos do CRM (propostas, fotos dos diários,
// documentos, contracheques, extratos…) no SharePoint, site Grupo BVEK:
//   00_GESTAO/00.6_BACKUPS/CRM ARQUIVOS (RESTRITO)/<pasta do CRM>/…
//
// Usa os MESMOS segredos da função "sharepoint" (MS_TENANT_ID, MS_CLIENT_ID,
// MS_CLIENT_SECRET, opcionais SP_HOST e SP_SITE). Sem segredo novo.
//
// - Só copia o que é novo ou mudou desde a última cópia.
// - NUNCA apaga nada no SharePoint: arquivo apagado no CRM continua na cópia.
// - A pasta tem contracheques e extratos: antes de copiar, a função deixa o
//   acesso só para os administradores do CRM e confere. Se não conseguir
//   restringir, NÃO copia nada e avisa.
// - Trabalha em partes de até ~70 segundos. O agendamento (domingo, de
//   madrugada, a cada 10 min) chama até acabar.
//
// Pedido: { acao: "copiar" } — Administrador logado ou o agendamento
// (cabeçalho x-cron-token = fin_segredos.token_cron).
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const G = "https://graph.microsoft.com/v1.0";
const PAI = "00_GESTAO/00.6_BACKUPS", PASTA = "CRM ARQUIVOS (RESTRITO)";
const TEMPO = 70_000, MAX_ARQ = 100 * 1024 * 1024;
const cam = (p: string) => p.split("/").map(encodeURIComponent).join("/");
// caracteres que o SharePoint não aceita
const limpo = (p: string) => p.split("/").map((x) => x.replace(/[\\:*?"<>|#%~]/g, "_").replace(/^[ .]+|[ .]+$/g, "_") || "_").join("/");

async function token(): Promise<string> {
  const tenant = Deno.env.get("MS_TENANT_ID"), id = Deno.env.get("MS_CLIENT_ID"), segredo = Deno.env.get("MS_CLIENT_SECRET");
  if (!tenant || !id || !segredo) throw new Error("Falta configurar os segredos do Microsoft 365.");
  const r = await fetch(`https://login.microsoftonline.com/${encodeURIComponent(tenant)}/oauth2/v2.0/token`, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: id, client_secret: segredo, scope: "https://graph.microsoft.com/.default" }),
  });
  const b = await r.json().catch(() => ({}));
  if (!r.ok || !b.access_token) throw new Error("O Microsoft 365 recusou o acesso: " + (b.error_description || b.error || r.status));
  return b.access_token;
}
// deno-lint-ignore no-explicit-any
async function graph(tok: string, url: string, init: RequestInit = {}): Promise<{ s: number; b: any }> {
  const r = await fetch(G + url, { ...init, headers: { Authorization: "Bearer " + tok, ...(init.headers || {}) } });
  return { s: r.status, b: await r.json().catch(() => ({})) };
}
// a pasta ainda está aberta para o resto da equipe?
// deno-lint-ignore no-explicit-any
const aberta = (perms: any[]) => perms.some((p) => {
  const g = p.grantedToV2?.siteGroup?.displayName || p.grantedTo?.user?.displayName || "";
  return p.inheritedFrom || (p.link && p.link.scope !== "users") || /membros|members|visitantes|visitors|todos|everyone/i.test(g);
});
async function pastaRestrita(tok: string, sid: string, admins: string[]): Promise<string> {
  const c = `${PAI}/${PASTA}`;
  let r = await graph(tok, `/sites/${sid}/drive/root:/${cam(c)}?$select=id`);
  if (r.s === 404) {
    r = await graph(tok, `/sites/${sid}/drive/root:/${cam(PAI)}:/children`, { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name: PASTA, folder: {}, "@microsoft.graph.conflictBehavior": "fail" }) });
  }
  if (r.s >= 300 || !r.b.id) throw new Error(`Não consegui abrir a pasta ${c} no SharePoint: ${r.b.error?.message || r.s}`);
  const id = r.b.id, ler = async () => {
    const x = await graph(tok, `/sites/${sid}/drive/items/${id}/permissions?$top=200`);
    if (x.s >= 300) throw new Error("Não consegui conferir quem tem acesso à pasta: " + (x.b.error?.message || x.s));
    return x.b.value || [];
  };
  let perms = await ler();
  if (!perms.length || aberta(perms)) {
    if (!admins.length) throw new Error("Nenhum administrador com e-mail no CRM.");
    const inv = await graph(tok, `/sites/${sid}/drive/items/${id}/invite`, { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ recipients: admins.map((email) => ({ email })), roles: ["read"], requireSignIn: true, sendInvitation: false, retainInheritedPermissions: false }) });
    perms = inv.s < 300 ? await ler() : perms;
    if (inv.s >= 300 || !perms.length || aberta(perms)) {
      throw new Error(`Nada foi copiado: não consegui deixar a pasta "${PASTA}" só para os administradores${inv.s >= 300 ? " (" + (inv.b.error?.message || inv.s) + ")" : ""}. ` +
        `No SharePoint, em ${PAI}, abra a pasta → Gerenciar acesso → Configurações avançadas → Parar de herdar permissões, tire os grupos Membros e Visitantes, e clique em Copiar agora de novo.`);
    }
  }
  return id;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const inicio = Date.now();
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  let autorizado = false;
  try {
    const cron = req.headers.get("x-cron-token") || "";
    if (cron) {
      const { data } = await adm.from("fin_segredos").select("token_cron").eq("id", 1).maybeSingle();
      autorizado = !!data?.token_cron && data.token_cron === cron;
    } else {
      const { data: { user } } = await adm.auth.getUser((req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, ""));
      if (user) {
        const { data: pf } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
        autorizado = !!pf && pf.ativo === true && pf.perfil === "administrador";
      }
    }
    if (!autorizado) return json({ erro: "Só o administrador faz a cópia." }, 403);

    const pend = async (todos = false) => {
      const { data, error } = await adm.rpc("bvek_copia_pendentes", { p_limite: 300, p_todos: todos });
      if (error) throw new Error("Rode a migração v145 no Supabase. " + error.message);
      return (data || []) as { bucket: string; nome: string; tamanho: number; tipo: string | null; alterado_em: string; total: number }[];
    };
    const lista = await pend();
    let copiados = 0, erros = 0, primeiroErro = "";
    if (lista.length) {
      const tok = await token();
      const host = Deno.env.get("SP_HOST") || "andrelessaverdebrasiliscom.sharepoint.com", site = Deno.env.get("SP_SITE") || "/sites/GRUPOBVEK9";
      const st = await graph(tok, `/sites/${host}:${site}?$select=id`);
      if (st.s >= 300) throw new Error("Site do SharePoint não encontrado: " + (st.b.error?.message || st.s));
      const { data: adms } = await adm.from("perfis").select("email").eq("perfil", "administrador").eq("ativo", true);
      const raiz = await pastaRestrita(tok, st.b.id, (adms || []).map((a) => String(a.email || "")).filter((e) => e.includes("@")));
      const fila = [...lista];
      const trabalhar = async () => {
        while (fila.length && Date.now() - inicio < TEMPO) {
          const a = fila.shift()!;
          let erro: string | null = null;
          try {
            if (Number(a.tamanho) > MAX_ARQ) throw new Error("arquivo maior que 100 MB");
            const { data: arq, error } = await adm.storage.from(a.bucket).download(a.nome);
            if (error || !arq) throw new Error("não consegui ler no CRM: " + (error?.message || ""));
            const r = await fetch(`${G}/sites/${st.b.id}/drive/items/${raiz}:/${cam(limpo(a.bucket + "/" + a.nome))}:/content`, {
              method: "PUT", headers: { Authorization: "Bearer " + tok, "Content-Type": a.tipo || "application/octet-stream" }, body: await arq.arrayBuffer() });
            const b = await r.json().catch(() => ({}));
            if (!r.ok) throw new Error("o SharePoint recusou: " + (b.error?.message || r.status));
            if (Number(b.size) !== arq.size && !/\.(docx|xlsx|pptx)$/i.test(a.nome)) throw new Error("o tamanho da cópia não bate");
          } catch (e) { erro = String((e as Error).message || e).slice(0, 300); }
          const { error: eg } = await adm.from("copia_arquivos").upsert({ bucket: a.bucket, nome: a.nome, tamanho: a.tamanho,
            ...(erro ? { erro, tentado_em: new Date().toISOString() } : { alterado_em: a.alterado_em, copiado_em: new Date().toISOString(), tentado_em: new Date().toISOString(), erro: null }) }, { onConflict: "bucket,nome" });
          if (eg) throw new Error("não consegui anotar a cópia: " + eg.message);
          if (erro) { erros++; primeiroErro ||= `${a.bucket}/${a.nome}: ${erro}`; } else copiados++;
        }
      };
      await Promise.all([trabalhar(), trabalhar(), trabalhar()]);
    }
    const resto = lista.length ? await pend() : [], sobrou = await pend(true);
    const faltam = resto.length ? Number(resto[0].total) : 0;
    const agora = new Date().toISOString();
    await adm.from("copia_config").update({ ultima_em: agora, ...(erros ? { ultimo_erro: primeiroErro } : {}), ...(sobrou.length ? {} : { completa_em: agora, ultimo_erro: null }) }).eq("id", 1);
    return json({ ok: true, copiados, erros, faltam, erro_exemplo: primeiroErro || null });
  } catch (e) {
    const msg = String((e as Error)?.message || e);
    if (autorizado) await adm.from("copia_config").update({ ultima_em: new Date().toISOString(), ultimo_erro: msg.slice(0, 800) }).eq("id", 1);
    return json({ erro: msg }, 500);
  }
});
