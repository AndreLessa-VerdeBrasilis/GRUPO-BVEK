// =====================================================================
// CRM Grupo BVEK — função "relatorios-drive" (Supabase Edge Function) — v98
// Recebe os relatórios que os clientes põem numa pasta compartilhada do
// Google Drive (ex.: SESC FAZENDINHA → fazendinha.grupobvek@gmail.com).
//
// Quem chama:
//   1. O script do Google (Apps Script) instalado na conta Gmail que recebe a
//      pasta. Ele manda o cabeçalho  x-bvek-token  com o código secreto da
//      integração (tabela relatorios_integracoes, campo token). Pedidos:
//        POST JSON { acao: "pendentes", ids: ["id do Drive", …] }
//             → quais arquivos ainda não chegaram ao CRM (marca o "último contato")
//        POST JSON { acao: "erro", texto: "…" }  → registra um erro do script
//        POST com o ARQUIVO no corpo + cabeçalho  x-arquivo  (JSON codificado
//             com encodeURIComponent: { id, nome, mime, tamanho, link, pasta, criado })
//             → copia para a pasta do contrato no SharePoint, grava em
//               relatorios_cliente e avisa os administradores.
//   2. O CRM (login de Administrador):
//        POST JSON { acao: "verificar_pasta", integracao_id }
//             → mostra em que pasta do SharePoint os relatórios vão cair.
//
// Publicação normal (com verificação de JWT ligada): o script manda a chave
// pública (anon) do Supabase, a mesma que já está no index.html.
// Segredos usados (já existem, são os do SharePoint/e-mail):
//   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET; opcionais SP_HOST, SP_SITE_EK/VB/BL.
// O CRM nunca apaga nada no SharePoint nem no Drive.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-bvek-token, x-arquivo",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

const MAX_BYTES = 50 * 1024 * 1024;
const G = "https://graph.microsoft.com/v1.0";

// ------------------------------------------------------------------ Microsoft 365 (mesmo esquema da função "sharepoint")
let cacheToken: { v: string; ate: number } | null = null;
async function tokenM365(): Promise<string> {
  if (cacheToken && cacheToken.ate > Date.now()) return cacheToken.v;
  const tenant = Deno.env.get("MS_TENANT_ID"), clientId = Deno.env.get("MS_CLIENT_ID"), segredo = Deno.env.get("MS_CLIENT_SECRET");
  if (!tenant || !clientId || !segredo) throw new Error("Falta configurar os segredos do Microsoft 365 (MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET).");
  const r = await fetch(`https://login.microsoftonline.com/${encodeURIComponent(tenant)}/oauth2/v2.0/token`, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: clientId, client_secret: segredo, scope: "https://graph.microsoft.com/.default" }),
  });
  const b = await r.json();
  if (!r.ok || !b.access_token) throw new Error("Microsoft 365 recusou o acesso: " + (b.error_description || b.error || r.status));
  cacheToken = { v: b.access_token, ate: Date.now() + 50 * 60 * 1000 };
  return b.access_token;
}
async function gget(tok: string, url: string): Promise<Linha | null> {
  const r = await fetch(url, { headers: { Authorization: "Bearer " + tok } });
  if (r.status === 404) return null;
  const b = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(b.error?.message || "SharePoint respondeu " + r.status);
  return b;
}
const SITES_EMP: Record<string, { nome: string; pasta: string; env: string }> = {
  EK: { nome: "Engekat", pasta: "10.2_PROJETOS", env: "SP_SITE_EK" },
  VB: { nome: "Verde Brasilis", pasta: "20.2_PROJETOS", env: "SP_SITE_VB" },
  BL: { nome: "BrasiLimp", pasta: "30.2_PROJETOS", env: "SP_SITE_BL" },
};
const chave = (s: string) => String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toUpperCase().replace(/[^A-Z0-9]/g, "");
const SEL = "$select=id,name,webUrl,folder,parentReference";
async function filhosId(tok: string, sid: string, id: string | null): Promise<Linha[]> {
  let url: string | null = `${G}/sites/${sid}/drive/${id ? "items/" + encodeURIComponent(id) : "root"}/children?$top=200&${SEL}`;
  const out: Linha[] = [];
  while (url) { const b = await gget(tok, url); if (!b) return out; out.push(...(b.value || [])); url = b["@odata.nextLink"] || null; }
  return out;
}
const casaCodigo = (nome: string, cod: string) => {
  const n = String(nome || "").toUpperCase().trim(), c = cod.toUpperCase();
  return n === c || (n.startsWith(c) && /[\s_\-.]/.test(n.charAt(c.length)));
};
async function siteEmpresa(tok: string, sigla: string): Promise<{ id: string; url: string }> {
  const cfg = SITES_EMP[sigla];
  if (!cfg) throw new Error("Empresa sem site de contratos no SharePoint: " + sigla);
  const host = Deno.env.get("SP_HOST") || "andrelessaverdebrasiliscom.sharepoint.com";
  const fixo = Deno.env.get(cfg.env);
  const vistos: Linha[] = [];
  let achado: Linha | null = null;
  // v98.3: 1º o endereço do segredo; 2º o endereço com o nome junto (ex.: /sites/Verdebrasilis); 3º a busca
  for (const cam of [fixo, "/sites/" + cfg.nome.replace(/\s+/g, "")].filter(Boolean)) {
    achado = await gget(tok, `${G}/sites/${host}:${cam}?$select=id,webUrl,displayName`).catch(() => null);
    if (achado) break;
  }
  if (!achado) {
    // v98.2: o site pode ter o nome junto ("Verdebrasilis") ou separado ("Verde Brasilis"):
    // procura pelas duas formas, pela sigla e, por último, na lista de todos os sites
    const k = chave(cfg.nome);
    const casa = (x: Linha) => [x.displayName, x.name, String(x.webUrl || "").split("/").pop()].some((v) => chave(v) === k);
    const parecido = (x: Linha) => [x.displayName, x.name, String(x.webUrl || "").split("/").pop()].some((v) => chave(v).includes(k));
    for (const termo of [cfg.nome, cfg.nome.replace(/\s+/g, ""), sigla, "*"]) {
      const b = await gget(tok, `${G}/sites?search=${encodeURIComponent(termo)}&$select=id,webUrl,displayName,name&$top=200`).catch(() => null);
      const l: Linha[] = (b && b.value) || [];
      vistos.push(...l);
      achado = l.find(casa) || null;
      if (achado) break;
    }
    if (!achado) achado = vistos.find(parecido) || null;
  }
  const lista = [...new Set(vistos.map((x) => x.displayName || x.name).filter(Boolean))].slice(0, 15).join(", ");
  if (!achado) throw new Error(`Não achei o site ${cfg.nome} no SharePoint${lista ? " (sites encontrados: " + lista + ")" : " (o aplicativo não enxergou nenhum site — confira a permissão Sites.ReadWrite.All)"} (segredo ${cfg.env}).`);
  return { id: achado.id, url: achado.webUrl };
}
async function pastaProjetos(tok: string, sid: string, sigla: string): Promise<Linha | null> {
  const alvo = SITES_EMP[sigla].pasta, grupo = alvo.split(".")[0];
  const fila: { id: string | null; n: number }[] = [{ id: null, n: 0 }];
  while (fila.length) {
    const { id, n } = fila.shift()!;
    for (const it of await filhosId(tok, sid, id)) {
      if (!it.folder) continue;
      const nome = String(it.name).toUpperCase();
      if (nome.startsWith(alvo)) return it;
      if (n < 2 && nome.startsWith(grupo)) fila.push({ id: it.id, n: n + 1 });
    }
  }
  const b = await gget(tok, `${G}/sites/${sid}/drive/root/search(q='${encodeURIComponent(alvo)}')?$top=50&${SEL}`);
  return ((b && b.value) || []).find((x: Linha) => x.folder && String(x.name).toUpperCase().startsWith(alvo)) || null;
}
const nomeLimpo = (n: string) => String(n || "").replace(/[\\/:*?"<>|#%\u0000-\u001f]/g, " ").replace(/\s+/g, " ").trim().replace(/^[.\s]+|[.\s]+$/g, "").slice(0, 150);

// pasta de destino: contrato (X0.2_PROJETOS/C###-NNNN …) + subpasta (criada se faltar)
async function pastaDestino(adm: Linha, integ: Linha, criar: boolean) {
  if (!integ.projeto_id) throw new Error("A integração não tem contrato escolhido (ficha do cliente → Relatórios → Configurar).");
  const { data: proj } = await adm.from("projetos").select("codigo,nome,empresa_id").eq("id", integ.projeto_id).maybeSingle();
  if (!proj) throw new Error("Contrato da integração não encontrado.");
  const { data: emp } = await adm.from("empresas").select("sigla").eq("id", proj.empresa_id).maybeSingle();
  const sigla = String(emp?.sigla || "").toUpperCase();
  if (!SITES_EMP[sigla]) throw new Error(`O contrato ${proj.codigo} não tem empresa executora com site no SharePoint (Engekat, Verde Brasilis ou BrasiLimp).`);
  const tok = await tokenM365(), site = await siteEmpresa(tok, sigla);
  const base = await pastaProjetos(tok, site.id, sigla);
  if (!base) throw new Error(`Não achei a pasta ${SITES_EMP[sigla].pasta} no site ${SITES_EMP[sigla].nome}.`);
  const pc = (await filhosId(tok, site.id, base.id)).find((x) => x.folder && casaCodigo(x.name, proj.codigo));
  if (!pc) throw new Error(`Não achei a pasta do contrato ${proj.codigo} em ${SITES_EMP[sigla].nome} › ${base.name}. Crie a pasta com o código no começo do nome.`);
  let destino = pc, caminho = `${SITES_EMP[sigla].nome} › ${base.name} › ${pc.name}`;
  const sub = nomeLimpo(integ.subpasta_sp || "");
  if (sub) {
    let sp = await gget(tok, `${G}/sites/${site.id}/drive/items/${encodeURIComponent(pc.id)}:/${encodeURIComponent(sub)}?${SEL}`);
    if (!sp && criar) {
      const r = await fetch(`${G}/sites/${site.id}/drive/items/${encodeURIComponent(pc.id)}/children`, {
        method: "POST", headers: { Authorization: "Bearer " + tok, "Content-Type": "application/json" },
        body: JSON.stringify({ name: sub, folder: {}, "@microsoft.graph.conflictBehavior": "fail" }),
      });
      const b = await r.json().catch(() => ({}));
      if (r.ok) sp = b;
      else if (r.status === 409) sp = await gget(tok, `${G}/sites/${site.id}/drive/items/${encodeURIComponent(pc.id)}:/${encodeURIComponent(sub)}?${SEL}`);
      else throw new Error("O SharePoint não deixou criar a subpasta: " + (b.error?.message || r.status));
    }
    caminho += " › " + sub;
    if (sp) destino = sp;
    else return { tok, sid: site.id, pasta: null, caminho, url_contrato: pc.webUrl, falta_subpasta: true };
  }
  return { tok, sid: site.id, pasta: destino, caminho, url_contrato: pc.webUrl, falta_subpasta: false };
}

// ------------------------------------------------------------------ aviso aos administradores (mesmas chaves da função "push")
async function avisarAdmins(adm: Linha, titulo: string, corpo: string) {
  try {
    const { data: cfg } = await adm.from("push_config").select("publica,privada").eq("id", 1).maybeSingle();
    if (!cfg?.publica || !cfg?.privada) return;
    webpush.setVapidDetails("mailto:andre.lessa@verdebrasilis.com.br", cfg.publica, cfg.privada);
    const { data: adms } = await adm.from("perfis").select("id").eq("perfil", "administrador").eq("ativo", true);
    const ids = (adms || []).map((p: Linha) => p.id);
    if (!ids.length) return;
    const { data: subs } = await adm.from("push_inscricoes").select("endpoint,p256dh,auth").in("user_id", ids);
    for (const s of subs || []) {
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          JSON.stringify({ titulo, corpo, url: "/", tag: "relatorio-cliente" }), { TTL: 24 * 3600 });
      } catch (e: unknown) {
        const st = (e as Linha)?.statusCode;
        if (st === 404 || st === 410) await adm.from("push_inscricoes").delete().eq("endpoint", s.endpoint);
      }
    }
  } catch (e) { console.error("aviso", e); }
}

// ------------------------------------------------------------------ pedidos do script do Google
async function pedidoDoScript(adm: Linha, req: Request, token: string) {
  const { data: integ } = await adm.from("relatorios_integracoes").select("*").eq("token", token).maybeSingle();
  if (!integ) return json({ erro: "Código secreto não confere. Copie o script de novo na ficha do cliente no CRM." }, 401);
  if (!integ.ativo) return json({ ok: true, pausado: true, novos: [] });
  const agora = new Date().toISOString();
  const tipo = (req.headers.get("content-type") || "").toLowerCase();
  const meta = req.headers.get("x-arquivo");

  // a) lista de arquivos da pasta → quais são novos
  if (!meta && tipo.includes("application/json")) {
    const p = await req.json().catch(() => ({}));
    if (p.acao === "erro") {
      await adm.from("relatorios_integracoes").update({ ultimo_erro: String(p.texto || "erro sem descrição").slice(0, 800), ultimo_erro_em: agora, ultimo_contato_em: agora }).eq("id", integ.id);
      return json({ ok: true });
    }
    if (p.acao === "pendentes") {
      const ids = (Array.isArray(p.ids) ? p.ids : []).map(String).filter((x: string) => /^[A-Za-z0-9_\-]{10,200}$/.test(x)).slice(0, 2000);
      const ja = new Set<string>();
      for (let i = 0; i < ids.length; i += 200) {
        const { data } = await adm.from("relatorios_cliente").select("drive_id").in("drive_id", ids.slice(i, i + 200));
        for (const x of data || []) ja.add(x.drive_id);
      }
      await adm.from("relatorios_integracoes").update({ ultimo_contato_em: agora, ...(p.limpar_erro ? { ultimo_erro: null, ultimo_erro_em: null } : {}) }).eq("id", integ.id);
      return json({ ok: true, novos: ids.filter((x: string) => !ja.has(x)) });
    }
    return json({ erro: "Ação desconhecida." }, 400);
  }

  // b) arquivo novo
  if (!meta) return json({ erro: "Faltam os dados do arquivo (cabeçalho x-arquivo)." }, 400);
  let m: Linha = {};
  try { m = JSON.parse(decodeURIComponent(meta)); } catch (_) { return json({ erro: "Dados do arquivo ilegíveis." }, 400); }
  const driveId = String(m.id || "");
  if (!/^[A-Za-z0-9_\-]{10,200}$/.test(driveId)) return json({ erro: "Identificação do arquivo inválida." }, 400);
  const { data: existe } = await adm.from("relatorios_cliente").select("id,sp_url").eq("drive_id", driveId).maybeSingle();
  if (existe) return json({ ok: true, ja_existia: true, sp_url: existe.sp_url });

  const bytes = new Uint8Array(await req.arrayBuffer());
  if (!bytes.length) return json({ erro: "Arquivo vazio." }, 400);
  if (bytes.length > MAX_BYTES) return json({ erro: "Arquivo grande demais (máximo 50 MB)." }, 413);

  const criado = m.criado && !isNaN(Date.parse(m.criado)) ? new Date(m.criado) : new Date();
  // data do envio na frente do nome (ordena por data e não sobrescreve relatórios com o mesmo nome)
  const diaSP = new Date(criado.getTime() - 3 * 3600 * 1000).toISOString().slice(0, 10);
  const original = nomeLimpo(m.nome) || "relatorio";
  const nomeArq = /^\d{4}-\d{2}-\d{2}/.test(original) ? original : `${diaSP}_${original}`;

  const dest = await pastaDestino(adm, integ, true);
  if (!dest.pasta) throw new Error("Pasta de destino não encontrada.");
  const r = await fetch(`${G}/sites/${dest.sid}/drive/items/${encodeURIComponent(dest.pasta.id)}:/${encodeURIComponent(nomeArq)}:/content?@microsoft.graph.conflictBehavior=rename`, {
    method: "PUT", headers: { Authorization: "Bearer " + dest.tok, "Content-Type": String(m.mime || tipo || "application/octet-stream") }, body: bytes,
  });
  const up = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error("O SharePoint recusou o arquivo: " + (up.error?.message || r.status));

  const linha = {
    integracao_id: integ.id, cliente_id: integ.cliente_id, projeto_id: integ.projeto_id, drive_id: driveId,
    nome: String(m.nome || nomeArq).slice(0, 300), mime: m.mime || null, tamanho: bytes.length,
    drive_link: m.link || null, drive_pasta: m.pasta || null, enviado_em: criado.toISOString(), recebido_em: agora,
    sp_url: up.webUrl || null, sp_caminho: dest.caminho + " › " + (up.name || nomeArq),
  };
  const { error } = await adm.from("relatorios_cliente").upsert(linha, { onConflict: "drive_id", ignoreDuplicates: true });
  if (error) throw new Error("Não consegui gravar no CRM: " + error.message);
  await adm.from("relatorios_integracoes").update({ ultimo_contato_em: agora, ultimo_erro: null, ultimo_erro_em: null }).eq("id", integ.id);

  if (integ.notificar !== false) {
    const { data: cli } = await adm.from("clientes").select("codigo,nome").eq("id", integ.cliente_id).maybeSingle();
    await avisarAdmins(adm, "Relatório novo do cliente", `${cli?.codigo || ""} ${cli?.nome || ""}: ${linha.nome}`.trim());
  }
  return json({ ok: true, sp_url: linha.sp_url, sp_caminho: linha.sp_caminho });
}

// ------------------------------------------------------------------ principal
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const token = (req.headers.get("x-bvek-token") || "").trim();
    if (token) return await pedidoDoScript(adm, req, token);

    // pedidos do CRM (só Administrador)
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
    if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo no CRM." }, 401);
    const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
    if (!perfil || perfil.ativo === false || perfil.perfil !== "administrador") return json({ erro: "Só o Administrador configura os relatórios." }, 403);
    const p = await req.json().catch(() => ({}));
    if (p.acao === "verificar_pasta") {
      const { data: integ } = await adm.from("relatorios_integracoes").select("*").eq("id", String(p.integracao_id || "")).maybeSingle();
      if (!integ) return json({ erro: "Integração não encontrada." }, 404);
      const d = await pastaDestino(adm, integ, false);
      return json({ ok: true, caminho: d.caminho, url: d.pasta?.webUrl || d.url_contrato, falta_subpasta: d.falta_subpasta });
    }
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    console.error(e);
    const msg = String((e as Error).message || e);
    // registra o erro na integração (o CRM mostra na ficha do cliente)
    const token = (req.headers.get("x-bvek-token") || "").trim();
    if (token) await adm.from("relatorios_integracoes").update({ ultimo_erro: msg.slice(0, 800), ultimo_erro_em: new Date().toISOString() }).eq("token", token);
    return json({ erro: msg }, 500);
  }
});
