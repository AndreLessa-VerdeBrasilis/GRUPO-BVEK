// =====================================================================
// CRM Grupo BVEK — função "asaas" (Supabase Edge Function) — v110
// Puxa sozinha o extrato e o saldo da conta ASAAS da Verde Brasilis para o
// Sistema Financeiro (/financeiro): cada movimentação vira uma linha do
// livro caixa (tabela fin_movimentos) da conta com integracao = 'asaas'.
// A mesma movimentação nunca entra duas vezes (id do ASAAS em id_externo).
//
// Pedido (POST com JSON):
//   { acao: "testar" }                          → confere a chave e devolve o saldo
//   { acao: "sincronizar", inicio?, fim? }      → puxa o extrato do período (AAAA-MM-DD)
//   { acao: "sincronizar", automatico: true } + cabeçalho x-cron-token
//        → agendamento do Supabase (pg_cron, migração v110, a cada 3 horas)
// Quem pode: Administrador ou Administrativo logado, ou o agendamento.
//
// Segredos (Supabase → Edge Functions → Secrets):
//   ASAAS_API_KEY  → chave da API gerada no ASAAS (Integrações → Chaves de API)
//   ASAAS_URL      → opcional; padrão https://api.asaas.com/v3
//                    (teste: https://api-sandbox.asaas.com/v3)
// A chave nunca vai para o repositório nem para o navegador.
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

const BASE = (Deno.env.get("ASAAS_URL") || "https://api.asaas.com/v3").replace(/\/+$/, "");
const CHAVE = Deno.env.get("ASAAS_API_KEY") || "";

// nomes em português dos tipos de movimentação do ASAAS
const TIPOS: Record<string, string> = {
  PAYMENT_RECEIVED: "Cobrança recebida",
  PAYMENT_FEE: "Taxa da cobrança",
  PAYMENT_REVERSAL: "Estorno de cobrança",
  PAYMENT_REFUND_CANCELLED: "Estorno cancelado",
  PAYMENT_CHARGEBACK_REVERSAL: "Chargeback",
  PAYMENT_DUNNING_CANCELLED: "Negativação cancelada",
  PAYMENT_DUNNING_RECEIVED_FEE: "Taxa de negativação",
  PAYMENT_SMS_NOTIFICATION_FEE: "Taxa de aviso por SMS",
  PAYMENT_MESSAGING_NOTIFICATION_FEE: "Taxa de aviso por mensagem",
  PAYMENT_INSTANT_TEXT_MESSAGE_FEE: "Taxa de aviso por WhatsApp",
  PAYMENT_CUSTOMER_PROTECTION_FEE: "Taxa de proteção",
  TRANSFER: "Transferência",
  TRANSFER_FEE: "Tarifa de transferência",
  TRANSFER_REVERSAL: "Transferência devolvida",
  BILL_PAYMENT: "Pagamento de conta",
  BILL_PAYMENT_FEE: "Tarifa de pagamento de conta",
  BILL_PAYMENT_CANCELLED: "Pagamento de conta cancelado",
  BILL_PAYMENT_REFUNDED: "Pagamento de conta devolvido",
  PIX_TRANSACTION_DEBIT: "Pix enviado",
  PIX_TRANSACTION_DEBIT_FEE: "Tarifa do Pix",
  PIX_TRANSACTION_CREDIT: "Pix recebido",
  PIX_TRANSACTION_CREDIT_FEE: "Tarifa do Pix recebido",
  PIX_TRANSACTION_CREDIT_REFUND: "Pix devolvido",
  PIX_TRANSACTION_DEBIT_REFUND: "Pix enviado devolvido",
  ASAAS_CARD_BILL_PAYMENT: "Pagamento da fatura do cartão ASAAS",
  ASAAS_CARD_RECHARGE: "Recarga do cartão ASAAS",
  ASAAS_CARD_TRANSACTION: "Compra no cartão ASAAS",
  CREDIT: "Crédito",
  DEBIT: "Débito",
  INTERNAL_TRANSFER_CREDIT: "Transferência recebida (Asaas)",
  INTERNAL_TRANSFER_DEBIT: "Transferência enviada (Asaas)",
  RECEIVABLE_ANTICIPATION_GROSS_CREDIT: "Antecipação",
  RECEIVABLE_ANTICIPATION_DEBIT: "Baixa de antecipação",
  RECEIVABLE_ANTICIPATION_FEE: "Taxa de antecipação",
  INVOICE_FEE: "Taxa de nota fiscal",
  MOBILE_PHONE_RECHARGE: "Recarga de celular",
  REFUND_REQUEST_FEE: "Taxa de estorno",
  CONTRACTUAL_EFFECT_SETTLEMENT: "Liquidação de recebíveis",
  CONTRACTUAL_EFFECT_SETTLEMENT_REVERSAL: "Liquidação de recebíveis desfeita",
};
// categoria sugerida (o resto entra "a classificar")
function categoria(tipo: string, valor: number): string | null {
  if (/_FEE$/.test(tipo)) return "Tarifas bancárias";
  if (tipo === "PAYMENT_RECEIVED" || (tipo === "PIX_TRANSACTION_CREDIT" && valor > 0)) return "Recebimento de cliente";
  if (tipo === "RECEIVABLE_ANTICIPATION_GROSS_CREDIT") return "Antecipação de recebíveis";
  return null;
}

async function asaas(caminho: string): Promise<Linha> {
  const r = await fetch(BASE + caminho, {
    method: "GET",
    headers: { access_token: CHAVE, accept: "application/json", "User-Agent": "GRUPO-BVEK-CRM" },
  });
  const t = await r.text();
  let d: Linha = {};
  try { d = JSON.parse(t); } catch { /* resposta não é JSON */ }
  if (!r.ok) {
    const msg = (d.errors && d.errors[0] && d.errors[0].description) || t.slice(0, 300) || r.statusText;
    if (r.status === 401) throw new Error("O ASAAS recusou a chave (ASAAS_API_KEY). Gere uma chave nova no ASAAS e salve de novo nos segredos do Supabase.");
    throw new Error(`ASAAS respondeu ${r.status}: ${msg}`);
  }
  return d;
}

const iso = (d: Date) => d.toISOString().slice(0, 10);
function diasAtras(n: number) { const d = new Date(); d.setDate(d.getDate() - n); return iso(d); }

// nome do cliente da cobrança (para a descrição ficar clara); guarda o que já buscou
const cacheCli: Record<string, string> = {};
async function nomeDaCobranca(paymentId: string): Promise<string> {
  try {
    const p = await asaas(`/payments/${encodeURIComponent(paymentId)}`);
    let nome = "";
    if (p.customer) {
      if (!(p.customer in cacheCli)) {
        const c = await asaas(`/customers/${encodeURIComponent(p.customer)}`).catch(() => ({} as Linha));
        cacheCli[p.customer] = String(c.name || c.company || "");
      }
      nome = cacheCli[p.customer];
    }
    return [nome, p.description ? String(p.description) : ""].filter(Boolean).join(" · ");
  } catch {
    return "";
  }
}

// deno-lint-ignore no-explicit-any
async function sincronizar(adm: any, p: Linha) {
  const { data: contas } = await adm.from("fin_contas").select("*").eq("integracao", "asaas").eq("ativo", true).limit(1);
  const conta = contas && contas[0];
  if (!conta) throw new Error("Nenhuma conta com ligação ASAAS em Contas bancárias.");

  // período: o pedido manda; senão, desde 5 dias antes do último lançamento do ASAAS
  // (pega o que o ASAAS lançou atrasado), senão desde o saldo inicial, senão 60 dias
  let inicio = String(p.inicio || "");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(inicio)) {
    const { data: ult } = await adm.from("fin_movimentos").select("data").eq("conta_id", conta.id).eq("origem", "asaas")
      .order("data", { ascending: false }).limit(1);
    if (ult && ult[0]) { const d = new Date(ult[0].data + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() - 5); inicio = iso(d); }
    else inicio = conta.data_saldo_inicial || diasAtras(60);
  }
  const fim = /^\d{4}-\d{2}-\d{2}$/.test(String(p.fim || "")) ? String(p.fim) : iso(new Date());

  // extrato, de 100 em 100
  const itens: Linha[] = [];
  for (let offset = 0; offset < 20000; offset += 100) {
    const r = await asaas(`/financialTransactions?startDate=${inicio}&finishDate=${fim}&limit=100&offset=${offset}`);
    const lista: Linha[] = Array.isArray(r.data) ? r.data : [];
    itens.push(...lista);
    if (!r.hasMore || !lista.length) break;
  }

  // o que já está no livro caixa
  const ids = itens.map((x) => String(x.id)).filter(Boolean);
  const jaTem = new Set<string>();
  for (let i = 0; i < ids.length; i += 500) {
    const { data } = await adm.from("fin_movimentos").select("id_externo").eq("conta_id", conta.id).in("id_externo", ids.slice(i, i + 500));
    (data || []).forEach((x: Linha) => jaTem.add(x.id_externo));
  }

  const novos: Linha[] = [];
  let buscasNome = 0;
  for (const x of itens) {
    const id = String(x.id || "");
    if (!id || jaTem.has(id)) continue;
    const valor = Number(x.value || 0);
    const tipo = String(x.type || "");
    let desc = String(x.description || "").trim() || TIPOS[tipo] || tipo || "Movimentação ASAAS";
    // cobrança recebida: põe o nome do cliente (até 60 por vez, para não demorar)
    if (x.paymentId && tipo === "PAYMENT_RECEIVED" && buscasNome < 60) {
      buscasNome++;
      const nome = await nomeDaCobranca(String(x.paymentId));
      if (nome && !desc.toLowerCase().includes(nome.toLowerCase())) desc = `${desc} — ${nome}`;
    }
    novos.push({
      conta_id: conta.id,
      data: String(x.date || fim).slice(0, 10),
      descricao: desc.slice(0, 500),
      valor,
      categoria: categoria(tipo, valor),
      origem: "asaas",
      id_externo: id,
      tipo_banco: tipo || null,
      saldo_banco: x.balance != null ? Number(x.balance) : null,
      dados: x,
      criado_por: "ASAAS (automático)",
    });
  }
  let gravados = 0;
  for (let i = 0; i < novos.length; i += 200) {
    const { data, error } = await adm.from("fin_movimentos")
      .upsert(novos.slice(i, i + 200), { onConflict: "conta_id,id_externo", ignoreDuplicates: true }).select("id");
    if (error) throw new Error("Não consegui gravar no livro caixa: " + error.message);
    gravados += (data || []).length;
  }

  // saldo atual da conta no ASAAS
  let saldo: number | null = null;
  try { const b = await asaas("/finance/balance"); saldo = b.balance != null ? Number(b.balance) : null; } catch { /* segue sem o saldo */ }
  if (saldo != null) await adm.from("fin_contas").update({ saldo_banco: saldo, saldo_banco_em: new Date().toISOString() }).eq("id", conta.id);

  const resumo = `${inicio} a ${fim}: ${itens.length} movimentação(ões) no ASAAS, ${gravados} nova(s) no livro caixa` +
    (saldo != null ? ` · saldo R$ ${saldo.toFixed(2).replace(".", ",")}` : "");
  await adm.from("fin_config").update({ asaas_ultima_sync: new Date().toISOString(), asaas_ultimo_erro: null, asaas_ultimo_resumo: resumo, atualizado_em: new Date().toISOString() }).eq("id", 1);
  return { ok: true, inicio, fim, lidos: itens.length, novos: gravados, saldo, resumo };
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
      const { data: cfg } = await adm.from("fin_config").select("asaas_ativo").eq("id", 1).maybeSingle();
      if (cfg && cfg.asaas_ativo === false) return json({ ok: true, pulado: "Busca automática desligada." });
    } else {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: { user }, error } = await adm.auth.getUser(jwt);
      if (error || !user) return json({ erro: "Sessão inválida. Saia e entre de novo." }, 401);
      const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
      if (!perfil || perfil.ativo === false || !["administrador", "administrativo"].includes(perfil.perfil)) {
        return json({ erro: "Só o Administrador e o Administrativo usam o Financeiro." }, 403);
      }
    }
    if (!CHAVE) {
      const msg = "Falta a chave do ASAAS: cadastre o segredo ASAAS_API_KEY no Supabase (Edge Functions → Secrets).";
      if (automatico) await adm.from("fin_config").update({ asaas_ultimo_erro: msg }).eq("id", 1);
      return json({ erro: msg }, 400);
    }
    if (p.acao === "testar") {
      const b = await asaas("/finance/balance");
      return json({ ok: true, saldo: b.balance != null ? Number(b.balance) : null, ambiente: BASE.includes("sandbox") ? "teste" : "produção" });
    }
    return json(await sincronizar(adm, p));
  } catch (e) {
    const msg = String((e as Error).message || e);
    try { await adm.from("fin_config").update({ asaas_ultimo_erro: msg, atualizado_em: new Date().toISOString() }).eq("id", 1); } catch { /* sem config */ }
    return json({ erro: msg }, 500);
  }
});
