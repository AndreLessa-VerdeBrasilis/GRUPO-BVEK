// =====================================================================
// CRM Grupo BVEK — função "itau" (Supabase Edge Function) — v138
// Puxa sozinha o extrato da conta corrente do Itaú Empresas (Verde Brasilis)
// pela "API de Extrato Conta Corrente" do Itaú e lança no livro caixa do
// /financeiro (fin_movimentos da conta com integracao = 'itau').
//
// Nada entra duas vezes:
//   • cada lançamento do Itaú tem um código fixo (id) → id_externo "itau:<id>";
//   • o que já estava no livro caixa por OFX/CSV (o OFX do Itaú muda o código a
//     cada download) é reconhecido por dia + valor: a linha do OFX fica como
//     está e só ganha a marca "conferida pela API" (conferido_api_id); a linha
//     da API não é gravada de novo. Só entra o que faltava.
//
// Pedido (POST com JSON):
//   { acao: "testar" }                        → pede o token e lê o extrato de hoje
//   { acao: "sincronizar", inicio?, fim? }    → puxa o extrato do período (AAAA-MM-DD)
//   { acao: "sincronizar", automatico: true } + cabeçalho x-cron-token
//        → agendamento do Supabase (pg_cron, migração v138, a cada 3 horas)
// Quem pode: Administrador logado, ou o agendamento.
//
// Segredos (Supabase → Edge Functions → Secrets) — nunca no repositório:
//   ITAU_CLIENT_ID      → Client ID (planilha "Credencial e Token" do Itaú)
//   ITAU_CLIENT_SECRET  → Client Secret (1ª linha da resposta do envio do CSR)
//   ITAU_CERT           → conteúdo do certificado.crt (texto inteiro)
//   ITAU_KEY            → conteúdo da chave .key gerada junto com o CSR (texto inteiro)
//   ITAU_CONTA          → agência (4) + conta com 7 dígitos (00 + 5) + dígito (1) = 12 números
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-token, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

const URL_TOKEN = "https://sts.itau.com.br/api/oauth/token";
const URL_EXTRATO = "https://account-statement.api.itau.com/account-statement/v1/statements/";
const CLIENT_ID = (Deno.env.get("ITAU_CLIENT_ID") || "").trim();
const CLIENT_SECRET = (Deno.env.get("ITAU_CLIENT_SECRET") || "").trim();
const CONTA = (Deno.env.get("ITAU_CONTA") || "").replace(/\D/g, "");

// o certificado pode ser colado com as quebras de linha, numa linha só ou em base64
function pem(v: string): string {
  let t = (v || "").trim().replace(/\\n/g, "\n");
  if (t && !t.includes("-----BEGIN")) {
    try { t = atob(t.replace(/\s+/g, "")).trim(); } catch { /* não era base64 */ }
  }
  if (t.includes("-----BEGIN") && !/\n/.test(t)) {
    const m = t.match(/^(-----BEGIN [^-]+-----)(.*?)(-----END [^-]+-----)$/s);
    if (m) t = m[1] + "\n" + m[2].trim().replace(/\s+/g, "\n") + "\n" + m[3];
  }
  return t ? t + "\n" : "";
}
const CERT = pem(Deno.env.get("ITAU_CERT") || "");
const KEY = pem(Deno.env.get("ITAU_KEY") || "");

// conexão com certificado (mTLS) — o Itaú exige no token e no extrato
// deno-lint-ignore no-explicit-any
let cliente: any = null;
function conexao() {
  if (cliente) return cliente;
  // deno-lint-ignore no-explicit-any
  const D = Deno as any;
  if (typeof D.createHttpClient !== "function") {
    throw new Error("O servidor do Supabase não aceitou a conexão com certificado (mTLS). Avise o suporte do CRM.");
  }
  cliente = D.createHttpClient({ cert: CERT, key: KEY, certChain: CERT, privateKey: KEY });
  return cliente;
}
// conexão só em HTTP/1.1 (como o curl do Git Bash) — usada no diagnóstico e, se funcionar, guardada
// deno-lint-ignore no-explicit-any
let clienteH1: any = null;
function conexaoH1() {
  if (clienteH1) return clienteH1;
  // deno-lint-ignore no-explicit-any
  const D = Deno as any;
  clienteH1 = D.createHttpClient({ cert: CERT, key: KEY, certChain: CERT, privateKey: KEY, http2: false, http1: true });
  return clienteH1;
}
const usarH1 = (Deno.env.get("ITAU_HTTP1") || "1") !== "0";   // padrão: HTTP/1.1, como o curl que funcionou
const lerJson = (t: string): Linha => { try { return JSON.parse(t); } catch { return {}; } };

let token = "";
async function pegarToken(): Promise<string> {
  if (token) return token;
  const corpo = new URLSearchParams({ grant_type: "client_credentials", client_id: CLIENT_ID, client_secret: CLIENT_SECRET });
  // deno-lint-ignore no-explicit-any
  const r = await fetch(URL_TOKEN, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: corpo.toString(),
    client: conexao(),
  } as any);
  const t = await r.text();
  const d = lerJson(t);
  if (!r.ok || !d.access_token) {
    if (r.status === 400 || r.status === 401) {
      throw new Error(`O Itaú recusou as credenciais (${r.status}). Confira ITAU_CLIENT_ID e ITAU_CLIENT_SECRET. ${String(d.error_description || d.message || d.error || t).slice(0, 200)}`);
    }
    throw new Error(`O Itaú não deu acesso (${r.status}): ${String(d.message || d.error || t || r.statusText).slice(0, 300)}`);
  }
  token = String(d.access_token);
  return token;
}

// v138.4: o Itaú recusa (403) o 1º pedido logo depois de gerar o token e aceita os seguintes —
// no 403, espera e tenta de novo (até 3 vezes) antes de dar erro
let primeiroPedido = true;   // v138.6: só o 1º pedido depois do token é tentado de novo (é ele que o Itaú recusa)
async function chamar(url: string): Promise<Linha> {
  const tentarDeNovo = primeiroPedido;
  primeiroPedido = false;
  for (let i = 0; ; i++) {
    try { return await chamar1(url); }
    catch (e) {
      if ((e as { status?: number }).status !== 403 || !tentarDeNovo || i >= 3) throw e;
      await new Promise((r) => setTimeout(r, 1500 * (i + 1)));
    }
  }
}
async function chamar1(url: string): Promise<Linha> {
  const h: Record<string, string> = {
    Authorization: "Bearer " + (await pegarToken()),
    "x-itau-apikey": CLIENT_ID,
    "x-itau-correlationID": crypto.randomUUID(),
    accept: "application/json",
  };
  // deno-lint-ignore no-explicit-any
  const r = await fetch(url, { method: "GET", headers: h, client: usarH1 ? conexaoH1() : conexao() } as any);
  const t = await r.text();
  const d = lerJson(t);
  if (!r.ok) {
    let msg = String(d.message || d.mensagem || d.error || t.slice(0, 300) || r.statusText);
    const regiao = Deno.env.get("SB_REGION") || "?";
    if (r.status === 403) msg = `o Itaú recusou o pedido do extrato (403). Se o mesmo pedido funciona no Git Bash, o motivo é o servidor estar fora do Brasil: a função precisa rodar na região de São Paulo (sa-east-1; agora rodou em ${regiao}). Se for em sa-east-1 e continuar, confira com o Itaú se os escopos do extrato já foram liberados. Detalhe: ${msg}`;
    else if (r.status === 401) msg = `o Itaú não aceitou o token no extrato (401). Confira se ITAU_CLIENT_ID é o mesmo Client ID do certificado. Detalhe: ${msg}`;
    const e = new Error(`Itaú respondeu ${r.status}: ${msg}`) as Error & { status?: number };
    e.status = r.status;
    throw e;
  }
  return d;
}

// extrato de um período, página por página (o Itaú pagina: pagination.page / total_pages / links.next)
async function extratoDias(de: string, ate: string): Promise<Linha[]> {
  const base = `${URL_EXTRATO}${CONTA}?type=current_account&start_date=${de}&end_date=${ate}`;
  const paginas: Linha[] = [];
  let url = base;
  const vistas = new Set<string>();
  let p0: number | null = null;   // 1ª página = 0 ou 1, conforme o Itaú numerar
  for (let n = 0; n < 300; n++) {
    if (vistas.has(url)) break;
    vistas.add(url);
    const d = await chamar(url);
    paginas.push(d);
    const pg = d.pagination || {};
    const atual = Number(pg.page ?? 0), total = Number(pg.total_pages ?? 1);
    if (p0 === null) p0 = atual;
    const falta = total > 0 && (atual - p0 + 1) < total;
    const prox = pg.links && pg.links.next ? String(pg.links.next) : "";
    if (!falta) break;
    // endereço completo do Itaú (com as datas) ou, senão, o mesmo pedido com a página seguinte
    if (prox && /^https?:\/\//i.test(prox) && /start_date=/.test(prox)) url = prox;
    else url = `${base}&page=${atual + 1}`;
  }
  return paginas;
}

const iso = (d: Date) => d.toISOString().slice(0, 10);
function hojeBR() { return new Date(Date.now() - 3 * 3600 * 1000).toISOString().slice(0, 10); }
function somaDias(s: string, n: number) { const d = new Date(s + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return iso(d); }
const num = (v: unknown) => { const n = Number(String(v ?? "0").replace(",", ".")); return isNaN(n) ? 0 : n; };
const dia = (v: unknown) => { const s = String(v || ""); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(0, 10) : ""; };

// lê a resposta: data[].events[] = lançamentos; data[].balances[] = saldos.
// Item sem código com "number_events" (ex.: "SISPAG SALARIOS") é um pagamento em lote:
// os pagamentos de dentro NÃO vêm separados, então ele entra como um lançamento (igual ao OFX).
function lerResposta(paginas: Linha[]) {
  const eventos: Linha[] = [], saldos: Linha[] = [];
  let lotes = 0;
  for (const d of paginas) {
    const blocos: Linha[] = Array.isArray(d.data) ? d.data : (d.data ? [d.data] : []);
    for (const b of blocos) {
      for (const e of (Array.isArray(b.events) ? b.events : [])) {
        if (!e.id && e.number_events != null) lotes++;
        eventos.push(e);
      }
      for (const s of (Array.isArray(b.balances) ? b.balances : [])) saldos.push(s);
    }
  }
  return { eventos, saldos, lotes };
}

// v138.8: nome do lançamento para juntar grupos: as 2 primeiras palavras, sem acento e sem "(N pagamentos)"
function grupoDesc(t: unknown): string {
  const s = String(t || "").replace(/\(\d+ pagamentos?\)/i, "").normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    .toUpperCase().replace(/[^A-Z ]+/g, " ").trim().split(/\s+/).filter(Boolean);
  return s.slice(0, 2).join(" ");
}

// categoria sugerida (o resto entra "a classificar")
function categoria(texto: string, valor: number): string | null {
  if (/tarifa|\btar\b|anuidade|cesta|pacote de servi|iof\b/i.test(texto)) return "Tarifas bancárias";
  if (valor > 0 && /boleto recebido|cobran[cç]a recebida|liquida[cç][aã]o de cobran|receb.*boleto/i.test(texto)) return "Recebimento de cliente";
  return null;
}

// deno-lint-ignore no-explicit-any
async function sincronizar(adm: any, p: Linha) {
  const { data: contas } = await adm.from("fin_contas").select("*").eq("integracao", "itau").eq("ativo", true).limit(1);
  const conta = contas && contas[0];
  if (!conta) throw new Error("Nenhuma conta com ligação Itaú em Contas bancárias.");
  const hoje = hojeBR();

  // período: o pedido manda; senão, desde 5 dias antes do último lançamento vindo da API
  // (pega o que o banco lança atrasado); na primeira vez, desde o saldo inicial da conta
  let inicio = String(p.inicio || "");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(inicio)) {
    const { data: ult } = await adm.from("fin_movimentos").select("data").eq("conta_id", conta.id)
      .or("origem.eq.itau,conferido_api_id.not.is.null").order("data", { ascending: false }).limit(1);
    if (ult && ult[0]) inicio = somaDias(ult[0].data, -5);
    // primeira vez: só os últimos 30 dias (a conferência desde o começo do controle é feita mês a mês
    // pelo botão "Conferir desde o início" do /financeiro, para não passar do tempo da função)
    else inicio = somaDias(hoje, -30);
  }
  if (conta.data_saldo_inicial && inicio < conta.data_saldo_inicial) inicio = conta.data_saldo_inicial;
  let fim = /^\d{4}-\d{2}-\d{2}$/.test(String(p.fim || "")) ? String(p.fim) : hoje;
  if (fim > hoje) fim = hoje;
  if (inicio > fim) inicio = fim;

  // busca de 30 em 30 dias
  const eventos: Linha[] = [], saldos: Linha[] = [];
  let lotes = 0;
  // v138.6: de 7 em 7 dias, do mais novo para o mais antigo. Bloco recusado (403) → dia a dia;
  // o 1º dia recusado marca o limite do que o Itaú entrega: dali para trás não busca mais.
  let recusadoAte: string | null = null;
  const pega = async (de: string, ate: string) => {
    const r = lerResposta(await extratoDias(de, ate));
    eventos.push(...r.eventos); saldos.push(...r.saldos); lotes += r.lotes;
  };
  const e403 = (e: unknown) => (e as { status?: number }).status === 403;
  for (let ate = fim; ate >= inicio && !recusadoAte; ate = somaDias(ate, -7)) {
    const de = somaDias(ate, -6) > inicio ? somaDias(ate, -6) : inicio;
    try { await pega(de, ate); continue; }
    catch (e) { if (!e403(e)) throw e; }
    for (let d = ate; d >= de; d = somaDias(d, -1)) {
      try { await pega(d, d); }
      catch (e) { if (!e403(e)) throw e; recusadoAte = d; break; }
    }
  }
  if (recusadoAte && recusadoAte === fim) {
    throw Object.assign(new Error(`Itaú respondeu 403: o Itaú recusou o extrato de ${fim.split("-").reverse().join("/")} (403 Forbidden).`), { status: 403 });
  }

  // monta as linhas (o mesmo id pode vir em duas buscas que se encostam).
  // Sem código (pagamento em lote): impressão digital dia + valor + nome + contador, igual a cada busca.
  const porId = new Map<string, Linha>();
  const contaChave: Record<string, number> = {};
  const vistosId = new Set<string>();
  let aplicAut = 0;
  for (const x of eventos) {
    const data = dia(x.date?.accounting) || dia(x.date?.event);
    const valor = Math.round(num(x.amount?.value) * 100) / 100;
    if (!data || !valor || data < inicio || data > fim) continue;
    const lit = x.literal || {};
    const desc = [lit.complete || lit.shortened, lit.complementary].map((s) => String(s || "").trim())
      .filter((s, i, a) => s && a.indexOf(s) === i).join(" — ") || "Lançamento Itaú";
    let id: string;
    if (x.id) {
      id = `itau:${x.id}`;
      if (vistosId.has(id)) continue;
      vistosId.add(id);
    } else {
      const k = `itau:lote:${data}:${valor.toFixed(2)}:${desc.toLowerCase().replace(/[^a-z0-9]+/g, "").slice(0, 40)}`;
      contaChave[k] = (contaChave[k] || 0) + 1;
      id = `${k}#${contaChave[k]}`;
    }
    // v138.8: aplicação automática (RES/APL APLIC AUT) não vem no OFX e o saldo "disponível" do Itaú
    // já conta o dinheiro aplicado; entrar com essas linhas deixaria o livro caixa diferente do extrato.
    if (/\b(RES|APL)\b.*APLIC.*AUT/i.test(desc)) { aplicAut++; continue; }
    const fav = x.counterpart?.name ? String(x.counterpart.name).trim() : null;
    porId.set(id, { id, data, valor, desc: x.number_events != null ? `${desc} (${x.number_events} pagamentos)` : desc, gk: grupoDesc(desc), favorecido: fav, x });
  }
  const linhas = [...porId.values()].sort((a, b) => a.data < b.data ? -1 : a.data > b.data ? 1 : 0);

  // o que já está no livro caixa: linhas da API (id_externo) e linhas do OFX já conferidas (conferido_api_id)
  const ids = linhas.map((l) => l.id);
  const jaTem = new Set<string>();
  for (let i = 0; i < ids.length; i += 300) {
    const pedaco = ids.slice(i, i + 300);
    const a = await adm.from("fin_movimentos").select("id_externo").eq("conta_id", conta.id).in("id_externo", pedaco);
    (a.data || []).forEach((x: Linha) => jaTem.add(x.id_externo));
    const b = await adm.from("fin_movimentos").select("conferido_api_id").eq("conta_id", conta.id).in("conferido_api_id", pedaco);
    (b.data || []).forEach((x: Linha) => jaTem.add(String(x.conferido_api_id).split("|")[0]));
  }
  // grupos já conferidos (lote do Itaú × várias linhas do OFX, ou o contrário)
  const gruposDatas = [...new Set(linhas.map((l) => l.data))];
  if (gruposDatas.length) {
    const g = await adm.from("fin_movimentos").select("conferido_api_id").eq("conta_id", conta.id)
      .like("conferido_api_id", "itau:grp:%").gte("data", gruposDatas[0]).lte("data", gruposDatas[gruposDatas.length - 1]).limit(5000);
    (g.data || []).forEach((x: Linha) => jaTem.add(String(x.conferido_api_id).split("|")[0]));
  }
  const chaveGrupo = (l: Linha) => `itau:grp:${l.data}:${l.gk}`;
  const p1 = (g: string) => String(g || "").split(" ")[0];   // 1ª palavra (ex.: "DA" = débito automático)
  const chaveGrupo1 = (l: Linha) => `itau:grp:${l.data}:${p1(l.gk)}`;
  const faltam = linhas.filter((l) => !jaTem.has(l.id) && !jaTem.has(chaveGrupo(l)) && !jaTem.has(chaveGrupo1(l)));

  // linhas de OFX/CSV ainda não conferidas no período (o OFX do Itaú troca o código a cada download)
  type Livre = { id: string; data: string; valor: number; gk: string; usado: boolean };
  let livres: Livre[] = [];
  if (faltam.length) {
    const { data: arq } = await adm.from("fin_movimentos").select("id,data,valor,descricao")
      .eq("conta_id", conta.id).in("origem", ["ofx", "csv"]).is("conferido_api_id", null).is("substituido_por", null)
      .gte("data", faltam[0].data).lte("data", faltam[faltam.length - 1].data).order("criado_em").limit(5000);
    livres = (arq || []).map((m: Linha) => ({ id: m.id, data: m.data, valor: Math.round(Number(m.valor) * 100) / 100, gk: grupoDesc(m.descricao), usado: false }));
  }
  const marca = async (idMov: string, idApi: string) => {
    const { error } = await adm.from("fin_movimentos")
      .update({ conferido_api_id: idApi, conferido_api_em: new Date().toISOString() }).eq("id", idMov);
    if (error) throw new Error("Não consegui marcar a linha do OFX como conferida: " + error.message);
  };
  let conferidos = 0;
  const diasComArquivo = new Set<string>();
  const sobra: Linha[] = [];
  // 1º: mesmo dia e valor (de preferência com o mesmo nome)
  for (const l of faltam) {
    const c = livres.find((m) => !m.usado && m.data === l.data && m.valor === l.valor && m.gk === l.gk)
      || livres.find((m) => !m.usado && m.data === l.data && m.valor === l.valor);
    if (c) { c.usado = true; await marca(c.id, l.id); conferidos++; diasComArquivo.add(l.data); }
    else sobra.push(l);
  }
  // 2º (v138.8): o Itaú e o OFX agrupam diferente os pagamentos do SISPAG — a API manda os salários
  // num lote só e as transferências uma a uma; o OFX faz o contrário. Mesmo dia + mesmo nome + mesma soma = o mesmo.
  const novosApi: Linha[] = [];
  const grupos = new Map<string, Linha[]>();
  for (const l of sobra) {
    const k = `${l.data}|${l.gk}`;
    if (!grupos.has(k)) grupos.set(k, []);
    grupos.get(k)!.push(l);
  }
  const c2 = (v: number) => Math.round(v * 100);
  for (const [k, ls] of grupos) {
    const [d, gk] = [k.slice(0, 10), k.slice(11)];
    const ofx = gk ? livres.filter((m) => !m.usado && m.data === d && m.gk === gk) : [];
    const somaApi = ls.reduce((t, l) => t + c2(l.valor), 0), somaOfx = ofx.reduce((t, m) => t + c2(m.valor), 0);
    if (ofx.length && somaApi === somaOfx) {
      const chave = chaveGrupo(ls[0]);
      let n = 0;
      for (const m of ofx) { m.usado = true; await marca(m.id, n ? `${chave}|${n + 1}` : chave); n++; }
      conferidos += ls.length; diasComArquivo.add(d);
    } else novosApi.push(...ls);
  }
  // 3º (v139.1): mesmo dia + mesma 1ª palavra + mesma soma. Ex.: o OFX junta os débitos automáticos
  // do dia numa linha "DA" (R$ 785,65) e a API manda "DA TIM" + "DA LIGHT" separados.
  const restoApi: Linha[] = [];
  const grupos1 = new Map<string, Linha[]>();
  for (const l of novosApi) {
    const k = `${l.data}|${p1(l.gk)}`;
    if (!grupos1.has(k)) grupos1.set(k, []);
    grupos1.get(k)!.push(l);
  }
  for (const [k, ls] of grupos1) {
    const [d, w] = [k.slice(0, 10), k.slice(11)];
    const ofx = w ? livres.filter((m) => !m.usado && m.data === d && p1(m.gk) === w) : [];
    const somaApi = ls.reduce((t, l) => t + c2(l.valor), 0), somaOfx = ofx.reduce((t, m) => t + c2(m.valor), 0);
    if (ofx.length && somaApi === somaOfx) {
      const chave = chaveGrupo1(ls[0]);
      let n = 0;
      for (const m of ofx) { m.usado = true; await marca(m.id, n ? `${chave}|${n + 1}` : chave); n++; }
      conferidos += ls.length; diasComArquivo.add(d);
    } else restoApi.push(...ls);
  }
  const novos: Linha[] = [];
  for (const l of restoApi) {
    novos.push({
      conta_id: conta.id,
      data: l.data,
      descricao: l.desc.slice(0, 500),
      valor: l.valor,
      favorecido: l.favorecido,
      categoria: categoria(l.desc, l.valor),
      origem: "itau",
      id_externo: l.id,
      tipo_banco: [l.x.type, l.x.operation].filter(Boolean).join(" · ") || null,
      dados: l.x,
      criado_por: "Itaú (automático)",
    });
  }
  // dias que já tinham OFX e mesmo assim ganharam linha nova: vale conferir
  const { data: diasOfx } = novos.length
    ? await adm.from("fin_movimentos").select("data").eq("conta_id", conta.id).in("origem", ["ofx", "csv"])
      .in("data", [...new Set(novos.map((n) => n.data))])
    : { data: [] };
  const diasOfxSet = new Set((diasOfx || []).map((x: Linha) => x.data));
  const novosEmDiaDeOfx = novos.filter((n) => diasOfxSet.has(n.data)).length;

  let gravados = 0;
  for (let i = 0; i < novos.length; i += 200) {
    const { data, error } = await adm.from("fin_movimentos")
      .upsert(novos.slice(i, i + 200), { onConflict: "conta_id,id_externo", ignoreDuplicates: true }).select("id");
    if (error) throw new Error("Não consegui gravar no livro caixa: " + error.message);
    gravados += (data || []).length;
  }

  // saldo: o saldo do fim do dia mais recente informado pelo Itaú (o "SALDO TOTAL DISPONÍVEL DIA"
  // ou o saldo final do dia). Outros saldos da lista (aplicação, limite, bloqueado) não servem.
  let saldo: number | null = null, saldoDia: string | null = null;
  const tiposSaldo = new Set<string>();
  for (const s of saldos) {
    const nome = [s.type, s.literal?.complete, s.literal?.shortened].map((v) => String(v || "")).join(" ");
    tiposSaldo.add(nome.trim());
    if (!/dispon[ií]vel|final|do dia|total/i.test(nome) || /anterior|limite|bloque|aplica|cheque/i.test(nome)) continue;
    const d = dia(s.date?.event) || dia(s.date?.accounting);
    const v = s.amount?.value;
    if (!d || v == null) continue;
    if (!saldoDia || d >= saldoDia) { saldoDia = d; saldo = Math.round(num(v) * 100) / 100; }
  }
  if (saldo != null && saldoDia) {
    await adm.from("fin_contas").update({ saldo_banco: saldo, saldo_banco_em: saldoDia + "T23:59:00-03:00" }).eq("id", conta.id);
  }

  const resumo = `${inicio} a ${fim}: ${linhas.length} lançamento(s) no Itaú · ${linhas.length - faltam.length + conferidos} já estavam no livro caixa` +
    (conferidos ? ` (${conferidos} conferido(s) com o OFX agora)` : "") + ` · ${gravados} incluído(s)` +
    (novosEmDiaDeOfx ? ` — ${novosEmDiaDeOfx} em dia(s) que já tinham OFX: confira` : "") +
    (saldo != null ? ` · saldo R$ ${saldo.toFixed(2).replace(".", ",")} em ${saldoDia!.split("-").reverse().join("/")}` : "") +
    (lotes ? ` · ${lotes} pagamento(s) em lote (ex.: SISPAG)` : "") +
    (aplicAut ? ` · ${aplicAut} movimento(s) da aplicação automática ignorado(s) (não vêm no OFX)` : "") +
    (recusadoAte ? ` · o Itaú não entrega extrato de ${recusadoAte.split("-").reverse().join("/")} para trás (vale o OFX)` : "");
  await adm.from("fin_config").update({ itau_ultima_sync: new Date().toISOString(), itau_ultimo_erro: null, itau_ultimo_resumo: resumo, atualizado_em: new Date().toISOString() }).eq("id", 1);
  return { ok: true, inicio, fim, recusado_ate: recusadoAte, lidos: linhas.length, ja_estavam: linhas.length - faltam.length, aplic_aut: aplicAut, conferidos, novos: gravados, novos_em_dia_de_ofx: novosEmDiaDeOfx, saldo, saldo_dia: saldoDia, tipos_saldo: [...tiposSaldo], resumo };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  let automatico = false;
  try {
    const p = await req.json().catch(() => ({}));
    if (p.acao !== "testar" && p.acao !== "sincronizar") return json({ erro: "Ação desconhecida." }, 400);
    // quem pode: o agendamento (x-cron-token) ou o Administrador logado (desde a v125 o /financeiro é só dele)
    const tokenCron = req.headers.get("x-cron-token") || "";
    if (tokenCron) {
      const { data: seg } = await adm.from("fin_segredos").select("token_cron").eq("id", 1).maybeSingle();
      if (!seg || seg.token_cron !== tokenCron) return json({ erro: "Sem permissão." }, 403);
      automatico = true;
      const { data: cfg } = await adm.from("fin_config").select("itau_ativo").eq("id", 1).maybeSingle();
      if (cfg && cfg.itau_ativo === false) return json({ ok: true, pulado: "Busca automática desligada." });
    } else {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: { user }, error } = await adm.auth.getUser(jwt);
      if (error || !user) return json({ erro: "Sessão inválida. Saia e entre de novo." }, 401);
      const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
      if (!perfil || perfil.ativo === false || perfil.perfil !== "administrador") {
        return json({ erro: "Só o Administrador usa o Sistema Financeiro." }, 403);
      }
    }
    const falta = [!CLIENT_ID && "ITAU_CLIENT_ID", !CLIENT_SECRET && "ITAU_CLIENT_SECRET", !CERT && "ITAU_CERT", !KEY && "ITAU_KEY", !CONTA && "ITAU_CONTA"].filter(Boolean);
    if (falta.length) {
      const msg = `Falta ligar o Itaú: cadastre no Supabase (Edge Functions → Secrets) ${falta.join(", ")}. Passo a passo em Contas bancárias → Ligação com o Itaú.`;
      if (automatico) await adm.from("fin_config").update({ itau_ultimo_erro: msg }).eq("id", 1);
      return json({ erro: msg }, 400);
    }
    if (CONTA.length !== 12) {
      return json({ erro: `ITAU_CONTA precisa ter 12 números: agência (4) + 00 + conta (5) + dígito (1). Hoje tem ${CONTA.length}.` }, 400);
    }
    if (p.acao === "testar") {
      const h = hojeBR();
      try {
        await extratoDias(somaDias(h, -7), h);
      } catch (e) {
        if ((e as { status?: number }).status !== 403) throw e;
        // 403: tenta as diferenças em relação ao teste do Git Bash e diz qual funciona
        const tentativas: Linha[] = [];
        const tenta = async (nome: string, h1: boolean, de: string, ate: string, semAccept = false) => {
          const url = `${URL_EXTRATO}${CONTA}?type=current_account&start_date=${de}&end_date=${ate}`;
          const hd: Record<string, string> = { Authorization: "Bearer " + (await pegarToken()), "x-itau-apikey": CLIENT_ID, "x-itau-correlationID": crypto.randomUUID() };
          if (!semAccept) hd.accept = "application/json";
          try {
            // deno-lint-ignore no-explicit-any
            const r = await fetch(url, { method: "GET", headers: hd, client: h1 ? conexaoH1() : conexao() } as any);
            const t = await r.text();
            tentativas.push({ nome, status: r.status, detalhe: r.ok ? "ok" : t.slice(0, 120) });
            return r.ok;
          } catch (x) { tentativas.push({ nome, status: 0, detalhe: String((x as Error).message).slice(0, 120) }); return false; }
        };
        const ontem = somaDias(h, -1);
        const h1ok = await tenta("HTTP/1.1, últimos 7 dias", true, somaDias(h, -7), h);
        const datasOk = await tenta("HTTP/1.1, até ontem", true, somaDias(h, -8), ontem);
        await tenta("HTTP/2, até ontem, sem accept", false, somaDias(h, -8), ontem, true);
        const certo = tentativas.find((x) => x.status === 200);
        return json({
          ok: !!certo,
          diagnostico: true,
          conta_final: CONTA.slice(-4),
          conta_digitos: CONTA.length,
          regiao: Deno.env.get("SB_REGION") || null,
          tentativas,
          conclusao: certo ? `Funcionou com: ${certo.nome}.` + (h1ok ? "" : datasOk ? " O Itaú não aceita a data de hoje no fim do período: avise o suporte do CRM para ajustar." : " Avise o suporte do CRM qual forma funcionou.")
            : `O Itaú recusou todas as formas. Confira se o segredo ITAU_CONTA (termina em ${CONTA.slice(-4)}) é exatamente o mesmo número de 12 dígitos que deu certo no Git Bash e se ITAU_CLIENT_ID é o da mesma credencial.`,
        });
      }
      const r = lerResposta(await extratoDias(somaDias(h, -7), h));
      await adm.from("fin_config").update({ itau_ultimo_erro: null }).eq("id", 1);
      return json({ ok: true, lancamentos_7_dias: r.eventos.length, conta_final: CONTA.slice(-4), regiao: Deno.env.get("SB_REGION") || null });
    }
    return json(await sincronizar(adm, p));
  } catch (e) {
    let msg = String((e as Error).message || e);
    if (/certificate|tls|handshake|pem|private key|alert/i.test(msg)) {
      msg = "O Itaú não aceitou o certificado (mTLS). Confira se ITAU_CERT tem o conteúdo do certificado.crt e ITAU_KEY o da chave .key gerada junto com o CSR, e se o certificado não venceu. Detalhe: " + msg.slice(0, 200);
    }
    try { await adm.from("fin_config").update({ itau_ultimo_erro: msg, atualizado_em: new Date().toISOString() }).eq("id", 1); } catch { /* sem config */ }
    return json({ erro: msg }, 500);
  }
});
