// =====================================================================
// CRM Grupo BVEK — função "pedidos-email" (Supabase Edge Function) — v80, notas v151
// Lê as caixas de e-mail cadastradas em Contratos → Notas e pedidos →
// Captura no e-mail (tabela pedidos_config) e transforma em "Pedido do
// cliente — a classificar" todo e-mail cujo ASSUNTO ou TEXTO tenha uma
// das palavras-chave (ordem de compra, pedido de compra, purchase order…)
// ou, no assunto, uma sigla com número (OC 1234, PC-4500123, PO#789…).
// Os anexos (PDF, planilha, Word, XML, imagem) vão para a pasta privada
// "pedidos". O mesmo e-mail nunca entra duas vezes (internetMessageId).
// E-mails de domínios internos (ignorar_dominios) são ignorados.
//
// v151 — NOTAS FISCAIS que a nossa equipe manda ao cliente: nas caixas de
// "caixas" e "caixas_notas", e-mail de domínio interno com o XML da NFS-e
// (padrão nacional ou ABRASF) emitida por um CNPJ nosso vai para notas_email,
// com o PDF e o XML na pasta "portal". O banco registra a nota sozinho quando a
// ordem de compra leva a um contrato só (bvek_notas_email_tentar); senão ela fica
// a conferir. Sem a migração v151 esta parte simplesmente não roda.
//
// Usa os MESMOS segredos dos outros e-mails do CRM:
//   MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET
// O aplicativo do Microsoft 365 precisa da permissão de aplicativo
// Mail.Read (Microsoft Graph) com consentimento do administrador.
//
// Pedido (POST com JSON):
//   { acao: "buscar" }                       → Administrador logado
//   { acao: "buscar", automatico: true }     + cabeçalho x-cron-token (agendamento)
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const G = "https://graph.microsoft.com/v1.0";
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

const semAcento = (s: string) => String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "");
const normal = (s: string) => semAcento(s).toLowerCase().replace(/\s+/g, " ");
const escRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const GENERICOS = new Set(["gmail.com", "hotmail.com", "outlook.com", "live.com", "yahoo.com", "yahoo.com.br", "icloud.com", "uol.com.br", "bol.com.br", "terra.com.br", "globo.com", "msn.com"]);
// siglas só contam no ASSUNTO e com número: "OC 1234", "PC-4500123", "PO#789", "AF nº 55"
const SIGLAS = /\b(OC|OS|PC|PO|OF|AF|AC|RC|RQ)\s*(?:n[º°o]?\.?|nr\.?|#|:|-)?\s*(\d[\d.\-\/]{2,})/i;
const NOME_SIGLA: Record<string, string> = {
  OC: "Ordem de compra", OS: "Ordem de serviço", PC: "Pedido de compra", PO: "Purchase order", OF: "Ordem de fornecimento",
  AF: "Autorização de fornecimento", AC: "Autorização de compra", RC: "Requisição de compra", RQ: "Requisição",
};
const TIPOS_ANEXO = /\.(pdf|xlsx?|xlsm|csv|docx?|xml|png|jpe?g|webp|heic|zip|msg|eml)$/i;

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
async function graph(tok: string, url: string): Promise<Linha> {
  const r = await fetch(url.startsWith("http") ? url : G + url, {
    headers: { Authorization: "Bearer " + tok, Prefer: 'outlook.body-content-type="text"' },
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) {
    const m = d?.error?.message || r.status;
    if (r.status === 403 || /Access is denied|Authorization_RequestDenied|ErrorAccessDenied/i.test(String(m)))
      throw new Error("O aplicativo do Microsoft 365 não tem a permissão Mail.Read (ver o LEIA-ME da função pedidos-email).");
    throw new Error("Microsoft 365: " + m);
  }
  return d;
}

// o que tem de pedido no e-mail? devolve o tipo e o número (quando dá para achar)
function analisar(assunto: string, texto: string, palavras: string[]): { tipo: string; numero: string | null } | null {
  const a = normal(assunto), t = normal(texto).slice(0, 20000);
  // as palavras mais longas primeiro ("pedido de compra" antes de "requisição")
  const ord = [...palavras].map((p) => [p, normal(p)] as const).filter(([, n]) => n.length >= 4).sort((x, y) => y[1].length - x[1].length);
  for (const [orig, n] of ord) {
    const re = new RegExp("(^|[^a-z0-9])" + escRe(n) + "([^a-z0-9]|$)");
    const noAssunto = re.test(a);
    if (!noAssunto && !re.test(t)) continue;
    const fonte = noAssunto ? a : t, i = fonte.search(re);
    const depois = fonte.slice(i + n.length + 1, i + n.length + 60);
    const m = depois.match(/^\W{0,3}(?:n[ºo°]?\.?|numero|nr\.?|no\.?|#)?\s*[:\-]?\s*([a-z0-9][a-z0-9\-\/.]*\d[a-z0-9\-\/]*)/i);
    const tipo = orig.charAt(0).toUpperCase() + orig.slice(1);
    return { tipo, numero: m ? m[1].toUpperCase().replace(/[.\-\/]+$/, "") : (assunto.match(/\b\d{4,}\b/) || [null])[0] };
  }
  const s = assunto.match(SIGLAS);
  if (s) return { tipo: NOME_SIGLA[s[1].toUpperCase()] || s[1].toUpperCase(), numero: s[2].replace(/[.\-\/]+$/, "") };
  return null;
}

// ---------------------------------------------------------------- v151: notas
const digitos = (s: unknown) => String(s || "").replace(/\D/g, "");
const desescapar = (s: string) => s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'")
  .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d))).replace(/&amp;/g, "&");
function bloco(xml: string, tags: string[]): string | null {
  for (const t of tags) { const m = xml.match(new RegExp(`<(?:[\\w.-]+:)?${t}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[\\w.-]+:)?${t}>`)); if (m) return m[1]; }
  return null;
}
const campo = (xml: string | null, tags: string[]) => { const v = xml ? bloco(xml, tags) : null; return v == null ? null : desescapar(v).trim() || null; };
const numero = (v: string | null) => (v == null || !isFinite(Number(v.replace(",", "."))) ? null : Number(v.replace(",", ".")));
// NFS-e nacional (nfse.gov.br) e ABRASF (Nota Carioca). null = não é uma NFS-e de verdade
export function lerNfse(xml: string): Linha | null {
  const inf = bloco(xml, ["infNFSe", "InfNfse"]);
  if (!inf || campo(xml, ["tpAmb"]) === "2") return null; // tpAmb 2 = ambiente de teste da prefeitura
  const antesDaDps = inf.split(/<(?:[\w.-]+:)?DPS[\s>]/)[0];
  const prest = bloco(inf, ["emit", "PrestadorServico", "Prestador", "prest"]), toma = bloco(inf, ["toma", "TomadorServico", "Tomador"]);
  const num = campo(antesDaDps, ["nNFSe", "Numero"]), valor = numero(campo(inf, ["vServ", "ValorServicos"]));
  const prestador_doc = digitos(campo(prest, ["CNPJ", "Cnpj"]));
  if (!num || valor == null || !prestador_doc) return null;
  const id = (xml.match(/<(?:[\w.-]+:)?infNFSe[^>]*\sId="(?:NFS)?([^"]+)"/) || [])[1] || null, codigo = campo(antesDaDps, ["CodigoVerificacao"]);
  const dia = (v: string | null) => (v && /^\d{4}-\d{2}-\d{2}/.test(v) ? v.slice(0, 10) : null);
  return {
    chave: id && id.length > 30 ? id : `${prestador_doc}-${num}-${codigo || ""}`, numero: num, serie: campo(inf, ["serie", "Serie"]), codigo,
    emissao: dia(campo(inf, ["dhEmi", "DataEmissao", "dhProc"])), competencia: dia(campo(inf, ["dCompet", "Competencia"])),
    valor, valor_liquido: numero(campo(inf, ["vLiq", "ValorLiquidoNfse"])), descricao: campo(inf, ["xDescServ", "Discriminacao"]),
    prestador_doc, tomador_doc: digitos(campo(toma, ["CNPJ", "Cnpj", "CPF", "Cpf"])) || null, tomador_nome: campo(toma, ["xNome", "RazaoSocial"]),
  };
}
// número da ordem de compra: primeiro o assunto, depois a descrição da nota
export function acharOC(assunto: string, descricao: string): { oc: string | null; numeros: string[] } {
  const re = /(?:ordem\s+de\s+(?:compra|servico|fornecimento)|autorizacao\s+de\s+(?:compra|fornecimento)|pedido(?:\s+de\s+compra)?|purchase\s+order|\b(?:OC|PC|PO|OF|AF))\W{0,6}(?:padrao\W{1,3})?(?:n(?:umero|ro?)?\W{0,4})?(\d[\d.\-\/]{2,}\d)/i;
  const a = semAcento(assunto), d = semAcento(descricao);
  const oc = (a.match(re) || d.match(re) || [])[1] || null;
  const numeros = new Set<string>();
  // só números "de pedido": sem CNPJ, conta, data nem valor em dinheiro
  for (const t of [a, d]) for (const m of t.matchAll(/(?<![\d.,\/-])\d{4,12}(?![\d]|[.,\/-]\d)/g)) numeros.add(m[0]);
  if (oc) numeros.add(digitos(oc));
  return { oc, numeros: [...numeros] };
}

async function buscarNotas(adm: ReturnType<typeof createClient>, inicio: number): Promise<Linha> {
  const { data: cfg } = await adm.from("pedidos_config").select("*").eq("id", 1).maybeSingle();
  if (!cfg || !Array.isArray(cfg.caixas_notas)) return { novas: 0 }; // falta a migração v151
  const limpar = (l: string[]) => (l || []).map((c) => String(c).trim().toLowerCase()).filter(Boolean);
  const caixas = [...new Set([...limpar(cfg.caixas), ...limpar(cfg.caixas_notas)])];
  if (!caixas.length) return { novas: 0 };
  const internos = new Set([...limpar(cfg.ignorar_dominios), ...caixas.map((c) => c.split("@")[1])]);
  const { data: emps } = await adm.from("empresas").select("cnpj");
  const nossos = new Set((emps || []).map((e: Linha) => digitos(e.cnpj)).filter((c) => c.length === 14));
  const tok = await tokenM365(Deno.env.get("MS_TENANT_ID")!, Deno.env.get("MS_CLIENT_ID")!, Deno.env.get("MS_CLIENT_SECRET")!);
  const lidas: Record<string, string> = { ...(cfg.notas_lidas || {}) }, erros: string[] = [], achadas: string[] = [];
  let novas = 0;
  for (const caixa of caixas) {
    const u = `/users/${encodeURIComponent(caixa)}/messages`;
    const desde = lidas[caixa] ? new Date(new Date(lidas[caixa]).getTime() - 2 * 3600000) : new Date(Date.now() - Number(cfg.dias_primeira || 30) * 86400000);
    let url: string | null = `${u}?$filter=${encodeURIComponent(`receivedDateTime ge ${desde.toISOString()} and hasAttachments eq true`)}` +
      `&$orderby=receivedDateTime asc&$top=50&$select=id,internetMessageId,subject,from,receivedDateTime,webLink,isDraft`;
    let visto = desde.toISOString(), completo = true;
    const comeco = new Date().toISOString();
    try {
      while (url) {
        const pg: Linha = await graph(tok, url);
        for (const m of (pg.value || []) as Linha[]) {
          if (Date.now() - inicio > 100000) { completo = false; break; }
          const de = String(m.from?.emailAddress?.address || "").toLowerCase();
          if (!m.isDraft && internos.has(de.split("@")[1] || "")) {
            const at = await graph(tok, `${u}/${m.id}/attachments?$select=id,name,contentType,size,isInline`);
            const anexos = ((at.value || []) as Linha[]).filter((a) => a["@odata.type"] === "#microsoft.graph.fileAttachment" && Number(a.size || 0) < 10 * 1024 * 1024);
            const baixar = async (a: Linha) => Uint8Array.from(atob((await graph(tok, `${u}/${m.id}/attachments/${a.id}`)).contentBytes || ""), (c) => c.charCodeAt(0));
            const semExt = (n: string) => String(n || "").replace(/\.[^.]+$/, "").toLowerCase();
            const xmls = anexos.filter((a) => /\.xml$/i.test(a.name || "")), pdfs = anexos.filter((a) => /\.pdf$/i.test(a.name || ""));
            for (const ax of xmls) {
              const bin = await baixar(ax), nota = lerNfse(new TextDecoder().decode(bin));
              if (!nota || !nossos.has(nota.prestador_doc)) continue;
              const { data: ja } = await adm.from("notas_email").select("id").eq("chave", nota.chave).maybeSingle();
              if (ja) continue;
              const pasta = `email/${String(nota.chave).replace(/[^\w-]/g, "_")}`;
              const guardar = async (b: Uint8Array, nome: string, tipo: string) => {
                const r = await adm.storage.from("portal").upload(`${pasta}/${nome}`, b, { contentType: tipo, upsert: true });
                if (r.error) { erros.push(`arquivo da nota ${nota.numero}: ${r.error.message}`); return null; }
                return `${pasta}/${nome}`;
              };
              const ap = pdfs.find((p) => semExt(p.name) === semExt(ax.name)) || (pdfs.length === 1 && xmls.length === 1 ? pdfs[0] : null);
              const xml_caminho = await guardar(bin, `NF_${nota.numero}.xml`.replace(/[^\w.]/g, "_"), "application/xml");
              const pdf_caminho = ap ? await guardar(await baixar(ap), `NF_${nota.numero}.pdf`.replace(/[^\w.]/g, "_"), "application/pdf") : null;
              const { error } = await adm.from("notas_email").insert({
                ...nota, ...acharOC(String(m.subject || ""), String(nota.descricao || "")), xml_caminho, pdf_caminho,
                email_id: m.internetMessageId, email_caixa: caixa, email_de: de, email_assunto: m.subject || null, email_data: m.receivedDateTime || null, email_link: m.webLink || null,
              });
              if (error) { if (!/duplicate|unique/i.test(error.message)) erros.push(error.message); continue; }
              novas++; achadas.push(`Nota ${nota.numero} — ${nota.tomador_nome || ""}`);
            }
          }
          if (m.receivedDateTime) visto = m.receivedDateTime;
        }
        if (!completo) break;
        url = pg["@odata.nextLink"] || null;
      }
      lidas[caixa] = completo ? comeco : visto;
    } catch (e) { erros.push(`${caixa}: ${(e as Error).message}`); lidas[caixa] = visto; }
  }
  const t = await adm.rpc("bvek_notas_email_tentar");
  if (t.error) erros.push(t.error.message);
  const resumo = `${novas} nota(s) nova(s)${t.data ? ` · ${t.data} registrada(s) sozinha(s)` : ""}${erros.length ? ` · ${erros.length} erro(s) — ${erros[0]}` : ""}`;
  await adm.from("pedidos_config").update({ notas_lidas: lidas, notas_resultado: resumo }).eq("id", 1);
  return { novas, registradas: t.data || 0, erros, achadas, resumo };
}

async function buscar(adm: ReturnType<typeof createClient>, inicio: number) {
  const { data: cfg, error: ec } = await adm.from("pedidos_config").select("*").eq("id", 1).maybeSingle();
  if (ec || !cfg) throw new Error("Rode a migração v80 no Supabase (falta a tabela pedidos_config).");
  const caixas: string[] = (cfg.caixas || []).map((c: string) => String(c).trim().toLowerCase()).filter(Boolean);
  if (!caixas.length) throw new Error("Cadastre ao menos uma caixa de e-mail em Contratos → Notas e pedidos → Captura no e-mail.");
  const palavras: string[] = (cfg.palavras || []).filter(Boolean);
  const ignorar = new Set<string>([...(cfg.ignorar_dominios || []), ...caixas.map((c) => c.split("@")[1])].map((d: string) => String(d).toLowerCase().trim()).filter(Boolean));
  const tenant = Deno.env.get("MS_TENANT_ID"), clientId = Deno.env.get("MS_CLIENT_ID"), segredo = Deno.env.get("MS_CLIENT_SECRET");
  if (!tenant || !clientId || !segredo) throw new Error("Faltam os segredos do Microsoft 365 (MS_TENANT_ID, MS_CLIENT_ID, MS_CLIENT_SECRET).");
  const tok = await tokenM365(tenant, clientId, segredo);

  // de onde começar: última busca − 2 h (folga), ou N dias na primeira vez
  const desde = cfg.ultima_busca
    ? new Date(new Date(cfg.ultima_busca).getTime() - 2 * 3600000)
    : new Date(Date.now() - Number(cfg.dias_primeira || 30) * 86400000);
  let ate = new Date().toISOString(), cortou = false, ultimoVisto = desde.toISOString();

  // clientes pelos e-mails dos contatos (e-mail exato e, se não for genérico, o domínio)
  const { data: contatos } = await adm.from("contatos").select("cliente_id,email").not("email", "is", null);
  const porEmail = new Map<string, string>(), porDominio = new Map<string, Set<string>>();
  (contatos || []).forEach((c: Linha) => {
    String(c.email || "").toLowerCase().split(/[;,\s]+/).filter((e) => e.includes("@")).forEach((e) => {
      if (!c.cliente_id) return;
      porEmail.set(e, c.cliente_id);
      const d = e.split("@")[1];
      if (d && !GENERICOS.has(d)) { const s = porDominio.get(d) || new Set(); s.add(c.cliente_id); porDominio.set(d, s); }
    });
  });
  const { data: projs } = await adm.from("projetos").select("id,cliente_id,status");
  const ativosDo = (cli: string) => (projs || []).filter((p: Linha) => p.cliente_id === cli && !["Concluído", "Cancelado"].includes(p.status));

  let lidos = 0, novos = 0;
  const erros: string[] = [], achados: string[] = [];
  for (const caixa of caixas) {
    let url: string | null = `/users/${encodeURIComponent(caixa)}/messages?$filter=${encodeURIComponent(`receivedDateTime ge ${desde.toISOString()}`)}` +
      `&$orderby=receivedDateTime asc&$top=50&$select=id,internetMessageId,subject,from,receivedDateTime,body,webLink,hasAttachments,isDraft`;
    try {
      while (url) {
        if (Date.now() - inicio > 45000) { cortou = true; break; }
        const pg = await graph(tok, url);
        const msgs: Linha[] = pg.value || [];
        const ids = msgs.map((m) => m.internetMessageId).filter(Boolean);
        const { data: ja } = ids.length ? await adm.from("pedidos_cliente").select("email_id").in("email_id", ids) : { data: [] };
        const jaTem = new Set((ja || []).map((x: Linha) => x.email_id));
        for (const m of msgs) {
          if (Date.now() - inicio > 45000) { cortou = true; break; }
          lidos++;
          if (m.receivedDateTime) ultimoVisto = m.receivedDateTime;
          if (m.isDraft || !m.internetMessageId || jaTem.has(m.internetMessageId)) continue;
          const de = String(m.from?.emailAddress?.address || "").toLowerCase(), dom = de.split("@")[1] || "";
          if (!de || ignorar.has(dom)) continue;
          const corpo = String(m.body?.content || "");
          const r = analisar(String(m.subject || ""), corpo, palavras);
          if (!r) continue;
          // cliente: e-mail exato do contato, ou o domínio de um cliente só
          let cliente_id: string | null = porEmail.get(de) || null;
          if (!cliente_id && porDominio.get(dom)?.size === 1) cliente_id = [...porDominio.get(dom)!][0];
          // v151: resposta ("RE:") da mesma conversa, com o mesmo número, não vira outro pedido
          if (r.numero && digitos(r.numero).length >= 4 && /^\s*(re|res|enc|fw|fwd)\s*:/i.test(String(m.subject || ""))) {
            const { data: igual } = await adm.from("pedidos_cliente").select("id").eq("numero", r.numero).neq("situacao", "descartado").ilike("email_de", `%@${dom}`).limit(1);
            if (igual && igual.length) continue;
          }
          const ativos = cliente_id ? ativosDo(cliente_id) : [];
          const id = crypto.randomUUID();
          // anexos (sem as imagens da assinatura)
          const arquivos: Linha[] = [];
          if (m.hasAttachments) {
            try {
              const at = await graph(tok, `/users/${encodeURIComponent(caixa)}/messages/${m.id}/attachments?$select=id,name,contentType,size,isInline`);
              for (const a of (at.value || []) as Linha[]) {
                if (a.isInline || a["@odata.type"] !== "#microsoft.graph.fileAttachment") continue;
                if (!TIPOS_ANEXO.test(String(a.name || "")) || Number(a.size || 0) > 20 * 1024 * 1024) continue;
                const full = await graph(tok, `/users/${encodeURIComponent(caixa)}/messages/${m.id}/attachments/${a.id}`);
                const bin = Uint8Array.from(atob(full.contentBytes || ""), (c) => c.charCodeAt(0));
                const limpo = semAcento(String(a.name)).replace(/[^\w.\- ]+/g, "_").replace(/\s+/g, " ").trim() || "anexo";
                const caminho = `${id}/${limpo}`;
                const up = await adm.storage.from("pedidos").upload(caminho, bin, { contentType: a.contentType || "application/octet-stream", upsert: true });
                if (!up.error) arquivos.push({ caminho, nome: a.name, tamanho: a.size });
              }
            } catch (e) { erros.push(`anexo de "${m.subject}": ${(e as Error).message}`); }
          }
          const { error } = await adm.from("pedidos_cliente").insert({
            id, situacao: "a_classificar", origem: "email", tipo: r.tipo, numero: r.numero,
            data_pedido: String(m.receivedDateTime || "").slice(0, 10) || null,
            cliente_id, projeto_id: ativos.length === 1 ? ativos[0].id : null,
            email_id: m.internetMessageId, email_caixa: caixa, email_de: de, email_de_nome: m.from?.emailAddress?.name || null,
            email_assunto: m.subject || null, email_data: m.receivedDateTime || null,
            email_trecho: corpo.replace(/\s+/g, " ").trim().slice(0, 1500) || null, email_link: m.webLink || null,
            arquivos, criado_por: "Captura no e-mail",
          });
          if (error) { if (!/duplicate|unique/i.test(error.message)) erros.push(error.message); continue; }
          novos++; achados.push(`${r.tipo}${r.numero ? " " + r.numero : ""} — ${m.from?.emailAddress?.name || de}`);
        }
        if (cortou) break;
        url = pg["@odata.nextLink"] || null;
      }
    } catch (e) { erros.push(`${caixa}: ${(e as Error).message}`); }
    if (cortou) break;
  }
  if (cortou) ate = ultimoVisto;
  const resumo = `${novos} pedido(s) novo(s) · ${lidos} e-mail(s) lido(s)${cortou ? " · continua na próxima busca" : ""}${erros.length ? " · " + erros.length + " erro(s)" : ""}`;
  // só avança a data se não deu erro geral (senão a próxima busca tenta de novo)
  const upd: Linha = { ultimo_resultado: resumo + (erros.length ? " — " + erros[0] : ""), atualizado_em: new Date().toISOString() };
  if (!(erros.length && !lidos)) upd.ultima_busca = ate;
  await adm.from("pedidos_config").update(upd).eq("id", 1);
  return { novos, lidos, cortou, erros, achados, resumo };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const inicio = Date.now();
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const p = await req.json().catch(() => ({}));
    if (p.acao !== "buscar") return json({ erro: "Ação desconhecida." }, 400);
    const tokenCron = req.headers.get("x-cron-token") || "";
    if (tokenCron) {
      const { data: cfg } = await adm.from("pedidos_config").select("token_cron").eq("id", 1).maybeSingle();
      if (!cfg || cfg.token_cron !== tokenCron) return json({ erro: "Sem permissão." }, 403);
    } else {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: { user }, error } = await adm.auth.getUser(jwt);
      if (error || !user) return json({ erro: "Sessão inválida. Saia e entre de novo no CRM." }, 401);
      const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
      if (!perfil || perfil.ativo === false || perfil.perfil !== "administrador") return json({ erro: "Só o Administrador busca os pedidos no e-mail." }, 403);
    }
    // v151: as notas são uma leitura à parte — erro num lado não segura o outro
    let ped: Linha = {}, erroPed: string | null = null, notas: Linha = {};
    try { ped = await buscar(adm, inicio); } catch (e) { erroPed = String((e as Error).message || e); }
    try { notas = await buscarNotas(adm, inicio); } catch (e) { notas = { novas: 0, erros: [String((e as Error).message || e)] }; }
    if (erroPed && !notas.resumo) return json({ erro: erroPed }, 500);
    return json({ ...ped, resumo: ped.resumo || erroPed, notas });
  } catch (e) {
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
