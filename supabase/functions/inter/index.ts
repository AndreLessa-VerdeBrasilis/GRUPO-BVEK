// =====================================================================
// CRM Grupo BVEK — função "inter" (Supabase Edge Function) — v124
// Puxa sozinha o extrato e o saldo da conta do Banco Inter (Verde Brasilis)
// para o Sistema Financeiro (/financeiro): cada movimentação vira uma linha do
// livro caixa (fin_movimentos) da conta com integracao = 'inter'.
// A mesma movimentação nunca entra duas vezes (id do Inter em id_externo).
// Depois de gravar, o banco liga sozinho os débitos automáticos "a confirmar"
// (gatilho fin_movimentos_liga_debitos, migração v124).
//
// Pedido (POST com JSON):
//   { acao: "testar" }                          → confere as credenciais e devolve o saldo
//   { acao: "sincronizar", inicio?, fim? }      → puxa o extrato do período (AAAA-MM-DD)
//   { acao: "sincronizar", automatico: true } + cabeçalho x-cron-token
//        → agendamento do Supabase (pg_cron, migração v124, a cada 3 horas)
// Quem pode: Administrador ou Administrativo logado, ou o agendamento.
//
// Segredos (Supabase → Edge Functions → Secrets) — nunca no repositório:
//   INTER_CLIENT_ID      → Client ID da integração criada no Internet Banking do Inter
//   INTER_CLIENT_SECRET  → Client Secret da mesma integração
//   INTER_CERT           → conteúdo do arquivo .crt (certificado) — texto inteiro
//   INTER_KEY            → conteúdo do arquivo .key (chave do certificado) — texto inteiro
//   INTER_CONTA          → opcional: número da conta corrente (só se a integração tiver mais de uma conta)
//   INTER_URL            → opcional; padrão https://cdpj.partners.bancointer.com.br
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

const BASE = (Deno.env.get("INTER_URL") || "https://cdpj.partners.bancointer.com.br").replace(/\/+$/, "");
const CLIENT_ID = Deno.env.get("INTER_CLIENT_ID") || "";
const CLIENT_SECRET = Deno.env.get("INTER_CLIENT_SECRET") || "";
const CONTA = (Deno.env.get("INTER_CONTA") || "").replace(/\D/g, "");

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
const CERT = pem(Deno.env.get("INTER_CERT") || "");
const KEY = pem(Deno.env.get("INTER_KEY") || "");

// conexão com certificado (mTLS) — o Inter exige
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

let token = "";
async function pegarToken(): Promise<string> {
  if (token) return token;
  const corpo = new URLSearchParams({
    client_id: CLIENT_ID, client_secret: CLIENT_SECRET, grant_type: "client_credentials", scope: "extrato.read",
  });
  // deno-lint-ignore no-explicit-any
  const r = await fetch(BASE + "/oauth/v2/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: corpo.toString(),
    client: conexao(),
  } as any);
  const t = await r.text();
  let d: Linha = {};
  try { d = JSON.parse(t); } catch { /* não é JSON */ }
  if (!r.ok || !d.access_token) {
    if (r.status === 401 || r.status === 400) {
      throw new Error(`O Inter recusou as credenciais (${r.status}). Confira o Client ID e o Client Secret e se a integração tem a permissão "Consultar extrato e saldo". ${(d.error_description || d.title || d.detail || t).toString().slice(0, 200)}`);
    }
    throw new Error(`O Inter não deu acesso (${r.status}): ${(d.title || d.detail || t || r.statusText).toString().slice(0, 300)}`);
  }
  token = String(d.access_token);
  return token;
}

async function inter(caminho: string): Promise<Linha> {
  const h: Record<string, string> = { Authorization: "Bearer " + (await pegarToken()), accept: "application/json" };
  if (CONTA) h["x-conta-corrente"] = CONTA;
  // deno-lint-ignore no-explicit-any
  const r = await fetch(BASE + caminho, { method: "GET", headers: h, client: conexao() } as any);
  const t = await r.text();
  let d: Linha = {};
  try { d = JSON.parse(t); } catch { /* não é JSON */ }
  if (!r.ok) {
    const msg = (d.title || d.detail || (d.violacoes && JSON.stringify(d.violacoes)) || t.slice(0, 300) || r.statusText);
    const e = new Error(`Inter respondeu ${r.status}: ${msg}`) as Error & { status?: number };
    e.status = r.status;
    throw e;
  }
  return d;
}

const iso = (d: Date) => d.toISOString().slice(0, 10);
function diasAtras(n: number) { const d = new Date(); d.setDate(d.getDate() - n); return iso(d); }
function somaDias(s: string, n: number) { const d = new Date(s + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return iso(d); }
const num = (v: unknown) => { const n = Number(String(v ?? "0").replace(",", ".")); return isNaN(n) ? 0 : n; };

// extrato de um período (até 89 dias por vez): o "completo" traz o id de cada movimentação;
// se a integração não tiver acesso a ele, usa o simples (o id vira uma impressão digital da linha)
async function extratoPeriodo(de: string, ate: string): Promise<Linha[]> {
  const out: Linha[] = [];
  try {
    for (let pagina = 0; pagina < 200; pagina++) {
      const r = await inter(`/banking/v2/extrato/completo?dataInicio=${de}&dataFim=${ate}&pagina=${pagina}&tamanhoPagina=1000`);
      const lista: Linha[] = Array.isArray(r.transacoes) ? r.transacoes : [];
      out.push(...lista.map((x) => ({ ...x, _completo: true })));
      const total = Number(r.totalPaginas ?? 1);
      if (r.ultimaPagina === true || !lista.length || pagina + 1 >= total) break;
    }
    return out;
  } catch (e) {
    const st = (e as { status?: number }).status;
    if (st !== 403 && st !== 404) throw e;
  }
  const r = await inter(`/banking/v2/extrato?dataInicio=${de}&dataFim=${ate}`);
  return Array.isArray(r.transacoes) ? r.transacoes : [];
}

// categoria sugerida (o resto entra "a classificar")
function categoria(texto: string, valor: number): string | null {
  if (/tarifa|anuidade|mensalidade do pacote|iof/i.test(texto)) return "Tarifas bancárias";
  if (valor > 0 && /boleto recebido|cobran[cç]a recebida|recebimento de boleto/i.test(texto)) return "Recebimento de cliente";
  return null;
}

// deno-lint-ignore no-explicit-any
async function sincronizar(adm: any, p: Linha) {
  const { data: contas } = await adm.from("fin_contas").select("*").eq("integracao", "inter").eq("ativo", true).limit(1);
  const conta = contas && contas[0];
  if (!conta) throw new Error("Nenhuma conta com ligação Inter em Contas bancárias.");

  // período: o pedido manda; senão, desde 5 dias antes do último lançamento do Inter
  // (pega o que o banco lançou atrasado), senão desde o saldo inicial, senão 60 dias
  let inicio = String(p.inicio || "");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(inicio)) {
    const { data: ult } = await adm.from("fin_movimentos").select("data").eq("conta_id", conta.id).eq("origem", "inter")
      .order("data", { ascending: false }).limit(1);
    if (ult && ult[0]) inicio = somaDias(ult[0].data, -5);
    else {
      // primeira busca: se o extrato já entrou por OFX/CSV, começa no dia seguinte ao último importado (não repete)
      const { data: arq } = await adm.from("fin_movimentos").select("data").eq("conta_id", conta.id).in("origem", ["ofx", "csv"])
        .order("data", { ascending: false }).limit(1);
      if (arq && arq[0]) inicio = somaDias(arq[0].data, 1);
      else inicio = conta.data_saldo_inicial || diasAtras(60);
    }
  }
  const fim = /^\d{4}-\d{2}-\d{2}$/.test(String(p.fim || "")) ? String(p.fim) : iso(new Date());

  const itens: Linha[] = [];
  for (let de = inicio; de <= fim; de = somaDias(de, 89)) {
    const ate = somaDias(de, 88) < fim ? somaDias(de, 88) : fim;
    itens.push(...(await extratoPeriodo(de, ate)));
  }

  // monta as linhas; sem id do banco, a impressão digital leva um contador (duas linhas iguais no mesmo dia)
  const vistos: Record<string, number> = {};
  const linhas = itens.map((x) => {
    const data = String(x.dataTransacao || x.dataEntrada || x.dataInclusao || fim).slice(0, 10);
    const bruto = Math.abs(num(x.valor));
    const valor = String(x.tipoOperacao || "").toUpperCase() === "D" ? -bruto : bruto;
    const desc = [x.titulo, x.descricao].map((s) => String(s || "").trim()).filter((s, i, a) => s && a.indexOf(s) === i).join(" — ")
      || String(x.tipoTransacao || "Movimentação Inter");
    let id = x.idTransacao ? `inter:${x.idTransacao}` : "";
    if (!id) {
      const base = `inter:${data}:${valor.toFixed(2)}:${desc.toLowerCase().replace(/\s+/g, " ").slice(0, 80)}`;
      vistos[base] = (vistos[base] || 0) + 1;
      id = `${base}#${vistos[base]}`;
    }
    return { data, valor, desc, id, x };
  }).filter((l) => l.valor !== 0);

  // o que já está no livro caixa
  const ids = linhas.map((l) => l.id);
  const jaTem = new Set<string>();
  for (let i = 0; i < ids.length; i += 300) {
    const { data } = await adm.from("fin_movimentos").select("id_externo").eq("conta_id", conta.id).in("id_externo", ids.slice(i, i + 300));
    (data || []).forEach((x: Linha) => jaTem.add(x.id_externo));
  }
  const novos = linhas.filter((l) => !jaTem.has(l.id)).map((l) => ({
    conta_id: conta.id,
    data: l.data,
    descricao: l.desc.slice(0, 500),
    valor: Math.round(l.valor * 100) / 100,
    categoria: categoria(l.desc, l.valor),
    origem: "inter",
    id_externo: l.id,
    tipo_banco: l.x.tipoTransacao ? String(l.x.tipoTransacao) : null,
    dados: l.x,
    criado_por: "Inter (automático)",
  }));
  let gravados = 0;
  for (let i = 0; i < novos.length; i += 200) {
    const { data, error } = await adm.from("fin_movimentos")
      .upsert(novos.slice(i, i + 200), { onConflict: "conta_id,id_externo", ignoreDuplicates: true }).select("id");
    if (error) throw new Error("Não consegui gravar no livro caixa: " + error.message);
    gravados += (data || []).length;
  }

  // saldo atual
  let saldo: number | null = null;
  try { const b = await inter("/banking/v2/saldo"); saldo = b.disponivel != null ? num(b.disponivel) : null; } catch { /* segue sem o saldo */ }
  if (saldo != null) await adm.from("fin_contas").update({ saldo_banco: saldo, saldo_banco_em: new Date().toISOString() }).eq("id", conta.id);

  const resumo = `${inicio} a ${fim}: ${linhas.length} movimentação(ões) no Inter, ${gravados} nova(s) no livro caixa` +
    (saldo != null ? ` · saldo R$ ${saldo.toFixed(2).replace(".", ",")}` : "");
  await adm.from("fin_config").update({ inter_ultima_sync: new Date().toISOString(), inter_ultimo_erro: null, inter_ultimo_resumo: resumo, atualizado_em: new Date().toISOString() }).eq("id", 1);
  return { ok: true, inicio, fim, lidos: linhas.length, novos: gravados, saldo, resumo };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  let automatico = false;
  try {
    const p = await req.json().catch(() => ({}));
    if (p.acao !== "testar" && p.acao !== "sincronizar") return json({ erro: "Ação desconhecida." }, 400);
    // quem pode: o agendamento (x-cron-token) ou Administrador/Administrativo logado
    const tokenCron = req.headers.get("x-cron-token") || "";
    if (tokenCron) {
      const { data: seg } = await adm.from("fin_segredos").select("token_cron").eq("id", 1).maybeSingle();
      if (!seg || seg.token_cron !== tokenCron) return json({ erro: "Sem permissão." }, 403);
      automatico = true;
      const { data: cfg } = await adm.from("fin_config").select("inter_ativo").eq("id", 1).maybeSingle();
      if (cfg && cfg.inter_ativo === false) return json({ ok: true, pulado: "Busca automática desligada." });
    } else {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: { user }, error } = await adm.auth.getUser(jwt);
      if (error || !user) return json({ erro: "Sessão inválida. Saia e entre de novo." }, 401);
      const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
      if (!perfil || perfil.ativo === false || !["administrador", "administrativo"].includes(perfil.perfil)) {
        return json({ erro: "Só o Administrador e o Administrativo usam o Financeiro." }, 403);
      }
    }
    const falta = [!CLIENT_ID && "INTER_CLIENT_ID", !CLIENT_SECRET && "INTER_CLIENT_SECRET", !CERT && "INTER_CERT", !KEY && "INTER_KEY"].filter(Boolean);
    if (falta.length) {
      const msg = `Falta ligar o Inter: cadastre no Supabase (Edge Functions → Secrets) ${falta.join(", ")}. Passo a passo em Contas bancárias → Ligação com o Inter.`;
      if (automatico) await adm.from("fin_config").update({ inter_ultimo_erro: msg }).eq("id", 1);
      return json({ erro: msg }, 400);
    }
    if (p.acao === "testar") {
      const b = await inter("/banking/v2/saldo");
      return json({ ok: true, saldo: b.disponivel != null ? num(b.disponivel) : null, ambiente: BASE.includes("sandbox") || BASE.includes("uatinter") ? "teste" : "produção" });
    }
    return json(await sincronizar(adm, p));
  } catch (e) {
    let msg = String((e as Error).message || e);
    if (/certificate|tls|handshake|pem|private key/i.test(msg)) {
      msg = "O Inter não aceitou o certificado (mTLS). Confira se INTER_CERT tem o conteúdo do arquivo .crt e INTER_KEY o do arquivo .key, da MESMA integração, e se não venceram. Detalhe: " + msg.slice(0, 200);
    }
    try { await adm.from("fin_config").update({ inter_ultimo_erro: msg, atualizado_em: new Date().toISOString() }).eq("id", 1); } catch { /* sem config */ }
    return json({ erro: msg }, 500);
  }
});
