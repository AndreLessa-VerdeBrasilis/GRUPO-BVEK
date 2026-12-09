// =====================================================================
// CRM Grupo BVEK — função "ler-documento" (Supabase Edge Function) — v111 / v114
// Lê com IA (Claude) um boleto, nota fiscal, recibo, cupom ou comprovante
// (foto ou PDF) e devolve os campos para preencher o lançamento no
// Sistema Financeiro (/financeiro): valor, vencimento, favorecido, categoria…
// Nada é gravado aqui: quem confere e salva é a pessoa, na tela.
//
// Pedido (POST com JSON), Administrador ou Administrativo logado:
//   { bucket: "financeiro" | "whatsapp", caminho, categorias: [nomes] }
//   ou { arquivo_base64, mime, nome, categorias }
//
// v114: { pre_id } lê o arquivo do pré-lançamento, GRAVA o que a IA leu nele
// e, se quem mandou é o dono do cartão, já põe a compra em Saídas e cartões
// (public.bvek_fin_pre_cartao). Chamado pelo CRM e pelo whatsapp-webhook
// (este com a chave de serviço, logo que a foto chega).
//
// Segredo: ANTHROPIC_API_KEY (o mesmo da leitura de propostas).
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.8.0";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

function base64(buf: ArrayBuffer): string {
  const b = new Uint8Array(buf);
  let s = "";
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000));
  return btoa(s);
}
function extrairJson(t: string): Linha {
  const i = t.indexOf("{"), f = t.lastIndexOf("}");
  if (i < 0 || f <= i) throw new Error("sem JSON");
  return JSON.parse(t.slice(i, f + 1));
}
const num = (v: unknown) => { const n = Number(v); return isFinite(n) ? Math.round(n * 100) / 100 : null; };
const data = (v: unknown) => (typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : null);

const SISTEMA = `Você lê documentos financeiros brasileiros (boleto, nota fiscal de serviço ou de produto, cupom fiscal, recibo, fatura, comprovante de Pix/TED/pagamento) recebidos pela Verde Brasilis, empresa do Grupo BVEK (Rio de Janeiro) de jardinagem, áreas verdes, obras e manutenção.
Extraia os dados para lançar no controle financeiro. Regras:
- tipo: "pagar" quando a Verde Brasilis / Grupo BVEK paga (é a tomadora/compradora/pagadora); "receber" quando ela recebe (é a prestadora/emitente que vai receber). Na dúvida, "pagar".
- valor: o valor a pagar ou recebido, em reais (número com ponto decimal). Em nota com retenções, "valor" é o líquido e "valor_bruto" o total dos serviços; liste as retenções (ISS, INSS, IR, CSLL, PIS, COFINS ou "CSRF") com o valor de cada uma.
- datas no formato AAAA-MM-DD: emissão, vencimento (boleto/fatura) e pagamento (só se o documento comprovar que já foi pago, como comprovante de Pix, recibo quitado ou cupom).
- ja_pago: true se for comprovante, recibo ou cupom de algo já pago; false para boleto, fatura ou nota a vencer.
- favorecido: nome de quem recebe o dinheiro (se tipo "pagar") ou de quem paga (se "receber"); cnpj_cpf só números.
- categoria: escolha EXATAMENTE um nome da lista de categorias informada; se nenhuma servir, "".
- descricao: curta e clara (ex.: "Combustível — Posto Ipiranga", "Boleto aluguel do escritório dez/2026").
- linha_digitavel: a do boleto, só números. numero_documento: número da nota/recibo/boleto.
- forma: como foi pago, se o documento mostrar (cupom com "cartão de crédito/débito" = "cartao"). cartao_final: os 4 últimos números do cartão, só se aparecerem impressos (ex.: "**** 1234"); senão "".
- Não invente: campo que não aparece no documento fica "" ou null. Se o arquivo não for um documento financeiro, responda {"nao_e_documento": true}.
Responda SOMENTE com um objeto JSON com os campos: tipo, descricao, favorecido, cnpj_cpf, valor, valor_bruto, retencoes [{tipo, valor}], data_emissao, vencimento, data_pagamento, ja_pago, competencia (AAAA-MM-01 do mês do serviço, se houver), numero_documento, linha_digitavel, forma (pix, boleto, cartao, dinheiro, transferencia ou ""), cartao_final, categoria, observacoes, confianca ("alta", "media" ou "baixa").`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    // v114: chamada interna (whatsapp-webhook) com a chave de serviço
    const interno = !!jwt && jwt === Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!interno) {
      const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
      if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo." }, 401);
      const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
      if (!perfil || perfil.ativo === false || !["administrador", "administrativo"].includes(perfil.perfil)) {
        return json({ erro: "Só o Administrador e o Administrativo usam o Financeiro." }, 403);
      }
    }
    const chave = Deno.env.get("ANTHROPIC_API_KEY");
    if (!chave) return json({ erro: "Falta configurar a leitura por IA: cadastre o segredo ANTHROPIC_API_KEY nas Edge Functions do Supabase." }, 500);

    const p = await req.json().catch(() => ({}));
    // v114: pré-lançamento — o arquivo, a legenda e as categorias vêm do banco
    let pre: Linha | null = null;
    if (p.pre_id) {
      const { data } = await adm.from("fin_prelancamentos").select("id,bucket,arquivo,mime,nome_arquivo,texto,situacao").eq("id", String(p.pre_id)).maybeSingle();
      if (!data || !data.arquivo) return json({ erro: "Pré-lançamento sem arquivo." }, 404);
      pre = data;
      p.bucket = data.bucket; p.caminho = data.arquivo; p.mime = p.mime || data.mime; p.nome = p.nome || data.nome_arquivo;
      p.legenda = p.legenda || data.texto;
      if (!Array.isArray(p.categorias) || !p.categorias.length) {
        const { data: cs } = await adm.from("fin_categorias").select("nome").eq("ativo", true).order("ordem");
        p.categorias = (cs || []).map((c: Linha) => c.nome);
      }
    } else if (interno) return json({ erro: "Informe o pré-lançamento." }, 400);
    const falhou = async (erro: string, status: number) => {
      if (pre) await adm.from("fin_prelancamentos").update({ ia_erro: erro.slice(0, 300) }).eq("id", pre.id);
      return json({ erro }, status);
    };
    let b64 = "", mime = String(p.mime || ""), nome = String(p.nome || "");
    if (p.bucket && p.caminho) {
      if (!["financeiro", "whatsapp"].includes(p.bucket)) return json({ erro: "Pasta não permitida." }, 400);
      if (p.bucket === "whatsapp") {
        // da pasta do WhatsApp só os arquivos que viraram pré-lançamento
        const { data: pre } = await adm.from("fin_prelancamentos").select("id").eq("bucket", "whatsapp").eq("arquivo", p.caminho).limit(1);
        if (!pre || !pre.length) return json({ erro: "Arquivo não encontrado nos pré-lançamentos." }, 403);
      }
      const { data: arq, error } = await adm.storage.from(p.bucket).download(String(p.caminho));
      if (error || !arq) return await falhou("Não consegui abrir o arquivo: " + (error?.message || ""), 404);
      b64 = base64(await arq.arrayBuffer());
      mime = mime || arq.type || "";
      nome = nome || String(p.caminho).split("/").pop() || "";
    } else if (typeof p.arquivo_base64 === "string") {
      b64 = p.arquivo_base64.replace(/^data:[^,]*,/, "").replace(/\s+/g, "");
    } else return json({ erro: "Envie o arquivo." }, 400);
    if (!mime) mime = /\.pdf$/i.test(nome) ? "application/pdf" : /\.png$/i.test(nome) ? "image/png" : "image/jpeg";
    if (b64.length > 30_000_000) return await falhou("Arquivo grande demais para ler (máx. ~20 MB).", 413);

    // deno-lint-ignore no-explicit-any
    const conteudo: any[] = [];
    if (/pdf/i.test(mime)) conteudo.push({ type: "document", source: { type: "base64", media_type: "application/pdf", data: b64 } });
    else if (/^image\/(jpeg|png|gif|webp)$/i.test(mime)) conteudo.push({ type: "image", source: { type: "base64", media_type: mime.toLowerCase(), data: b64 } });
    else return await falhou("Formato não aceito (" + mime + "). Envie foto (JPG/PNG) ou PDF.", 415);
    const cats: string[] = Array.isArray(p.categorias) ? p.categorias.map(String).slice(0, 200) : [];
    conteudo.push({ type: "text", text: `Categorias permitidas:\n${cats.join("\n") || "(nenhuma)"}\n\n${p.legenda ? "Mensagem de quem enviou: " + String(p.legenda).slice(0, 500) + "\n\n" : ""}Extraia os dados deste documento.` });

    const client = new Anthropic({ apiKey: chave });
    const msg = await client.messages.create({
      model: "claude-sonnet-5-5",
      max_tokens: 2000,
      system: SISTEMA,
      messages: [{ role: "user", content: conteudo }],
    });
    if (msg.stop_reason === "refusal") return await falhou("A IA recusou ler este arquivo. Preencha à mão.", 422);
    // deno-lint-ignore no-explicit-any
    const texto = (msg.content as any[]).filter((c) => c.type === "text").map((c) => c.text).join("\n");
    let o: Linha;
    try { o = extrairJson(texto); } catch { return await falhou("A IA não devolveu os dados. Tente outra foto, mais nítida.", 422); }
    if (o.nao_e_documento) {
      if (pre) await adm.from("fin_prelancamentos").update({ ia: { nao_e_documento: true }, ia_em: new Date().toISOString(), ia_erro: null }).eq("id", pre.id);
      return json({ ok: true, nao_e_documento: true });
    }
    const r = {
      tipo: o.tipo === "receber" ? "receber" : "pagar",
      descricao: String(o.descricao || "").slice(0, 300),
      favorecido: String(o.favorecido || "").slice(0, 200),
      cnpj_cpf: String(o.cnpj_cpf || "").replace(/\D/g, ""),
      valor: num(o.valor),
      valor_bruto: num(o.valor_bruto),
      retencoes: Array.isArray(o.retencoes) ? o.retencoes.map((x: Linha) => ({ tipo: String(x.tipo || "").slice(0, 20), valor: num(x.valor) })).filter((x: Linha) => x.tipo && x.valor) : [],
      data_emissao: data(o.data_emissao), vencimento: data(o.vencimento), data_pagamento: data(o.data_pagamento), competencia: data(o.competencia),
      ja_pago: !!o.ja_pago,
      numero_documento: String(o.numero_documento || "").slice(0, 60),
      linha_digitavel: String(o.linha_digitavel || "").replace(/\D/g, ""),
      forma: String(o.forma || ""),
      cartao_final: String(o.cartao_final || "").replace(/\D/g, "").slice(-4),
      categoria: cats.includes(String(o.categoria || "")) ? String(o.categoria) : "",
      observacoes: String(o.observacoes || "").slice(0, 500),
      confianca: ["alta", "media", "baixa"].includes(o.confianca) ? o.confianca : "media",
    };
    if (pre) {
      // grava o que leu e, se for compra no cartão de quem mandou, põe em Saídas e cartões
      await adm.from("fin_prelancamentos").update({ ia: r, ia_em: new Date().toISOString(), ia_erro: null }).eq("id", pre.id);
      let cartao: Linha | null = null;
      if (pre.situacao === "pendente" && p.automatico !== false) {
        const { data: rc, error: ec } = await adm.rpc("bvek_fin_pre_cartao", { p_pre: pre.id });
        cartao = ec ? { ok: false, motivo: ec.message } : rc;
      }
      return json({ ok: true, dados: r, cartao });
    }
    return json({ ok: true, dados: r });
  } catch (e) {
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
