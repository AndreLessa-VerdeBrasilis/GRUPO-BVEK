// =====================================================================
// CRM Grupo BVEK — função "sinapi" (Supabase Edge Function) — v115
// Busca na Caixa o pacote mensal da SINAPI (formato XLSX) para o CRM ler.
// A leitura do Excel e a gravação no banco são feitas pelo CRM, no navegador
// de quem está logado (a função só faz a ponte com o site da Caixa, que não
// deixa o navegador baixar direto).
//
// Pedido (POST com JSON), Administrador ou Administrativo logado:
//   { acao: "verificar" }            → { mes: "AAAA-MM", url } (o mais novo publicado)
//   { acao: "baixar", mes: "AAAA-MM" } → o arquivo .zip (application/zip)
//
// Endereço da Caixa (relatórios a partir de 2025):
//   https://www.caixa.gov.br/Downloads/sinapi-relatorios-mensais/SINAPI-AAAA-MM-formato-xlsx.zip
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const URL_CAIXA = (mes: string) =>
  `https://www.caixa.gov.br/Downloads/sinapi-relatorios-mensais/SINAPI-${mes}-formato-xlsx.zip`;
const NAVEGADOR = { "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) CRM-GrupoBVEK" };

function mesesParaTras(n: number): string[] {
  const d = new Date();
  const r: string[] = [];
  for (let i = 0; i < n; i++) {
    const x = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() - i, 1));
    r.push(`${x.getUTCFullYear()}-${String(x.getUTCMonth() + 1).padStart(2, "0")}`);
  }
  return r;
}
// confere se o pacote do mês existe; devolve o código de resposta da Caixa (para o aviso de erro)
async function existe(mes: string): Promise<{ ok: boolean; info: string }> {
  // 1) HEAD (rápido); alguns servidores não informam o tamanho ou recusam HEAD
  try {
    const r = await fetch(URL_CAIXA(mes), { method: "HEAD", headers: NAVEGADOR, redirect: "follow" });
    const tam = Number(r.headers.get("content-length") || "0");
    const tipo = r.headers.get("content-type") || "";
    if (r.ok && (tam > 100000 || /zip|octet/i.test(tipo))) return { ok: true, info: `HEAD ${r.status}` };
    if (r.status === 404) return { ok: false, info: `${mes}: 404` };
  } catch (_) { /* tenta o GET */ }
  // 2) GET só do começo do arquivo
  try {
    const r = await fetch(URL_CAIXA(mes), { headers: { ...NAVEGADOR, Range: "bytes=0-3" }, redirect: "follow" });
    const b = new Uint8Array(await r.arrayBuffer());
    const zip = b.length >= 2 && b[0] === 0x50 && b[1] === 0x4b; // "PK" = começo de um .zip
    return { ok: (r.ok || r.status === 206) && zip, info: `${mes}: ${r.status}${zip ? "" : " (não é zip)"}` };
  } catch (e) { return { ok: false, info: `${mes}: ${String((e as Error)?.message || e).slice(0, 60)}` }; }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erro: "Use POST." }, 405);
  const adm = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: { user }, error: eu } = await adm.auth.getUser(jwt);
    if (eu || !user) return json({ erro: "Sessão inválida. Saia e entre de novo." }, 401);
    const { data: perfil } = await adm.from("perfis").select("perfil,ativo").eq("id", user.id).maybeSingle();
    if (!perfil || perfil.ativo === false || !["administrador", "administrativo"].includes(perfil.perfil)) {
      return json({ erro: "Só o Administrador e o Administrativo atualizam a SINAPI." }, 403);
    }
    const p = await req.json().catch(() => ({}));
    if (p.acao === "verificar") {
      // a Caixa publica o mês M por volta do dia 10–15 do mês M+1
      const tentativas: string[] = [];
      for (const mes of mesesParaTras(5)) {
        const r = await existe(mes);
        if (r.ok) return json({ mes, url: URL_CAIXA(mes) });
        tentativas.push(r.info);
      }
      return json({ erro: "Não achei a SINAPI dos últimos meses no site da Caixa. Respostas da Caixa: " + tentativas.join("; ") }, 404);
    }
    if (p.acao === "baixar") {
      const mes = String(p.mes || "");
      if (!/^\d{4}-\d{2}$/.test(mes)) return json({ erro: "Mês inválido (use AAAA-MM)." }, 400);
      const r = await fetch(URL_CAIXA(mes), { headers: NAVEGADOR });
      if (!r.ok || !r.body) return json({ erro: `A Caixa não entregou o arquivo de ${mes} (código ${r.status}).` }, 502);
      return new Response(r.body, {
        headers: { ...CORS, "Content-Type": "application/zip",
          "Content-Disposition": `attachment; filename="SINAPI-${mes}-formato-xlsx.zip"` },
      });
    }
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    return json({ erro: String((e as Error)?.message || e) }, 500);
  }
});
