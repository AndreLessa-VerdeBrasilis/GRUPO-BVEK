// =====================================================================
// CRM Grupo BVEK — função "sharepoint" (Supabase Edge Function) · v34 / v51 / v92 / v103 / v106
// Liga o CRM às pastas do SharePoint (site Grupo BVEK), pelo Microsoft Graph,
// com os MESMOS segredos do e-mail: MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET.
// Opcionais: SP_HOST (padrão andrelessaverdebrasiliscom.sharepoint.com)
//            SP_SITE (padrão /sites/GRUPOBVEK9)
//
// O aplicativo do Azure precisa da permissão de APLICATIVO "Sites.ReadWrite.All"
// (ou "Sites.Selected" liberada para o site Grupo BVEK) com consentimento do administrador.
//
// Pedidos (POST com JSON):
//   { acao: "status" }                                  → a integração está ligada?
//   { acao: "enviar", bucket, caminho, pasta, nome }    → copia um arquivo guardado no CRM
//                                                         para a pasta do SharePoint (substitui se já existir)
//   { acao: "listar", pasta }                           → lista os arquivos de uma pasta
//   v92: { acao: "pasta_cliente", codigo: "C091" }       → acha a pasta do cliente em 03_CLIENTES (pelo código)
//        { acao: "pasta_contrato", codigo: "C091-0012", sigla: "EK" } → acha a pasta do contrato no
//          site da empresa executora (Engekat 10.2_PROJETOS, Verde Brasilis 20.2_PROJETOS, BrasiLimp 30.2_PROJETOS)
//        { acao: "listar_item", site: "BVK"|"EK"|"VB"|"BL", id }  → abre uma subpasta (só dentro das pastas permitidas)
//        Os sites das empresas são achados pelo nome; se não achar, informe o endereço nos segredos
//        SP_SITE_EK, SP_SITE_VB, SP_SITE_BL (ex.: /sites/ENGEKAT).
//   v103: { acao: "diario_documento", diario_id, doc_id } → copia a OS preenchida (ou outro documento)
//        anexada ao diário de obra para a pasta do contrato, no site da empresa executora:
//        <C###-NNNN NOME>/DIARIO DE OBRA/OS PREENCHIDAS/AAAA-MM/  (outros: …/OUTROS DOCUMENTOS/AAAA-MM/)
//        Pode chamar: o escritório, ou o funcionário (login CPF) que enviou aquele arquivo.
//        Se a pasta do contrato ainda não existir, é criada com o nome padrão (C###-NNNN NOME).
//   v106: { acao: "diario_pdf", diario_id, caminho, nome } → guarda o PDF do diário fechado (gerado pelo CRM
//        e enviado antes ao bucket "diarios", pasta <diário>/rdo/) na pasta do contrato:
//        <C###-NNNN NOME>/DIARIO DE OBRA/DIARIOS/AAAA-MM/C###-NNNN-RVT-DIARIO_AAAAMMDD.pdf (substitui se já existir)
//        e anota em diarios_obra.sp_pdf. Só o escritório.
//   v51: { acao: "sincronizar_colaboradores" }          → espelha no CRM (tabela documentos_sharepoint)
//        os arquivos das pastas dos funcionários (01.2.1.1_ATIVOS e 01.2.1.2_DESLIGADOS).
//        Sem duplicar: cada arquivo é guardado pela identificação única dele no SharePoint
//        (renomear/mover não cria outro). Arquivo apagado no SharePoint fica "removido" — mas
//        só quando a pasta inteira foi lida sem erro (falha de leitura nunca some com nada).
//
// Só perfis internos (administrador, administrativo, comercial, contabilidade).
// Só pastas de 01_ADMINISTRATIVO/ e 03_CLIENTES/ (nada fora disso).
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });

const BUCKETS = new Set(["documentos", "rh", "propostas", "financeiro"]);
const PERFIS_ESCRITORIO = ["administrador", "administrativo", "comercial", "contabilidade"];
const PREFIXOS = ["01_ADMINISTRATIVO/", "03_CLIENTES/"];
// quem pode enviar para cada pasta raiz
const ENVIAR: Record<string, string[]> = {
  "01_ADMINISTRATIVO/": ["administrador", "administrativo"],
  "03_CLIENTES/": ["administrador", "administrativo", "comercial"],
};
const LER: Record<string, string[]> = {
  "01_ADMINISTRATIVO/": ["administrador", "administrativo", "contabilidade"],
  "03_CLIENTES/": ["administrador", "administrativo", "comercial", "consulta"],
};

function pastaSegura(p: string): string | null {
  const t = String(p || "").replace(/\\/g, "/").replace(/^\/+|\/+$/g, "");
  if (!t || t.includes("..") || /[:*?"<>|#%]/.test(t)) return null;
  return PREFIXOS.some((x) => (t + "/").startsWith(x)) ? t : null;
}
const raizDe = (p: string) => PREFIXOS.find((x) => (p + "/").startsWith(x))!;
const nomeSeguro = (n: string) => /^[A-Za-z0-9_\-.]{3,120}$/.test(n) && !n.includes("..");
const caminhoGraph = (p: string) => p.split("/").map(encodeURIComponent).join("/");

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
let cacheSite: string | null = null;
async function siteId(tok: string): Promise<string> {
  if (cacheSite) return cacheSite;
  const host = Deno.env.get("SP_HOST") || "andrelessaverdebrasiliscom.sharepoint.com";
  const site = Deno.env.get("SP_SITE") || "/sites/GRUPOBVEK9";
  const r = await fetch(`https://graph.microsoft.com/v1.0/sites/${host}:${site}?$select=id`, { headers: { Authorization: "Bearer " + tok } });
  const b = await r.json();
  if (!r.ok) throw new Error(r.status === 403 || r.status === 401
    ? "O aplicativo do Microsoft 365 ainda não tem permissão no SharePoint (Sites.ReadWrite.All). Peça ao administrador do Microsoft 365 para liberar."
    : "Site do SharePoint não encontrado: " + (b.error?.message || r.status));
  cacheSite = b.id;
  return b.id;
}

// ---------------------------------------------------------------------
// v51: espelho das pastas dos funcionários
// ---------------------------------------------------------------------
const BASES_COLAB = [
  "01_ADMINISTRATIVO/01.2_RH/01.2.1_COLABORADORES/01.2.1.1_ATIVOS",
  "01_ADMINISTRATIVO/01.2_RH/01.2.1_COLABORADORES/01.2.1.2_DESLIGADOS",
];
// mesmo nome de pasta que o CRM usa (pastaColaborador no index.html)
const nomePasta = (n: string) => String(n || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toUpperCase()
  .replace(/[^A-Z0-9 ]+/g, " ").replace(/\s+/g, " ").trim();
type ItemSP = { id: string; name: string; size?: number; webUrl?: string; lastModifiedDateTime?: string; folder?: unknown; file?: unknown };
// lista TODOS os itens de uma pasta (segue as páginas). null = pasta não existe; lança erro se falhar
async function filhos(tok: string, sid: string, pasta: string): Promise<ItemSP[] | null> {
  let url: string | null = `https://graph.microsoft.com/v1.0/sites/${sid}/drive/root:/${caminhoGraph(pasta)}:/children?$top=200&$select=id,name,size,webUrl,lastModifiedDateTime,folder,file`;
  const out: ItemSP[] = [];
  while (url) {
    const r = await fetch(url, { headers: { Authorization: "Bearer " + tok } });
    if (r.status === 404) return null;
    const b = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`não consegui ler ${pasta}: ${b.error?.message || r.status}`);
    out.push(...(b.value || []));
    url = b["@odata.nextLink"] || null;
  }
  return out;
}
async function sincronizarColaboradores(adm: any, tok: string, sid: string) {
  const inicio = new Date().toISOString();
  const res = { arquivos: 0, novos: 0, removidos: 0, ligados_ao_crm: 0, pastas: 0,
    pastas_sem_funcionario: [] as string[], pastas_com_erro: [] as string[], funcionarios_com_nome_repetido: [] as string[] };
  const { data: funcs, error: ef } = await adm.from("funcionarios").select("id,nome,ativo");
  if (ef) throw new Error("não consegui ler os funcionários: " + ef.message);
  const porNome = new Map<string, any[]>();
  for (const f of funcs || []) { const k = nomePasta(f.nome); if (!porNome.has(k)) porNome.set(k, []); porNome.get(k)!.push(f); }
  const { data: jaTem } = await adm.from("documentos_sharepoint").select("sp_id");
  const conhecidos = new Set((jaTem || []).map((x: any) => x.sp_id));

  const basesOk = new Set<string>(), raizesListadas = new Set<string>(), raizesOk = new Set<string>();
  const linhas: any[] = [];
  for (const base of BASES_COLAB) {
    const pastas = await filhos(tok, sid, base); // erro aqui = para tudo (nada é removido)
    if (pastas === null) continue;               // pasta-base ainda não existe
    basesOk.add(base);
    for (const pf of pastas.filter((x) => x.folder)) {
      const raiz = base + "/" + pf.name;
      raizesListadas.add(raiz); res.pastas++;
      const cands = porNome.get(nomePasta(pf.name)) || [];
      let func = cands.length === 1 ? cands[0] : cands.filter((f) => (f.ativo !== false) === base.endsWith("ATIVOS"));
      if (Array.isArray(func)) func = func.length === 1 ? func[0] : null;
      if (!cands.length) res.pastas_sem_funcionario.push(raiz.split("/").slice(-2).join("/"));
      else if (!func) res.funcionarios_com_nome_repetido.push(pf.name);
      // arquivos da pasta do funcionário e das subpastas (até 3 níveis)
      try {
        const fila: { p: string; n: number }[] = [{ p: raiz, n: 0 }];
        while (fila.length) {
          const { p, n } = fila.shift()!;
          const itens = await filhos(tok, sid, p);
          for (const it of itens || []) {
            if (it.folder) { if (n < 3) fila.push({ p: p + "/" + it.name, n: n + 1 }); continue; }
            linhas.push({ sp_id: it.id, funcionario_id: func ? func.id : null, raiz, pasta: p, nome: it.name, url: it.webUrl || null,
              tamanho: it.size ?? null, alterado_em: it.lastModifiedDateTime || null, situacao: "ativo", visto_em: inicio, atualizado_em: inicio });
          }
        }
        raizesOk.add(raiz);
      } catch (e) { res.pastas_com_erro.push(pf.name + ": " + String((e as Error).message || e)); }
    }
  }
  // grava: um registro por arquivo (sp_id único) — o mesmo arquivo nunca entra duas vezes
  const vistos = new Set<string>();
  const unicas = linhas.filter((l) => !vistos.has(l.sp_id) && vistos.add(l.sp_id));
  for (let i = 0; i < unicas.length; i += 200) {
    const { error } = await adm.from("documentos_sharepoint").upsert(unicas.slice(i, i + 200), { onConflict: "sp_id" });
    if (error) throw new Error("não consegui gravar o espelho: " + error.message);
  }
  res.arquivos = unicas.length;
  res.novos = unicas.filter((l) => !conhecidos.has(l.sp_id)).length;
  // apagados no SharePoint: só quando a pasta foi lida inteira sem erro (ou a pasta do funcionário sumiu)
  const { data: ativos } = await adm.from("documentos_sharepoint").select("id,raiz,visto_em").eq("situacao", "ativo").lt("visto_em", inicio);
  const sumiram = (ativos || []).filter((l: any) => raizesOk.has(l.raiz) ||
    (!raizesListadas.has(l.raiz) && [...basesOk].some((b) => String(l.raiz).startsWith(b + "/")))).map((l: any) => l.id);
  for (let i = 0; i < sumiram.length; i += 200) {
    await adm.from("documentos_sharepoint").update({ situacao: "removido", atualizado_em: new Date().toISOString() }).in("id", sumiram.slice(i, i + 200));
  }
  res.removidos = sumiram.length;
  const { data: lig } = await adm.rpc("bvek_sp_ligar_documentos");
  res.ligados_ao_crm = Number(lig || 0);
  return res;
}


// ---------------------------------------------------------------------
// v92: pasta do cliente (site Grupo BVEK) e do contrato (site da empresa executora)
// ---------------------------------------------------------------------
const G = "https://graph.microsoft.com/v1.0";
const SITES_EMP: Record<string, { nome: string; pasta: string; env: string }> = {
  EK: { nome: "Engekat", pasta: "10.2_PROJETOS", env: "SP_SITE_EK" },
  VB: { nome: "Verde Brasilis", pasta: "20.2_PROJETOS", env: "SP_SITE_VB" },
  BL: { nome: "BrasiLimp", pasta: "30.2_PROJETOS", env: "SP_SITE_BL" },
};
const LER_PROJ = ["administrador", "administrativo", "comercial"];
const chave = (s: string) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase().replace(/[^A-Z0-9]/g, "");
const SEL = "$select=id,name,size,webUrl,lastModifiedDateTime,folder,file,parentReference";
async function gget(tok: string, url: string): Promise<any> {
  const r = await fetch(url, { headers: { Authorization: "Bearer " + tok } });
  if (r.status === 404) return null;
  const b = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(b.error?.message || "SharePoint respondeu " + r.status);
  return b;
}
async function filhosId(tok: string, sid: string, id: string | null): Promise<any[]> {
  let url: string | null = `${G}/sites/${sid}/drive/${id ? "items/" + encodeURIComponent(id) : "root"}/children?$top=200&${SEL}`;
  const out: any[] = [];
  while (url) { const b = await gget(tok, url); if (!b) return out; out.push(...(b.value || [])); url = b["@odata.nextLink"] || null; }
  return out;
}
// caminho do item a partir da raiz da biblioteca (ex.: 03_CLIENTES/C091_VIBRA/02_PROPOSTAS)
const caminhoItem = (it: any) => {
  const pai = decodeURIComponent(String(it?.parentReference?.path || "").replace(/^\/drive\/root:\/?/, ""));
  return (pai ? pai + "/" : "") + it.name;
};
const itemTela = (x: any) => ({ id: x.id, nome: x.name, pasta: !!x.folder, qtd: x.folder ? x.folder.childCount ?? null : null,
  tamanho: x.size ?? null, url: x.webUrl || null, alterado: x.lastModifiedDateTime || null });
const ordenar = (l: any[]) => l.sort((a, b) => (Number(b.pasta) - Number(a.pasta)) || String(a.nome).localeCompare(String(b.nome), "pt-BR"));
// pasta cujo nome começa pelo código (C091, C091-0012), seguido de espaço, _, - ou fim
const casaCodigo = (nome: string, cod: string) => {
  const n = String(nome || "").toUpperCase().trim(), c = cod.toUpperCase();
  return n === c || (n.startsWith(c) && /[\s_\-.]/.test(n.charAt(c.length)));
};
const cacheSiteEmp: Record<string, { id: string; url: string }> = {};
async function siteEmpresa(tok: string, sigla: string): Promise<{ id: string; url: string }> {
  if (cacheSiteEmp[sigla]) return cacheSiteEmp[sigla];
  const cfg = SITES_EMP[sigla];
  if (!cfg) throw new Error("Empresa sem site no SharePoint: " + sigla);
  const host = Deno.env.get("SP_HOST") || "andrelessaverdebrasiliscom.sharepoint.com";
  const fixo = Deno.env.get(cfg.env);
  const vistos: any[] = [];
  let achado: any = null;
  // v98.3: 1º o endereço do segredo; 2º o endereço com o nome junto (ex.: /sites/Verdebrasilis); 3º a busca
  for (const cam of [fixo, "/sites/" + cfg.nome.replace(/\s+/g, "")].filter(Boolean)) {
    achado = await gget(tok, `${G}/sites/${host}:${cam}?$select=id,webUrl,displayName`).catch(() => null);
    if (achado) break;
  }
  if (!achado) {
    // v98.2: o site pode ter o nome junto ("Verdebrasilis") ou separado ("Verde Brasilis"):
    // procura pelas duas formas, pela sigla e, por último, na lista de todos os sites
    const k = chave(cfg.nome);
    const casa = (x: any) => [x.displayName, x.name, String(x.webUrl || "").split("/").pop()].some((v) => chave(v) === k);
    const parecido = (x: any) => [x.displayName, x.name, String(x.webUrl || "").split("/").pop()].some((v) => chave(v).includes(k));
    for (const termo of [cfg.nome, cfg.nome.replace(/\s+/g, ""), sigla, "*"]) {
      const b = await gget(tok, `${G}/sites?search=${encodeURIComponent(termo)}&$select=id,webUrl,displayName,name&$top=200`).catch(() => null);
      const l: any[] = (b && b.value) || [];
      vistos.push(...l);
      achado = l.find(casa) || null;
      if (achado) break;
    }
    if (!achado) achado = vistos.find(parecido) || null;
  }
  const lista = [...new Set(vistos.map((x) => x.displayName || x.name).filter(Boolean))].slice(0, 15).join(", ");
  if (!achado) throw new Error(`Não achei o site ${cfg.nome} no SharePoint${lista ? " (sites encontrados: " + lista + ")" : " (o aplicativo não enxergou nenhum site — confira a permissão Sites.ReadWrite.All)"}. Informe o endereço no segredo ${cfg.env} do Supabase (ex.: /sites/${chave(cfg.nome)}).`);
  return (cacheSiteEmp[sigla] = { id: achado.id, url: achado.webUrl });
}
// acha a pasta X0.2_PROJETOS: na raiz, ou dentro da pasta X0_… (até 2 níveis); por último, pela busca
const cachePastaProj: Record<string, any> = {};
async function pastaProjetos(tok: string, sid: string, sigla: string): Promise<any | null> {
  if (cachePastaProj[sigla]) return cachePastaProj[sigla];
  const alvo = SITES_EMP[sigla].pasta, grupo = alvo.split(".")[0];
  const fila: { id: string | null; n: number }[] = [{ id: null, n: 0 }];
  while (fila.length) {
    const { id, n } = fila.shift()!;
    for (const it of await filhosId(tok, sid, id)) {
      if (!it.folder) continue;
      const nome = String(it.name).toUpperCase();
      if (nome.startsWith(alvo)) return (cachePastaProj[sigla] = it);
      if (n < 2 && nome.startsWith(grupo)) fila.push({ id: it.id, n: n + 1 });
    }
  }
  const b = await gget(tok, `${G}/sites/${sid}/drive/root/search(q='${encodeURIComponent(alvo)}')?$top=50&${SEL}`);
  const it = ((b && b.value) || []).find((x: any) => x.folder && String(x.name).toUpperCase().startsWith(alvo));
  return it ? (cachePastaProj[sigla] = it) : null;
}
async function pastaPorCodigo(tok: string, sid: string, paiId: string, cod: string) {
  const l = await filhosId(tok, sid, paiId);
  const p = l.find((x) => x.folder && casaCodigo(x.name, cod));
  if (!p) return { existe: false, itens: [] };
  const itens = ordenar((await filhosId(tok, sid, p.id)).map(itemTela));
  return { existe: true, id: p.id, nome: p.name, url: p.webUrl, itens };
}

// ---------------------------------------------------------------------
// v103: OS preenchida anexada ao diário de obra → pasta do contrato
// ---------------------------------------------------------------------
const PASTA_DIARIO = "DIARIO DE OBRA";
const SUB_DOC: Record<string, string> = { os: "OS PREENCHIDAS", outro: "OUTROS DOCUMENTOS" };
const nomePastaContrato = (cod: string, nome: string) =>
  (cod + " " + String(nome || "").toUpperCase().trim()).replace(/[\\/:*?"<>|#%]/g, "-").replace(/\s+/g, " ").replace(/[. ]+$/, "").slice(0, 120);
// v106: pasta do contrato no site da empresa executora (a que já existe, achada pelo código, ou uma nova)
async function pastaContrato(adm: any, projetoId: string): Promise<any> {
  const { data: pr } = await adm.from("projetos").select("codigo,nome,empresa_id").eq("id", projetoId).maybeSingle();
  if (!pr || !/^C\d{3,}-\d{4}$/.test(String(pr.codigo || ""))) return { ok: false, status: 400, erro: "Contrato sem código C###-NNNN." };
  const { data: emp } = pr.empresa_id ? await adm.from("empresas").select("sigla").eq("id", pr.empresa_id).maybeSingle() : { data: null };
  const sigla = String(emp?.sigla || "").toUpperCase();
  if (!SITES_EMP[sigla]) return { ok: false, status: 400, erro: "O contrato não tem empresa executora com site no SharePoint (Engekat, Verde Brasilis ou BrasiLimp)." };
  const tok = await tokenM365(), site = await siteEmpresa(tok, sigla);
  const pai = await pastaProjetos(tok, site.id, sigla);
  if (!pai) return { ok: false, status: 404, erro: `Não achei a pasta ${SITES_EMP[sigla].pasta} no site ${SITES_EMP[sigla].nome}.` };
  const filhos = await filhosId(tok, site.id, pai.id);
  let pasta = filhos.find((x) => x.folder && casaCodigo(x.name, pr.codigo));
  if (!pasta) {
    const r = await fetch(`${G}/sites/${site.id}/drive/items/${encodeURIComponent(pai.id)}/children`, {
      method: "POST", headers: { Authorization: "Bearer " + tok, "Content-Type": "application/json" },
      body: JSON.stringify({ name: nomePastaContrato(pr.codigo, pr.nome), folder: {}, "@microsoft.graph.conflictBehavior": "fail" }),
    });
    const b = await r.json().catch(() => ({}));
    if (!r.ok) return { ok: false, status: 502, erro: "Não consegui criar a pasta do contrato: " + (b.error?.message || r.status) };
    pasta = b;
  }
  return { ok: true, tok, site, sigla, pai, pasta, codigo: pr.codigo };
}

// v106: PDF do diário fechado → <pasta do contrato>/DIARIO DE OBRA/DIARIOS/AAAA-MM/
const SUB_PDF = "DIARIOS";
async function guardarPdfDiario(adm: any, diarioId: string, caminho: string, nome: string): Promise<any> {
  if (!/^[0-9a-f-]{36}$/i.test(diarioId)) return { ok: false, status: 400, erro: "Diário inválido." };
  if (!caminho.startsWith(diarioId + "/rdo/") || caminho.includes("..") || !/\.pdf$/i.test(caminho)) return { ok: false, status: 400, erro: "Arquivo inválido." };
  if (!/^C\d{3,}-\d{4}-RVT-DIARIO_\d{8}\.pdf$/.test(nome)) return { ok: false, status: 400, erro: "Nome de arquivo fora do padrão." };
  const { data: d, error: ed } = await adm.from("diarios_obra").select("id,projeto_id,data,situacao").eq("id", diarioId).maybeSingle();
  if (ed || !d) return { ok: false, status: 404, erro: "Diário não encontrado." };
  if (d.situacao !== "fechado") return { ok: false, status: 400, erro: "Só o diário fechado (conferido) vai para o SharePoint." };
  const pc = await pastaContrato(adm, d.projeto_id);
  if (!pc.ok) return pc;
  const { tok, site, sigla, pai, pasta, codigo } = pc;
  if (!nome.startsWith(codigo + "-")) return { ok: false, status: 400, erro: "O nome do arquivo não é deste contrato." };
  const { data: arq, error: ea } = await adm.storage.from("diarios").download(caminho);
  if (ea || !arq) return { ok: false, status: 404, erro: "PDF não encontrado no CRM." };
  if (arq.size > 60 * 1024 * 1024) return { ok: false, status: 413, erro: "PDF grande demais (máx. 60 MB)." };
  const mes = String(d.data).slice(0, 7);
  const rel = [PASTA_DIARIO, SUB_PDF, mes, nome].map(encodeURIComponent).join("/");
  const r = await fetch(`${G}/sites/${site.id}/drive/items/${encodeURIComponent(pasta.id)}:/${rel}:/content`, {
    method: "PUT", headers: { Authorization: "Bearer " + tok, "Content-Type": "application/pdf" }, body: await arq.arrayBuffer(),
  });
  const b = await r.json().catch(() => ({}));
  if (!r.ok) return { ok: false, status: 502, erro: b.error?.message || "O SharePoint recusou o arquivo." };
  const spCaminho = `${SITES_EMP[sigla].nome} › ${pai.name} › ${pasta.name} › ${PASTA_DIARIO} › ${SUB_PDF} › ${mes}`;
  const info = { caminho, nome, url: b.webUrl || null, sp_caminho: spCaminho, sp_em: new Date().toISOString() };
  await adm.from("diarios_obra").update({ sp_pdf: info }).eq("id", diarioId);
  return { ok: true, ...info };
}

async function copiarDocDiario(adm: any, uid: string, perfil: string, diarioId: string, docId: string): Promise<any> {
  if (!/^[0-9a-f-]{36}$/i.test(diarioId) || !docId) return { ok: false, status: 400, erro: "Documento inválido." };
  const { data: d, error: ed } = await adm.from("diarios_obra").select("id,projeto_id,data,documentos").eq("id", diarioId).maybeSingle();
  if (ed || !d) return { ok: false, status: 404, erro: "Diário não encontrado." };
  const doc = (d.documentos || []).find((x: any) => x.id === docId);
  if (!doc || doc.removido) return { ok: false, status: 404, erro: "Documento não encontrado no diário." };
  if (!PERFIS_ESCRITORIO.includes(perfil) && doc.enviado_uid !== uid) return { ok: false, status: 403, erro: "Sem permissão." };
  const caminho = String(doc.caminho || "");
  if (!caminho.startsWith(diarioId + "/docs/") || caminho.includes("..")) return { ok: false, status: 400, erro: "Arquivo inválido." };
  const nome = String(doc.nome || "");
  if (!nomeSeguro(nome)) return { ok: false, status: 400, erro: "Nome de arquivo fora do padrão." };

  const pc = await pastaContrato(adm, d.projeto_id);
  if (!pc.ok) return pc;
  const { tok, site, sigla, pai, pasta } = pc;

  const { data: arq, error: ea } = await adm.storage.from("diarios").download(caminho);
  if (ea || !arq) return { ok: false, status: 404, erro: "Arquivo não encontrado no CRM." };
  if (arq.size > 60 * 1024 * 1024) return { ok: false, status: 413, erro: "Arquivo grande demais (máx. 60 MB)." };
  const mes = String(d.data).slice(0, 7);
  const rel = [PASTA_DIARIO, SUB_DOC[doc.tipo] || SUB_DOC.os, mes, nome].map(encodeURIComponent).join("/");
  // enviar pelo caminho cria sozinho as subpastas que faltarem
  const r = await fetch(`${G}/sites/${site.id}/drive/items/${encodeURIComponent(pasta.id)}:/${rel}:/content`, {
    method: "PUT", headers: { Authorization: "Bearer " + tok, "Content-Type": doc.mime || arq.type || "application/octet-stream" }, body: await arq.arrayBuffer(),
  });
  const b = await r.json().catch(() => ({}));
  if (!r.ok) return { ok: false, status: 502, erro: b.error?.message || "O SharePoint recusou o arquivo." };
  const spCaminho = `${SITES_EMP[sigla].nome} › ${pai.name} › ${pasta.name} › ${PASTA_DIARIO} › ${SUB_DOC[doc.tipo] || SUB_DOC.os} › ${mes}`;

  // marca no diário que a cópia foi feita (relê para não perder um anexo gravado no meio do caminho)
  const { data: d2 } = await adm.from("diarios_obra").select("documentos").eq("id", diarioId).maybeSingle();
  const lista = ((d2 && d2.documentos) || []).map((x: any) => x.id === docId
    ? { ...x, sp_url: b.webUrl || null, sp_caminho: spCaminho, sp_em: new Date().toISOString() } : x);
  await adm.from("diarios_obra").update({ documentos: lista }).eq("id", diarioId);
  return { ok: true, url: b.webUrl || null, caminho: spCaminho, nome };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
    if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo no CRM." }, 401);
    const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
    const p = await req.json().catch(() => ({}));
    const acao = String(p.acao || "");
    // v103: o funcionário (login CPF) só pode pedir a cópia da OS que ele mesmo anexou ao diário
    const soDiario = acao === "diario_documento" && perfil?.perfil === "funcionario";
    if (!perfil || perfil.ativo === false || perfil.perfil === "pendente" || (perfil.perfil === "funcionario" && !soDiario)) return json({ erro: "Sem permissão." }, 403);

    if (acao === "diario_documento") {
      const r = await copiarDocDiario(adm, user.id, perfil.perfil, String(p.diario_id || ""), String(p.doc_id || ""));
      return json(r, r.ok ? 200 : (r.status || 400));
    }
    if (acao === "diario_pdf") {
      if (!PERFIS_ESCRITORIO.includes(perfil.perfil)) return json({ erro: "Sem permissão." }, 403);
      const r = await guardarPdfDiario(adm, String(p.diario_id || ""), String(p.caminho || ""), String(p.nome || ""));
      return json(r, r.ok ? 200 : (r.status || 400));
    }
    if (acao === "status") {
      try { const t = await tokenM365(); await siteId(t); return json({ ok: true }); }
      catch (e) { return json({ ok: false, erro: String((e as Error).message || e) }); }
    }

    if (acao === "sincronizar_colaboradores") {
      if (!["administrador", "administrativo", "contabilidade"].includes(perfil.perfil)) return json({ erro: "Sem permissão." }, 403);
      const tok = await tokenM365(), sid = await siteId(tok);
      const res = await sincronizarColaboradores(adm, tok, sid);
      await adm.from("sharepoint_sync").upsert({ id: "colaboradores", ultima_em: new Date().toISOString(), por: user.email || null, resultado: res }, { onConflict: "id" });
      return json({ ok: true, ...res });
    }


    // v92: pasta do cliente / do contrato / subpasta
    if (acao === "pasta_cliente") {
      if (!LER["03_CLIENTES/"].includes(perfil.perfil)) return json({ erro: "Sem permissão para as pastas dos clientes." }, 403);
      const cod = String(p.codigo || "").toUpperCase();
      if (!/^C\d{3,}$/.test(cod)) return json({ erro: "Código de cliente inválido." }, 400);
      const tok = await tokenM365(), sid = await siteId(tok);
      const pai = await gget(tok, `${G}/sites/${sid}/drive/root:/03_CLIENTES?$select=id,webUrl,name`);
      if (!pai) return json({ ok: true, existe: false, itens: [], pai: null, erro_pai: "A pasta 03_CLIENTES não foi encontrada no site Grupo BVEK." });
      const r = await pastaPorCodigo(tok, sid, pai.id, cod);
      return json({ ok: true, site: "BVK", pai: { nome: "03_CLIENTES", url: pai.webUrl }, ...r });
    }
    if (acao === "pasta_contrato") {
      if (!LER_PROJ.includes(perfil.perfil)) return json({ erro: "Sem permissão para as pastas dos contratos." }, 403);
      const cod = String(p.codigo || "").toUpperCase(), sigla = String(p.sigla || "").toUpperCase();
      if (!/^C\d{3,}-\d{4}$/.test(cod)) return json({ erro: "Código de contrato inválido." }, 400);
      if (!SITES_EMP[sigla]) return json({ ok: true, existe: false, itens: [], sem_site: true });
      const tok = await tokenM365(), site = await siteEmpresa(tok, sigla);
      const pai = await pastaProjetos(tok, site.id, sigla);
      if (!pai) return json({ ok: true, existe: false, itens: [], site: sigla, pai: { nome: SITES_EMP[sigla].nome, url: site.url }, erro_pai: `Não achei a pasta ${SITES_EMP[sigla].pasta} no site ${SITES_EMP[sigla].nome}.` });
      const r = await pastaPorCodigo(tok, site.id, pai.id, cod);
      return json({ ok: true, site: sigla, pai: { nome: SITES_EMP[sigla].nome + " › " + pai.name, url: pai.webUrl }, ...r });
    }
    if (acao === "listar_item") {
      const sigla = String(p.site || "BVK").toUpperCase(), id = String(p.id || "");
      if (!id || !/^[A-Za-z0-9!_\-]+$/.test(id)) return json({ erro: "Pasta inválida." }, 400);
      const tok = await tokenM365();
      let sid: string, permitido = false;
      if (sigla === "BVK") {
        sid = await siteId(tok);
        const it = await gget(tok, `${G}/sites/${sid}/drive/items/${encodeURIComponent(id)}?${SEL}`);
        if (!it || !it.folder) return json({ erro: "Pasta não encontrada." }, 404);
        const cam = pastaSegura(caminhoItem(it));
        permitido = !!cam && LER[raizDe(cam)].includes(perfil.perfil);
      } else if (SITES_EMP[sigla]) {
        if (!LER_PROJ.includes(perfil.perfil)) return json({ erro: "Sem permissão." }, 403);
        sid = (await siteEmpresa(tok, sigla)).id;
        const [it, pai] = await Promise.all([gget(tok, `${G}/sites/${sid}/drive/items/${encodeURIComponent(id)}?${SEL}`), pastaProjetos(tok, sid, sigla)]);
        if (!it || !it.folder || !pai) return json({ erro: "Pasta não encontrada." }, 404);
        const base = caminhoItem(pai), cam = caminhoItem(it);
        permitido = cam.startsWith(base + "/") && !cam.includes("..");
      } else return json({ erro: "Site desconhecido." }, 400);
      if (!permitido) return json({ erro: "Sem permissão para esta pasta." }, 403);
      return json({ ok: true, itens: ordenar((await filhosId(tok, sid, id)).map(itemTela)) });
    }

    const pasta = pastaSegura(p.pasta);
    if (!pasta) return json({ erro: "Pasta não permitida." }, 400);
    const raiz = raizDe(pasta);

    if (acao === "listar") {
      if (!LER[raiz].includes(perfil.perfil)) return json({ erro: "Sem permissão para esta pasta." }, 403);
      const tok = await tokenM365(), sid = await siteId(tok);
      const r = await fetch(`https://graph.microsoft.com/v1.0/sites/${sid}/drive/root:/${caminhoGraph(pasta)}:/children?$top=200&$select=name,size,webUrl,lastModifiedDateTime,folder,file`,
        { headers: { Authorization: "Bearer " + tok } });
      if (r.status === 404) return json({ ok: true, existe: false, itens: [] });
      const b = await r.json();
      if (!r.ok) return json({ erro: b.error?.message || "Erro ao listar a pasta." }, 502);
      const itens = (b.value || []).map((x: any) => ({ nome: x.name, tamanho: x.size, url: x.webUrl, alterado: x.lastModifiedDateTime, pasta: !!x.folder }));
      const rp = await fetch(`https://graph.microsoft.com/v1.0/sites/${sid}/drive/root:/${caminhoGraph(pasta)}?$select=webUrl`, { headers: { Authorization: "Bearer " + tok } });
      const bp = rp.ok ? await rp.json() : {};
      return json({ ok: true, existe: true, url: bp.webUrl || null, itens });
    }

    if (acao === "enviar") {
      if (!ENVIAR[raiz].includes(perfil.perfil)) return json({ erro: "Sem permissão para enviar a esta pasta." }, 403);
      const bucket = String(p.bucket || ""), caminho = String(p.caminho || ""), nome = String(p.nome || "");
      if (!BUCKETS.has(bucket) || !caminho || caminho.includes("..")) return json({ erro: "Arquivo inválido." }, 400);
      if (!nomeSeguro(nome)) return json({ erro: "Nome de arquivo fora do padrão." }, 400);
      const { data: arq, error: ed } = await adm.storage.from(bucket).download(caminho);
      if (ed || !arq) return json({ erro: "Arquivo não encontrado no CRM." }, 404);
      if (arq.size > 60 * 1024 * 1024) return json({ erro: "Arquivo grande demais (máx. 60 MB)." }, 413);
      const tok = await tokenM365(), sid = await siteId(tok);
      const r = await fetch(`https://graph.microsoft.com/v1.0/sites/${sid}/drive/root:/${caminhoGraph(pasta + "/" + nome)}:/content`, {
        method: "PUT", headers: { Authorization: "Bearer " + tok, "Content-Type": arq.type || "application/octet-stream" }, body: await arq.arrayBuffer(),
      });
      const b = await r.json().catch(() => ({}));
      if (!r.ok) return json({ erro: b.error?.message || "O SharePoint recusou o arquivo." }, 502);
      return json({ ok: true, url: b.webUrl, caminho: pasta + "/" + nome });
    }
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    console.error(e);
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
