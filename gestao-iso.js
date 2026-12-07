// =====================================================================
// Sistema de Gestão (/gestao) — v99.1
// Normas ISO (matriz de requisitos legais, leis novas, versões, validação,
// locais, Excel e quadro para auditoria) e Contas e acessos, trazidos da
// aba Gestão do CRM (index.html) sem mudar o funcionamento. A aba Gestão do
// CRM ficou só com o resumo e o botão para abrir este sistema.
// =====================================================================

/* ---------- estado e ajudantes (os mesmos do CRM) ---------- */
let PERM={},todasEmpresas=[],todosPerfis=[],todasAtividades=[],todosProjetos=[],todosClientes=[],usuario=null,meuPerfil=null,empresaAtual='todas';
let v56Ok=true,todasMensalidades=[];   // mensalidades: só para ligar a conta à mensalidade (Contas e acessos)
const $=id=>document.getElementById(id);
function fecharModal(id){const e=$(id);if(e)e.classList.remove('aberto');}
function esc(v){return String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
const pad2=n=>String(n).padStart(2,'0');
function isoLocal(d){return d.getFullYear()+'-'+pad2(d.getMonth()+1)+'-'+pad2(d.getDate());}
function hojeISO(){return isoLocal(new Date());}
function inicioDoDia(){const d=new Date();d.setHours(0,0,0,0);return d;}
function fimDoDia(){const d=new Date();d.setHours(23,59,59,999);return d;}
function diasAte(iso){if(!iso)return null;return Math.round((new Date(String(iso).slice(0,10)+'T00:00:00')-inicioDoDia())/86400000);}
function somarDias(iso,n){const d=new Date(iso+'T00:00:00');d.setDate(d.getDate()+Number(n));return isoLocal(d);}
function somarMeses(iso,n){const d=new Date(iso+'T12:00:00'),dia=d.getDate();d.setDate(1);d.setMonth(d.getMonth()+n);const ult=new Date(d.getFullYear(),d.getMonth()+1,0).getDate();d.setDate(Math.min(dia,ult));return isoLocal(d);}
function fmtData(d){if(!d)return'';const dt=d.length===10?new Date(d+'T00:00:00'):new Date(d);return dt.toLocaleDateString('pt-BR');}
function fmtDataHora(d){if(!d)return'';const dt=new Date(d);return dt.toLocaleDateString('pt-BR')+' '+dt.toLocaleTimeString('pt-BR',{hour:'2-digit',minute:'2-digit'});}
function semAcento(s){return String(s||'').normalize('NFD').replace(/[̀-ͯ]/g,'');}
function norm(s){return semAcento(s).toUpperCase().replace(/[^A-Z0-9]/g,'');}
function preencherSelect(sel,opcoes,vazio){sel.innerHTML=(vazio!==undefined?`<option value="">${esc(vazio)}</option>`:'')+opcoes.map(([v,t])=>`<option value="${esc(v)}">${esc(t)}</option>`).join('');}
function toast(msg){const t=$('toast');t.textContent=msg;t.classList.add('mostrar');clearTimeout(t._h);t._h=setTimeout(()=>t.classList.remove('mostrar'),3200);}
function erroSB(error,msg){if(error){console.error(error);alert((msg||'Erro ao salvar')+':\n'+(error.message||error));return true;}return false;}
function abrirModal(id){$(id).classList.add('aberto');}
function localParaISO(v){return v?new Date(v).toISOString():null;}
function empresaPorId(id){return todasEmpresas.find(e=>e.id===id);}
function filtraEmpresa(lista){return empresaAtual==='todas'?lista:lista.filter(x=>x.empresa_id===empresaAtual);}
function quemSou(){return(meuPerfil&&meuPerfil.nome)||(usuario&&usuario.email)||null;}
const rotuloDe=(l,v)=>(l.find(x=>x[0]===v)||['',v||'—'])[1];
// v102: só o pessoal do escritório (administrador, comercial, administrativo, estagiário e funcionário do escritório)
function pessoasDatalist(){$('dl-pessoas-ms').innerHTML=[...new Set(todosPerfis.filter(p=>p.ativo!==false&&p.nome&&(['administrador','comercial','administrativo','estagiario'].includes(p.perfil)||(p.perfil==='funcionario'&&p.ve_tarefas===true))).map(p=>p.nome.trim()))].sort((a,b)=>a.localeCompare(b,'pt-BR')).map(n=>`<option value="${esc(n)}">`).join('');}
function selEmpresas(sel,vazio){preencherSelect(sel,todasEmpresas.map(e=>[e.id,`${e.nome} (${e.sigla})`]),vazio||'Grupo / todas');}
const faltaV56=e=>/mensalidades|contas_acessos|iso_requisitos|iso_novidades|iso_config|certidoes|schema cache|does not exist/i.test((e&&e.message)||'');
function avisoV56(el){if(el)el.innerHTML='<div class="info-box" style="display:block"><strong>Falta atualizar o banco de dados (v56).</strong> No Supabase, abra <em>SQL Editor → New query</em>, cole o arquivo <code>supabase/migracao_crm_v56_mensalidades_acessos_normas_iso_certidoes.sql</code> e clique em <em>Run</em>. Depois recarregue a página.</div>';}
let xlsxPronto=null;
function carregarXLSX(){
  if(window.XLSX)return Promise.resolve(window.XLSX);
  if(xlsxPronto)return xlsxPronto;
  xlsxPronto=new Promise((ok,falha)=>{const sc=document.createElement('script');sc.src='/vendor/xlsx-0.18.5.full.min.js';
    sc.onload=()=>ok(window.XLSX);sc.onerror=()=>{xlsxPronto=null;falha(new Error('sem xlsx'));};document.head.appendChild(sc);});
  return xlsxPronto;
}
function baixarArquivo(nome,conteudo,tipo){const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([conteudo],{type:tipo}));a.download=nome;document.body.appendChild(a);a.click();setTimeout(()=>{URL.revokeObjectURL(a.href);a.remove();},500);}
async function planilha(nome,aba,linhas){
  try{const X=await carregarXLSX();const wb=X.utils.book_new(),ws=X.utils.aoa_to_sheet(linhas);X.utils.book_append_sheet(wb,ws,aba);X.writeFile(wb,nome+'.xlsx');}
  catch(e){const csv=v=>{const t=typeof v==='number'?String(v).replace('.',','):String(v??'');return/[;"\n]/.test(t)?'"'+t.replace(/"/g,'""')+'"':t;};baixarArquivo(nome+'.csv','﻿'+linhas.map(r=>r.map(csv).join(';')).join('\r\n'),'text/csv;charset=utf-8');}
  toast('Planilha gerada');
}
const CSS_QUEBRA_PAGINA=`
  .junto,.assin,.ass,figure,tr,img{break-inside:avoid;page-break-inside:avoid}
  h1,h2,h3,h4{break-after:avoid;page-break-after:avoid}
  thead{display:table-header-group}
  p,li{orphans:3;widows:3}`;
async function carregarAtividades(){
  const{data,error}=await sb.from('atividades').select('*').order('data_prevista',{ascending:true,nullsFirst:false});
  todasAtividades=error?[]:(data||[]);
}
// as tarefas ficam no CRM (aba Tarefas)
function abrirTarefa(){if(confirm('As tarefas ficam no CRM (aba Tarefas). Abrir o CRM numa nova aba?'))window.open('/','_blank');}


const ISO_TAGS=[['proibicao','Proibição'],['acao','Ação'],['documento','Documento'],['equipe','Equipe'],['estrutura','Estrutura / equipamento'],['terceirizacao','Terceirização / fornecedor'],['treinamento','Treinamento']];
const ISO_TEMAS=[['ambiental','Ambiental'],['qualidade','Qualidade'],['sst','Saúde e segurança'],['trabalhista','Trabalhista'],['previdenciario','Previdenciário'],['lgpd','LGPD'],['compliance','Compliance'],['bombeiros','Corpo de Bombeiros'],['outro','Outro']];

let gsSub='iso';
function renderGestao(){if(typeof aoAtualizarISO==='function')aoAtualizarISO();}
async function carregarGestao(){
  if(!PERM.gestao)return;
  const[r,n,c,a]=await Promise.all([
    sb.from('iso_requisitos').select('*').order('titulo'),
    sb.from('iso_novidades').select('*').eq('situacao','avaliar').order('data_publicacao',{ascending:false,nullsFirst:false}).limit(200),
    sb.from('iso_config').select('id,termos,localidades,dias_busca,ultima_busca,ultimo_resultado').eq('id',1).maybeSingle(),
    PERM.gestaoAcessos?sb.from('contas_acessos').select('*').order('servico'):Promise.resolve({data:[]})]);
  const e=r.error||n.error||c.error||a.error;
  if(e){if(faltaV56(e))v56Ok=false;else console.warn(e);return;}
  todosRequisitos=r.data||[];isoNovidades=n.data||[];isoConfig=c.data||{};todosAcessos=a.data||[];
  await carregarVersoesISO();
  await carregarV79ISO();
  // v79: a situação da lei com obrigações é a calculada por elas (grava no próximo salvar)
  if(v79IsoOk)todosRequisitos.forEach(r=>{const x=situacaoPelasObrig(r.id);if(x)r.situacao=x;});
  atualizarBadgeGestao();
}
function atualizarBadgeGestao(){
  const rev=isoRevisaoVencida().length,nov=isoNovidades.length,b=$('tab-gestao-badge'),bi=$('gs-iso-badge');
  const pz=v79IsoOk?isoPrazoPendente().length:0,cf=v79IsoOk?cidadesForaISO().length:0;
  const h=(nov?`<span class="badge badge-hoje" title="Leis novas para avaliar">${nov}</span>`:'')+(pz?` <span class="badge badge-atraso" title="Prazo legal vencido ou vencendo em até 30 dias">${pz}</span>`:'')+(rev?` <span class="badge badge-atraso" title="Conferências gerais vencidas">${rev}</span>`:'');
  if(b)b.innerHTML=h;if(bi)bi.innerHTML=h;
  const bl=$('iso-locais-badge');if(bl)bl.innerHTML=cf?`<span class="badge badge-hoje" title="Contratos em cidade fora da lista">${cf}</span>`:'';
}

/* ---------- NORMAS ISO 9001 / 14001 ---------- */
const ISO_SIT=[['avaliar','A avaliar'],['atendido','Atendido'],['parcial','Atendido em parte'],['nao_atendido','Não atendido'],['nao_aplicavel','Não se aplica']];
const ISO_TIPOS=[['lei','Lei'],['decreto','Decreto'],['resolucao','Resolução'],['portaria','Portaria / instrução'],['nr','Norma regulamentadora (NR)'],['norma_tecnica','Norma técnica (ABNT/ISO)'],['licenca','Licença / autorização'],['requisito_cliente','Requisito de cliente'],['outro','Outro']];
const ISO_ESF={federal:'Federal',estadual:'Estadual',municipal:'Municipal',outro:'Norma / outro'};
let todosRequisitos=[],isoNovidades=[],isoConfig={},rqEditId=null,rqDeNovidade=null;
const isoRevisaoVencida=()=>todosRequisitos.filter(r=>r.ativo!==false&&r.situacao!=='nao_aplicavel'&&r.proxima_revisao&&r.proxima_revisao<hojeISO());
function renderISO(){
  if(!PERM.gestao)return;
  if(!v56Ok){avisoV56($('iso-novidades'));$('tabela-iso').innerHTML='';$('iso-kpis').innerHTML='';return;}
  if(!$('iso-sit').options.length)preencherSelect($('iso-sit'),ISO_SIT.concat([['prazo','Prazo legal vencido / vencendo'],['periodica','Obrigação periódica vencida ou vencendo (30 dias)'],['sem_obrig','Sem obrigações cadastradas'],['sem_valid','Com obrigação a validar'],['revisar','Conferência geral vencida'],['inativos','Revogados / inativos']]),'Todas as situações');
  {const sel=$('iso-local'),atual=sel.value,ufs=[...new Set(isoLocais.filter(l=>l.ativo!==false).map(l=>String(l.uf).toUpperCase()).concat(todosRequisitos.filter(r=>r.uf).map(r=>String(r.uf).toUpperCase())))].sort();
    const muns=new Map();isoLocais.filter(l=>l.ativo!==false).forEach(l=>muns.set(slugLex(l.municipio)+'|'+String(l.uf).toUpperCase(),l.municipio+'/'+String(l.uf).toUpperCase()));
    todosRequisitos.filter(r=>r.esfera==='municipal'&&r.municipio).forEach(r=>{const k=slugLex(r.municipio)+'|'+String(r.uf||'RJ').toUpperCase();if(!muns.has(k))muns.set(k,r.municipio+'/'+String(r.uf||'RJ').toUpperCase());});
    sel.innerHTML='<option value="">Todos os locais</option><option value="federal">Federal (Brasil)</option>'+ufs.map(u=>`<option value="uf:${esc(u)}">Estado: ${esc(UF_NOMES[u]||u)}</option>`).join('')+
      [...muns.entries()].sort((a,b)=>a[1].localeCompare(b[1],'pt-BR')).map(([k,t])=>`<option value="mun:${esc(k)}">Município: ${esc(t)}</option>`).join('');
    sel.value=[...sel.options].some(o=>o.value===atual)?atual:'';}
  const at=todosRequisitos.filter(r=>r.ativo!==false),cont=k=>at.filter(r=>r.situacao===k).length,rev=isoRevisaoVencida().length;
  const aplic=at.filter(r=>r.situacao!=='nao_aplicavel'),pct=aplic.length?Math.round(100*aplic.filter(r=>r.situacao==='atendido').length/aplic.length):0;
  $('iso-kpis').innerHTML=[
    ['Requisitos',String(at.length),`${cont('nao_aplicavel')} não se aplicam`],
    ['Atendidos',pct+'%',`${cont('atendido')} de ${aplic.length} que se aplicam`],
    ['A avaliar',String(cont('avaliar')),cont('avaliar')?'confirme se se aplica':'—'],
    ['Não atendidos / em parte',String(cont('nao_atendido')+cont('parcial')),'precisam de plano de ação'],
    ['Prazo legal',String(v79IsoOk?isoPrazoPendente().length:0),v79IsoOk?(isoPrazoPendente().length?'vencidos ou vencendo em 30 dias':'em dia'):'rode a migração v79'],
    ['Obrigações a validar',String(v79IsoOk?isoObrigAValidar().length:0),v79IsoOk?`${isoObrig.filter(o=>o.ativo!==false).length} obrigação(ões) cadastrada(s)`:'—'],
    ['Municípios sem lei municipal',String(v79IsoOk?locaisSemLei().length:0),v79IsoOk?`de ${isoLocais.filter(l=>l.ativo!==false).length} em Locais de atuação`:'—'],
    ['Conferência geral vencida',String(rev),rev?'confira e clique Conferido hoje':'em dia '],
    ['Leis novas para avaliar',String(isoNovidades.length),'da busca automática'],
  ].concat(PERM.admin&&v97Ok()?[['Tarefas ISO abertas',String(tarefasISO().filter(a=>a.status!=='feito').length),`${sugestoesISO().filter(x=>x.marcado).length} sugerida(s) a criar`]]:[]).map(([r,v,s])=>`<div class="kpi"><div class="rot">${esc(r)}</div><div class="val">${esc(v)}</div><div class="sub">${esc(s)}</div></div>`).join('');
  $('iso-ultima').textContent=isoConfig.ultima_busca?`Última busca: ${isoConfig.ultimo_resultado||fmtDataHora(isoConfig.ultima_busca)}`:'Ainda não houve busca automática. Clique em Buscar novidades agora.';
  // novidades
  const nv=isoNovidades.slice().sort((a,b)=>prazoNovidade(a).localeCompare(prazoNovidade(b)));
  $('iso-novidades').innerHTML=nv.length?`<div class="painel" style="margin-top:10px"><h3 style="margin:0 0 6px">Leis novas para avaliar (${nv.length})</h3><div class="dica" style="margin:0 0 8px">Encontradas pela busca no LexML. O prazo para atender já está correndo (padrão: 90 dias da publicação) — avalie primeiro as mais antigas. Se afeta alguma empresa, clique em <strong>Incluir na lista</strong>; se não, <strong>descartar</strong>.</div>
    <div class="tabela-wrap"><table class="tabela"><thead><tr><th>Publicação</th><th>Prazo para atender</th><th>Lei / norma</th><th>Local</th><th>Palavra</th><th></th></tr></thead><tbody>${nv.slice(0,60).map(x=>`<tr>
      <td>${x.data_publicacao?esc(fmtData(x.data_publicacao)):'—'}</td><td style="white-space:nowrap">${esc(fmtData(prazoNovidade(x)))}<br>${etiquetaDias(diasAte(prazoNovidade(x)))}</td>
      <td><strong>${esc(x.titulo)}</strong>${x.ementa?`<div class="dica" style="margin:0">${esc(String(x.ementa).slice(0,300))}${String(x.ementa).length>300?'…':''}</div>`:''}${(()=>{const ra=requisitoAlteradoPor(x);return ra?`<div style="font-size:12px;margin-top:3px"><span class="badge badge-hoje">Altera um item da lista</span> ${esc(ra.titulo)} — <button class="btn-link" data-nv-cmp="${esc(x.id)}">registrar como nova versão e comparar</button></div>`:'';})()}</td>
      <td>${esc(ISO_ESF[x.esfera]||x.esfera||'')}${(()=>{const lc=localDaUrnISO(x.chave);return lc.municipio?'<br>'+esc(lc.municipio+'/'+lc.uf):lc.uf?'<br>'+esc(lc.uf):'';})()}</td><td><span class="badge badge-cinza">${esc(x.termo||'')}</span></td>
      <td style="white-space:nowrap">${x.link?`<a class="btn-link" href="${esc(x.link)}" target="_blank" rel="noopener">ler</a> `:''}<button class="btn-salvar" style="padding:5px 10px;font-size:12px" data-nv-inc="${esc(x.id)}">Incluir na lista</button> <button class="btn-link" style="color:var(--texto2)" data-nv-desc="${esc(x.id)}">descartar</button></td></tr>`).join('')}</tbody></table></div>${nv.length>60?`<p class="dica">… e mais ${nv.length-60}.</p>`:''}</div>`:'';
  $('iso-novidades').querySelectorAll('[data-nv-inc]').forEach(b=>b.onclick=()=>incluirNovidade(b.dataset.nvInc));
  $('iso-novidades').querySelectorAll('[data-nv-desc]').forEach(b=>b.onclick=()=>descartarNovidade(b.dataset.nvDesc));
  $('iso-novidades').querySelectorAll('[data-nv-cmp]').forEach(b=>b.onclick=()=>compararNovidadeISO(b.dataset.nvCmp));
  renderSugestoesISO();
  // lista
  {const sa=$('iso-ativ'),at=sa.value;sa.style.display=v95IsoOk()?'':'none';
    if(sa.options.length<2)sa.innerHTML='<option value="">Todas as atividades</option>'+ISO_ATIVIDADES.map(a=>`<option value="${esc(a[0])}">${esc(a[1])}</option>`).join('');sa.value=at;}
  $('iso-aplic').style.display=v97Ok()?'':'none';const fp=v97Ok()?$('iso-aplic').value:'';
  if($('iso-tema')&&$('iso-tema').options.length<2)$('iso-tema').innerHTML='<option value="">Todos os temas</option>'+ISO_TEMAS.map(t=>`<option value="${t[0]}">${esc(t[1])}</option>`).join('');
  if($('iso-tag')&&$('iso-tag').options.length<2)$('iso-tag').innerHTML='<option value="">Todas as etiquetas</option>'+ISO_TAGS.map(t=>`<option value="${t[0]}">${esc(t[1])}</option>`).join('');
  const ft=$('iso-tema')?$('iso-tema').value:'',fg=$('iso-tag')?$('iso-tag').value:'';
  const fn=$('iso-norma').value,fs=$('iso-sit').value,fe=$('iso-esfera').value,fl=$('iso-local').value,fa=v95IsoOk()?$('iso-ativ').value:'',q=norm($('iso-busca').value);
  const ordemSit={nao_atendido:0,parcial:1,avaliar:2,atendido:3,nao_aplicavel:4};
  const l=todosRequisitos.filter(r=>{
    if(fs==='inativos'?r.ativo!==false:r.ativo===false)return false;
    if(fn&&r.norma!==fn&&r.norma!=='ambas')return false;
    if(fs==='revisar'){if(!(r.proxima_revisao&&r.proxima_revisao<hojeISO()&&r.situacao!=='nao_aplicavel'))return false;}
    else if(fs==='prazo'){if(r.situacao==='nao_aplicavel'||!['vencido','alerta'].includes(prazoLegal(r).estado))return false;}
    else if(fs==='sem_obrig'){if(r.situacao==='nao_aplicavel'||obrigAtivasDe(r.id).length)return false;}
    else if(fs==='sem_valid'){if(!obrigAtivasDe(r.id).some(o=>aplicDe(o)!=='informativa'&&validacaoObrig(o)!=='ok'))return false;}
    else if(fs==='periodica'){}
    else if(fs&&fs!=='inativos'&&r.situacao!==fs)return false;
    if(fe&&r.esfera!==fe)return false;
    if(ft&&(r.tema||'')!==ft)return false;
    if(fg&&!obrigAtivasDe(r.id).some(o=>(o.tags||[]).includes(fg)))return false;
    if(fl==='federal'&&r.esfera!=='federal')return false;
    if(fl.startsWith('uf:')&&!(r.esfera==='estadual'&&String(r.uf||'').toUpperCase()===fl.slice(3)))return false;
    if(fl.startsWith('mun:')){const[ms,mu]=fl.slice(4).split('|');if(!(r.esfera==='municipal'&&slugLex(r.municipio)===ms&&String(r.uf||'RJ').toUpperCase()===mu))return false;}
    if(fa&&!obrigAtivasDe(r.id).some(o=>ativDe(o).includes(fa)))return false;
    if(fp&&!obrigAtivasDe(r.id).some(o=>aplicDe(o)===fp))return false;
    if(fs==='periodica'&&!obrigAtivasDe(r.id).some(o=>obrigConta(o)&&o.situacao!=='nao_aplicavel'&&o.proximo_vencimento&&diasAte(o.proximo_vencimento)<=30))return false;
    return!q||norm([r.titulo,r.orgao,r.ementa,r.como_atende,r.responsavel,r.municipio,obrigDe(r.id).map(o=>[o.artigo,o.obrigacao,o.como_atende].join(' ')).join(' ')].join(' ')).includes(q);})
    .sort((a,b)=>(ordemSit[a.situacao]??9)-(ordemSit[b.situacao]??9)||String(a.titulo).localeCompare(String(b.titulo),'pt-BR'));
  const emp=r=>(r.empresas||[]).length?(r.empresas||[]).map(id=>{const e=empresaPorId(id);return e?e.sigla:'';}).filter(Boolean).join(', '):'Todas';
  const celObrig=r=>{if(!v79IsoOk)return'—';const l=obrigAtivasDe(r.id);if(!l.length)return r.situacao==='nao_aplicavel'?'—':'<span class="badge badge-atraso">nenhuma</span>';
    const ok=l.filter(o=>validacaoObrig(o)==='ok').length,par=l.filter(o=>validacaoObrig(o)==='parecer').length;
    return`${l.length}<div class="dica" style="margin:0">${ok} validada(s)${par?` · <span style="color:var(--perigo,#c0392b)">${par} aguardando parecer</span>`:''}</div>`;};
  $('tabela-iso').innerHTML='<thead><tr><th>Lei / norma / requisito</th><th>ISO</th><th>Local</th><th>Empresas</th><th>Obrigações</th><th>Situação</th><th>Prazo legal</th><th>Conferência geral</th><th></th></tr></thead><tbody>'+
    (l.length?l.map(r=>{const venc=r.proxima_revisao&&r.proxima_revisao<hojeISO()&&r.situacao!=='nao_aplicavel';return`<tr class="${r.ativo===false?'inativo':''}" data-rq="${esc(r.id)}" style="cursor:pointer">
      <td><strong>${esc(r.titulo)}</strong>${r.orgao?` <span class="dica">· ${esc(r.orgao)}</span>`:''}${r.tema?` <span class="badge badge-cinza">${esc(rotuloDe(ISO_TEMAS,r.tema))}</span>`:''}${r.ementa?`<div class="dica" style="margin:0">${esc(r.ementa)}</div>`:''}${r.como_atende?`<div style="font-size:12px;margin-top:2px">✔ ${esc(r.como_atende)}</div>`:''}</td>
      <td>${r.norma==='ambas'?'9001 · 14001':esc(r.norma)}</td><td>${esc(ISO_ESF[r.esfera]||r.esfera)}${textoLocalISO(r)&&r.esfera!=='federal'?`<div class="dica" style="margin:0">${esc(textoLocalISO(r))}</div>`:''}</td><td>${esc(emp(r))}</td>
      <td>${celObrig(r)}</td><td>${esc(rotuloDe(ISO_SIT,r.situacao))}${r.responsavel?`<div class="dica" style="margin:0">${esc(r.responsavel)}</div>`:''}</td>
      <td style="white-space:nowrap">${v79IsoOk?htmlPrazoLegal(r):'—'}</td>
      <td>${r.proxima_revisao?esc(fmtData(r.proxima_revisao)):'—'}${venc?' <span class="badge badge-atraso">vencida</span>':''}</td>
      <td>${r.link?`<a class="btn-link" href="${esc(r.link)}" target="_blank" rel="noopener" onclick="event.stopPropagation()">texto</a>`:''}</td></tr>`;}).join('')
    :'<tr><td colspan="9" class="vazio">Nenhum requisito com estes filtros.</td></tr>')+'</tbody>';
  $('tabela-iso').querySelectorAll('[data-rq]').forEach(tr=>tr.onclick=()=>abrirRequisito(tr.dataset.rq));
}
function abrirRequisito(id,base){
  if(!PERM.gestao)return;if(!v56Ok){alert('Rode a migração v56 no Supabase antes.');return;}
  rqEditId=id||null;const r=id?todosRequisitos.find(x=>x.id===id):(base||null);
  preencherSelect($('rq-tipo'),ISO_TIPOS);preencherSelect($('rq-sit'),ISO_SIT);pessoasDatalist();
  const v=(k,d='')=>r&&r[k]!=null?r[k]:d;
  $('rq-titulo').value=v('titulo');$('rq-norma').value=v('norma','ambas');$('rq-tipo').value=v('tipo','lei');$('rq-esfera').value=v('esfera','federal');
  $('rq-orgao').value=v('orgao');if($('rq-tema')){preencherSelect($('rq-tema'),ISO_TEMAS,' ');$('rq-tema').value=v('tema','');}$('rq-ementa').value=v('ementa');$('rq-link').value=v('link');$('rq-sit').value=v('situacao','avaliar');
  $('rq-resp').value=v('responsavel');$('rq-como').value=v('como_atende');$('rq-evid').value=v('evidencia');
  $('rq-ultima').value=v('ultima_revisao');$('rq-period').value=v('periodicidade_meses',12);$('rq-prox').value=v('proxima_revisao');$('rq-ativo').checked=!r||r.ativo!==false;
  preencherSelect($('rq-uf'),Object.keys(UF_NOMES).map(u=>[u,u+' — '+UF_NOMES[u]]));
  $('rq-uf').value=String(v('uf','RJ')||'RJ').toUpperCase();$('rq-mun').value=v('municipio');
  $('rq-pub').value=v('data_publicacao');$('rq-prazo').value=v('prazo_atender');$('rq-adequado').value=v('adequado_em');$('rq-prazo-obs').value=v('prazo_obs');
  ['rq-pub','rq-prazo','rq-adequado','rq-prazo-obs','rq-uf','rq-mun'].forEach(k=>$(k).disabled=!v79IsoOk);
  $('rq-prazo-dica').textContent=v79IsoOk?'Padrão: publicação + 90 dias.':'Rode a migração v79 para usar o prazo legal.';
  rqLocalVisivel();
  const sel=new Set(r&&r.empresas||[]);
  $('rq-empresas').innerHTML=todasEmpresas.map(e=>`<label style="display:inline-flex;gap:6px;align-items:center;font-weight:500"><input type="checkbox" value="${esc(e.id)}" ${sel.has(e.id)?'checked':''}> ${esc(e.sigla)} — ${esc(e.nome)}</label>`).join('');
  $('rq-titulo-modal').textContent=id?r.titulo:'Novo requisito';
  $('rq-btn-excluir').style.display=id&&PERM.admin?'':'none';$('rq-btn-revisado').style.display=id?'':'none';
  renderVersoesRequisito(id||null);
  renderObrigacoesRequisito(id||null);
  abrirModal('modal-requisito');
}
function dadosRequisito(){
  const titulo=$('rq-titulo').value.trim();if(!titulo){alert('Informe a lei / norma / requisito.');return null;}
  return{titulo,norma:$('rq-norma').value,tipo:$('rq-tipo').value,esfera:$('rq-esfera').value,orgao:$('rq-orgao').value.trim()||null,ementa:$('rq-ementa').value.trim()||null,
    link:$('rq-link').value.trim()||null,situacao:$('rq-sit').value,responsavel:$('rq-resp').value.trim()||null,como_atende:$('rq-como').value.trim()||null,
    evidencia:$('rq-evid').value.trim()||null,ultima_revisao:$('rq-ultima').value||null,periodicidade_meses:Math.max(1,Math.round(Number($('rq-period').value)||12)),
    proxima_revisao:$('rq-prox').value||null,ativo:$('rq-ativo').checked,tema:($('rq-tema')&&$('rq-tema').value)||null,empresas:[...$('rq-empresas').querySelectorAll('input:checked')].map(i=>i.value),atualizado_em:new Date().toISOString(),
    ...(v79IsoOk?dadosRequisitoV79():{})};
}
function dadosRequisitoV79(){
  const esf=$('rq-esfera').value,pub=$('rq-pub').value||null;let prazo=$('rq-prazo').value||null,obs=$('rq-prazo-obs').value.trim()||null;
  if(pub&&!prazo){prazo=somarDias(pub,ISO_PRAZO_DIAS);obs=obs||'padrão: publicação + 90 dias';}
  return{uf:['estadual','municipal'].includes(esf)?($('rq-uf').value||'RJ'):null,municipio:esf==='municipal'?($('rq-mun').value.trim().replace(/\s+/g,' ')||null):null,
    data_publicacao:pub,prazo_atender:prazo,adequado_em:$('rq-adequado').value||null,prazo_obs:obs};
}
async function salvarRequisito(){
  const d=dadosRequisito();if(!d)return;
  if(v79IsoOk&&d.esfera==='municipal'&&!d.municipio){alert('Informe o município desta lei.');return;}
  if(v79IsoOk&&rqEditId){const s=situacaoPelasObrig(rqEditId);if(s)d.situacao=s;}
  if(!d.proxima_revisao&&d.ultima_revisao)d.proxima_revisao=somarMeses(d.ultima_revisao,d.periodicidade_meses);
  let r;
  if(rqEditId)r=await sb.from('iso_requisitos').update(d).eq('id',rqEditId).select().single();
  else r=await sb.from('iso_requisitos').insert(Object.assign(d,{origem:rqDeNovidade?'busca':'manual',criado_por:quemSou()})).select().single();
  if(r.error&&/duplicate|iso_requisitos_titulo_uk/i.test(r.error.message||'')){alert('Já existe um requisito com este mesmo nome.');return;}
  if(erroSB(r.error))return;
  if(rqDeNovidade){await sb.from('iso_novidades').update({situacao:'incluida',requisito_id:r.data.id,avaliado_por:quemSou(),avaliado_em:new Date().toISOString()}).eq('id',rqDeNovidade);rqDeNovidade=null;}
  fecharModal('modal-requisito');await carregarGestao();renderISO();toast('Requisito salvo');
}
async function requisitoRevisadoHoje(){
  if(!rqEditId)return;const d=dadosRequisito();if(!d)return;
  if(v79IsoOk){const s=situacaoPelasObrig(rqEditId);if(s)d.situacao=s;}
  d.ultima_revisao=hojeISO();d.proxima_revisao=somarMeses(hojeISO(),d.periodicidade_meses);
  const{error}=await sb.from('iso_requisitos').update(d).eq('id',rqEditId);if(erroSB(error))return;
  fecharModal('modal-requisito');await carregarGestao();renderISO();toast(`Conferido. Próxima conferência geral: ${fmtData(d.proxima_revisao)}`);
}
async function excluirRequisito(){
  if(!rqEditId||!confirm('Excluir este requisito? (Se a lei foi revogada, prefira desmarcar "Ativo" — o histórico fica para o auditor.)'))return;
  const{error}=await sb.from('iso_requisitos').delete().eq('id',rqEditId);if(erroSB(error))return;
  fecharModal('modal-requisito');await carregarGestao();renderISO();toast('Excluído');
}
function incluirNovidade(id){
  const x=isoNovidades.find(n=>n.id===id);if(!x)return;
  const t=String(x.termo||'');
  const amb=/ambient|resíduo|residuo|efluente|emiss|poluiç|vegeta|poda|arboriz|hídric|hidric|perigos|clim|saneante|licenciamento/i.test(t+' '+x.titulo+' '+(x.ementa||''));
  rqDeNovidade=id;const lc=localDaUrnISO(x.chave);
  abrirRequisito(null,{titulo:x.titulo,ementa:x.ementa,link:x.link,esfera:['federal','estadual','municipal'].includes(x.esfera)?x.esfera:'outro',
    uf:lc.uf||null,municipio:lc.municipio||null,data_publicacao:x.data_publicacao||null,prazo_atender:prazoNovidade(x),
    prazo_obs:x.data_publicacao?'padrão: publicação + 90 dias':'padrão: 90 dias (a busca não trouxe a data de publicação: confira)',
    tipo:/decreto/i.test(x.tipo||x.titulo)?'decreto':/resolu/i.test(x.tipo||x.titulo)?'resolucao':/portaria|instru/i.test(x.tipo||x.titulo)?'portaria':'lei',norma:amb?'14001':'ambas',situacao:'avaliar'});
}
async function descartarNovidade(id){
  const{error}=await sb.from('iso_novidades').update({situacao:'descartada',avaliado_por:quemSou(),avaliado_em:new Date().toISOString()}).eq('id',id);
  if(erroSB(error))return;isoNovidades=isoNovidades.filter(n=>n.id!==id);atualizarBadgeGestao();renderISO();
}
async function buscarNormasAgora(){
  const b=$('iso-btn-buscar');b.disabled=true;b.textContent='Buscando…';
  try{
    const{data,error}=await sb.functions.invoke('normas-iso',{body:{acao:'buscar'}});
    if(error||!data||!data.ok){let m=(data&&data.erro)||'';if(!m&&error){try{const j=await error.context.json();m=j.erro||'';}catch(e){}m=m||error.message||'erro';}
      if(/Failed to send|FunctionsFetchError|FunctionsRelayError|not found/i.test(m))m='a função "normas-iso" não está publicada no Supabase (Edge Functions → Deploy new function, com o conteúdo de supabase/functions/normas-iso/index.ts).';
      alert('A busca não funcionou:\n'+m);return;}
    await carregarGestao();renderISO();
    alert(`Busca concluída: ${data.encontrados} lei(s) encontrada(s), ${data.novos} nova(s) para avaliar.${(data.erros||[]).length?'\n\nAlgumas palavras deram erro no LexML:\n'+data.erros.slice(0,5).join('\n'):''}`);
  }catch(e){console.warn(e);alert('Não foi possível buscar agora.');}
  finally{b.disabled=false;b.textContent='Buscar novidades agora';}
}
/* ---------- v59: VERSÕES DO TEXTO DA LEI E COMPARATIVO ---------- */
// iso_requisitos_versoes: uma linha por versão (v1 = texto que já valia; v2, v3… = alterações).
// O comparativo é feito no próprio navegador: parágrafo a parágrafo e, dentro do parágrafo alterado, palavra a palavra.
let isoVersoes=[],v59IsoOk=true,ivRequisito=null,icoPrevia=null;
const versoesDe=rid=>isoVersoes.filter(v=>v.requisito_id===rid).sort((a,b)=>a.versao-b.versao);
async function carregarVersoesISO(){
  const{data,error}=await sb.from('iso_requisitos_versoes').select('*').order('versao');
  if(error){v59IsoOk=false;if(!/iso_requisitos_versoes|schema cache|does not exist/i.test(error.message||''))console.warn(error);isoVersoes=[];return;}
  v59IsoOk=true;isoVersoes=data||[];
}
function renderVersoesRequisito(rid){
  const box=$('rq-versoes-box');if(!box)return;box.style.display=rid?'':'none';if(!rid)return;
  if(!v59IsoOk){$('rq-versoes').innerHTML='<div class="info-box" style="display:block">Para guardar as versões e comparar, rode antes a migração <code>supabase/migracao_crm_v59_comparativo_iso_portal_funcionario_escritorio.sql</code> no Supabase.</div>';$('rq-btn-comparar').style.display='none';return;}
  const vs=versoesDe(rid);
  $('rq-versoes').innerHTML=vs.length?'<div class="sub-lista">'+vs.slice().reverse().map((v,i)=>`<div class="sub-item"><div><strong>v${esc(v.versao)} — ${esc(v.nome)}</strong>${i===0?' <span class="badge badge-ok">vigente</span>':''}
      <div style="font-size:12px;color:var(--texto2)">${v.vigencia?'em vigor desde '+esc(fmtData(v.vigencia))+' · ':''}${esc(String(v.texto||'').length.toLocaleString('pt-BR'))} caracteres · registrada por ${esc(v.criado_por||'')} em ${esc(fmtData(v.criado_em))}</div>
      ${v.resumo?`<div style="font-size:12.5px;margin-top:2px"><strong>O que mudou:</strong> ${esc(v.resumo)}</div>`:''}${v.impacto?`<div style="font-size:12.5px"><strong>Para nós:</strong> ${esc(v.impacto)}</div>`:''}</div>
      <div class="acoes">${v.link?`<a class="btn-link" href="${esc(v.link)}" target="_blank" rel="noopener">texto oficial</a>`:''}${v.versao>1?`<button class="btn-link" data-iv-cmp="${esc(v.versao)}">comparar com a anterior</button>`:''}</div></div>`).join('')+'</div>'
    :'<p class="vazio">Nenhuma versão guardada. Comece registrando o texto que vale hoje (versão 1).</p>';
  $('rq-versoes').querySelectorAll('[data-iv-cmp]').forEach(b=>b.onclick=()=>compararVersoesISO(+b.dataset.ivCmp-1,+b.dataset.ivCmp));
  $('rq-btn-comparar').style.display=vs.length>1?'':'none';
}
function abrirNovaVersaoISO(base){
  if(!v59IsoOk){alert('Rode antes a migração v59 no Supabase.');return;}
  window._ivNovidade=null;
  const rid=(base&&base.requisito_id)||rqEditId;if(!rid)return;ivRequisito=rid;
  const r=todosRequisitos.find(x=>x.id===rid)||{},vs=versoesDe(rid),n=vs.length+1;
  $('iv-titulo-modal').textContent=`Registrar versão ${n}`;
  $('iv-sub').textContent=`${r.titulo||''} — ${n===1?'guarde o texto que vale hoje: as próximas versões serão comparadas com ele.':'o texto novo será comparado com a versão '+(n-1)+' ('+vs[vs.length-1].nome+').'}`;
  $('iv-nome').value=(base&&base.nome)||(n===1?(r.titulo||''):'');$('iv-link').value=(base&&base.link)||(n===1?(r.link||''):'');
  $('iv-vigencia').value=(base&&base.vigencia)||'';$('iv-texto').value='';
  $('iv-pub').value=(base&&base.publicacao)||'';$('iv-prazo').value=(base&&base.publicacao)?somarDias(base.publicacao,ISO_PRAZO_DIAS):'';
  $('iv-pub').disabled=$('iv-prazo').disabled=!v79IsoOk;$('iv-resumo').value=(base&&base.resumo)||'';$('iv-impacto').value='';
  abrirModal('modal-iso-versao');setTimeout(()=>$('iv-nome').focus(),50);
}
async function buscarTextoLeiISO(){
  const link=$('iv-link').value.trim();if(!link){alert('Informe o link do texto oficial (ex.: planalto.gov.br).');return;}
  const b=$('iv-btn-buscar');b.disabled=true;b.textContent='Buscando…';
  try{
    const{data,error}=await sb.functions.invoke('normas-iso',{body:{acao:'texto',link}});
    if(error||!data||!data.ok){let m=(data&&data.erro)||'';if(!m&&error){try{const j=await error.context.json();m=j.erro||'';}catch(e){}m=m||error.message||'erro';}
      if(/Failed to send|FunctionsFetchError|FunctionsRelayError|not found|desconhecida/i.test(m))m='publique de novo a função "normas-iso" no Supabase (supabase/functions/normas-iso/index.ts) — ou cole o texto à mão.';
      alert('Não consegui buscar o texto:\n'+m);return;}
    if($('iv-texto').value.trim()&&!confirm('Substituir o texto já colado pelo texto encontrado no link?'))return;
    $('iv-texto').value=data.texto;toast('Texto encontrado: '+data.texto.length.toLocaleString('pt-BR')+' caracteres. Confira e apague o que não for da lei (menus, rodapé).');
  }catch(e){console.warn(e);alert('Não foi possível buscar agora. Cole o texto à mão.');}
  finally{b.disabled=false;b.textContent='Buscar o texto no link';}
}
async function salvarVersaoISO(){
  const rid=ivRequisito;if(!rid)return;
  const nome=$('iv-nome').value.trim(),texto=$('iv-texto').value.trim();
  if(!nome){alert('Dê um nome a esta versão (ex.: a lei ou decreto e o ano).');return;}
  if(!texto&&!confirm('Salvar sem o texto? Sem o texto não dá para comparar com a outra versão.'))return;
  const vs=versoesDe(rid),versao=vs.length?vs[vs.length-1].versao+1:1;
  const d={requisito_id:rid,versao,nome,vigencia:$('iv-vigencia').value||null,link:$('iv-link').value.trim()||null,texto:texto||null,
    resumo:$('iv-resumo').value.trim()||null,impacto:$('iv-impacto').value.trim()||null,criado_por:quemSou()};
  if(v79IsoOk){d.publicacao=$('iv-pub').value||null;d.prazo_atender=$('iv-prazo').value||(d.publicacao?somarDias(d.publicacao,ISO_PRAZO_DIAS):null);
    if(versao>1&&!d.prazo_atender&&!confirm('Versão nova sem data de publicação nem prazo para atender. O auditor confere se a adequação foi feita no prazo legal. Salvar assim mesmo?'))return;}
  const{error}=await sb.from('iso_requisitos_versoes').insert(d);
  if(error&&/duplicate|iso_requisitos_versoes_uk/i.test(error.message||'')){alert('Outra pessoa acabou de registrar uma versão. Feche e abra o requisito de novo.');return;}
  if(erroSB(error))return;
  const r=todosRequisitos.find(x=>x.id===rid),upd={atualizado_em:new Date().toISOString()};
  if(d.link&&versao>1)upd.link=d.link;
  if(v79IsoOk&&versao>1&&(d.publicacao||d.prazo_atender)){upd.data_publicacao=d.publicacao;upd.prazo_atender=d.prazo_atender;upd.adequado_em=null;
    upd.prazo_obs=$('iv-prazo').value?'versão '+versao+': prazo informado':'versão '+versao+': padrão publicação + 90 dias';}
  if(versao>1&&r&&r.situacao!=='avaliar'&&confirm('Saiu uma versão nova. Marcar o requisito como "A avaliar", para confirmar se continuamos cumprindo?'))upd.situacao='avaliar';
  await sb.from('iso_requisitos').update(upd).eq('id',rid);
  if(window._ivNovidade){await sb.from('iso_novidades').update({situacao:'incluida',requisito_id:rid,avaliado_por:quemSou(),avaliado_em:new Date().toISOString()}).eq('id',window._ivNovidade);window._ivNovidade=null;}
  fecharModal('modal-iso-versao');await carregarGestao();renderISO();
  if($('modal-requisito').classList.contains('aberto')&&rqEditId===rid){if(upd.situacao)$('rq-sit').value=upd.situacao;if(upd.link)$('rq-link').value=upd.link;renderVersoesRequisito(rid);}
  toast(`Versão ${versao} guardada`);
  if(versao>1&&d.texto)compararVersoesISO(versao-1,versao);
}
function previaNovaVersaoISO(){
  const rid=ivRequisito,vs=versoesDe(rid);if(!vs.length){alert('Esta é a primeira versão: ainda não há com o que comparar.');return;}
  icoPrevia={versao:vs[vs.length-1].versao+1,nome:$('iv-nome').value.trim()||'(nova versão, ainda não salva)',texto:$('iv-texto').value,resumo:$('iv-resumo').value.trim(),impacto:$('iv-impacto').value.trim(),previa:true};
  compararVersoesISO(vs[vs.length-1].versao,icoPrevia.versao,rid);
}
function compararVersoesISO(va,vb,rid){
  rid=rid||rqEditId;const vs=versoesDe(rid).concat(icoPrevia&&rid===ivRequisito&&$('modal-iso-versao').classList.contains('aberto')?[icoPrevia]:[]);
  if(vs.length<2){alert('Registre pelo menos duas versões para comparar.');return;}
  if(!$('modal-iso-versao').classList.contains('aberto'))icoPrevia=null;
  const ops=vs.map(v=>[String(v.versao),`v${v.versao} — ${v.nome}${v.previa?' (prévia)':''}`]);
  preencherSelect($('ico-a'),ops);preencherSelect($('ico-b'),ops);
  $('ico-a').value=String(va||vs[vs.length-2].versao);$('ico-b').value=String(vb||vs[vs.length-1].versao);
  $('ico-a').dataset.rid=rid;
  const r=todosRequisitos.find(x=>x.id===rid)||{};$('ico-titulo').textContent='Comparativo — '+(r.titulo||'');
  renderComparativoISO();abrirModal('modal-iso-comparar');
}
function versaoISO(rid,n){return versoesDe(rid).find(v=>v.versao===n)||(icoPrevia&&icoPrevia.versao===n?icoPrevia:null);}
/* --- motor do comparativo --- */
const chaveTrecho=t=>semAcento(String(t)).toLowerCase().replace(/[^a-z0-9§º°]+/g,' ').trim();
function paragrafosLei(t){return String(t||'').replace(/\r/g,'').split(/\n+/).map(x=>x.replace(/\s+/g,' ').trim()).filter(Boolean);}
// LCS genérico em listas de chaves; devolve [['=',i,j]|['-',i]|['+',j]]
function lcsOps(A,B){
  const ops=[];let i0=0,j0=0,iF=A.length,jF=B.length;
  while(i0<iF&&j0<jF&&A[i0]===B[j0]){ops.push(['=',i0,j0]);i0++;j0++;}
  const fim=[];while(iF>i0&&jF>j0&&A[iF-1]===B[jF-1]){iF--;jF--;fim.unshift(['=',iF,jF]);}
  const n=iF-i0,m=jF-j0;
  if(n*m>12e6){// texto enorme: casa pelo conteúdo (sem ordem fina)
    const pos=new Map();for(let j=j0;j<jF;j++){if(!pos.has(B[j]))pos.set(B[j],[]);pos.get(B[j]).push(j);}
    let j=j0;for(let i=i0;i<iF;i++){const l=(pos.get(A[i])||[]).filter(x=>x>=j);if(l.length){while(j<l[0])ops.push(['+',j++]);ops.push(['=',i,j++]);}else ops.push(['-',i]);}
    while(j<jF)ops.push(['+',j++]);return ops.concat(fim);
  }
  const L=new Uint32Array((n+1)*(m+1)),W=m+1;
  for(let i=n-1;i>=0;i--)for(let j=m-1;j>=0;j--)L[i*W+j]=A[i0+i]===B[j0+j]?L[(i+1)*W+j+1]+1:Math.max(L[(i+1)*W+j],L[i*W+j+1]);
  let i=0,j=0;while(i<n&&j<m){if(A[i0+i]===B[j0+j]){ops.push(['=',i0+i,j0+j]);i++;j++;}else if(L[(i+1)*W+j]>=L[i*W+j+1])ops.push(['-',i0+i++]);else ops.push(['+',j0+j++]);}
  while(i<n)ops.push(['-',i0+i++]);while(j<m)ops.push(['+',j0+j++]);
  return ops.concat(fim);
}
function semelhanca(a,b){const x=new Set(chaveTrecho(a).split(' ')),y=new Set(chaveTrecho(b).split(' '));let c=0;x.forEach(w=>{if(y.has(w))c++;});return c/Math.max(1,Math.max(x.size,y.size));}
function diffPalavras(a,b){
  const ta=String(a).split(/(\s+)/).filter(x=>x!==''),tb=String(b).split(/(\s+)/).filter(x=>x!=='');
  if(ta.length*tb.length>400000)return[`<del>${esc(a)}</del>`,`<ins>${esc(b)}</ins>`];
  const ops=lcsOps(ta.map(chaveTrecho),tb.map(chaveTrecho));let ha='',hb='';
  ops.forEach(o=>{if(o[0]==='=')ha+=esc(ta[o[1]]),hb+=esc(tb[o[2]]);else if(o[0]==='-')ha+=/^\s+$/.test(ta[o[1]])?ta[o[1]]:`<del>${esc(ta[o[1]])}</del>`;else hb+=/^\s+$/.test(tb[o[1]])?tb[o[1]]:`<ins>${esc(tb[o[1]])}</ins>`;});
  return[ha.replace(/<\/del>(\s*)<del>/g,'$1'),hb.replace(/<\/ins>(\s*)<ins>/g,'$1')];
}
// linhas do comparativo: {t:'igual'|'alt'|'exc'|'inc', a, b, art}
function compararTextosLei(textoA,textoB){
  const A=paragrafosLei(textoA),B=paragrafosLei(textoB);
  const ops=lcsOps(A.map(chaveTrecho),B.map(chaveTrecho)),linhas=[];
  let k=0;
  while(k<ops.length){
    if(ops[k][0]==='='){linhas.push({t:'igual',a:A[ops[k][1]],b:B[ops[k][2]]});k++;continue;}
    const dels=[],ins=[];while(k<ops.length&&ops[k][0]!=='='){(ops[k][0]==='-'?dels:ins).push(ops[k][1]);k++;}
    // junta o que saiu com o que entrou parecido (= redação alterada)
    let j=0;const usados=new Set();
    dels.forEach(i=>{let melhor=-1,nota=0.35;for(let q=j;q<ins.length&&q<j+6;q++){if(usados.has(q))continue;const s=semelhanca(A[i],B[ins[q]]);if(s>nota){nota=s;melhor=q;}}
      if(melhor<0){linhas.push({t:'exc',a:A[i]});return;}
      for(let q=j;q<melhor;q++)if(!usados.has(q)){linhas.push({t:'inc',b:B[ins[q]]});usados.add(q);}
      usados.add(melhor);j=melhor+1;linhas.push({t:'alt',a:A[i],b:B[ins[melhor]]});});
    ins.forEach((x,q)=>{if(!usados.has(q))linhas.push({t:'inc',b:B[x]});});
  }
  // artigo de referência de cada linha (o último "Art. N" visto)
  let artA='',artB='';
  linhas.forEach(l=>{const ma=l.a&&l.a.match(/^(Art\.?\s*\d+[ºo°]?(-[A-Z])?)/i),mb=l.b&&l.b.match(/^(Art\.?\s*\d+[ºo°]?(-[A-Z])?)/i);if(ma)artA=ma[1];if(mb)artB=mb[1];l.art=mb?mb[1]:ma?ma[1]:(l.b?artB:artA)||'';});
  return linhas;
}
function htmlComparativoISO(rid,na,nb,tudo){
  const va=versaoISO(rid,na),vb=versaoISO(rid,nb);if(!va||!vb)return'';
  if(!String(va.texto||'').trim()||!String(vb.texto||'').trim())return`<div class="info-box" style="display:block">A versão ${!String(va.texto||'').trim()?na:nb} foi guardada sem o texto. Registre o texto para ver o comparativo.</div>`;
  const ls=compararTextosLei(va.texto,vb.texto),c=t=>ls.filter(l=>l.t===t).length;
  const notas=[vb.resumo&&`<div><strong>O que mudou (resumo):</strong> ${esc(vb.resumo)}</div>`,vb.impacto&&`<div><strong>O que muda para nós:</strong> ${esc(vb.impacto)}</div>`].filter(Boolean).join('');
  let corpo='',iguais=0;
  const fechaIguais=()=>{if(iguais){corpo+=`<tr class="t-pulo"><td colspan="3">… ${iguais} trecho(s) sem mudança …</td></tr>`;iguais=0;}};
  ls.forEach(l=>{
    if(l.t==='igual'&&!tudo){iguais++;return;}
    fechaIguais();
    if(l.t==='igual')corpo+=`<tr><td class="tag cmp-igual">${esc(l.art)}</td><td>${esc(l.a)}</td><td>${esc(l.b)}</td></tr>`;
    else if(l.t==='alt'){const[ha,hb]=diffPalavras(l.a,l.b);corpo+=`<tr class="t-alt"><td class="tag"><span class="cmp-alt">Alterado</span><br>${esc(l.art)}</td><td class="a">${ha}</td><td class="b">${hb}</td></tr>`;}
    else if(l.t==='exc')corpo+=`<tr class="t-exc"><td class="tag"><span class="cmp-exc">Retirado</span><br>${esc(l.art)}</td><td class="a"><del>${esc(l.a)}</del></td><td></td></tr>`;
    else corpo+=`<tr class="t-inc"><td class="tag"><span class="cmp-inc">Incluído</span><br>${esc(l.art)}</td><td></td><td class="b"><ins>${esc(l.b)}</ins></td></tr>`;});
  fechaIguais();
  const mud=c('alt')+c('exc')+c('inc');
  return`${notas?`<div class="cmp-notas">${notas}</div>`:''}
    <div class="cmp-res"><span class="cmp-alt">${c('alt')} alterado(s)</span><span class="cmp-inc">${c('inc')} incluído(s)</span><span class="cmp-exc">${c('exc')} retirado(s)</span><span class="cmp-igual">${c('igual')} sem mudança</span></div>
    ${mud?'':'<div class="info-box" style="display:block">Os dois textos são iguais (fora espaços e pontuação).</div>'}
    <div class="tabela-wrap" style="max-height:62vh;overflow:auto"><table class="cmp-tab"><thead><tr><th style="width:92px">Trecho</th><th>v${esc(va.versao)} — ${esc(va.nome)}${va.vigencia?' ('+esc(fmtData(va.vigencia))+')':''}</th><th>v${esc(vb.versao)} — ${esc(vb.nome)}${vb.vigencia?' ('+esc(fmtData(vb.vigencia))+')':''}</th></tr></thead><tbody>${corpo}</tbody></table></div>
    <div class="dica" style="margin-top:6px">Riscado em vermelho = saiu · destacado em verde = entrou. O comparativo é automático pelo texto: confira os pontos importantes no texto oficial.</div>`;
}
function renderComparativoISO(){
  const rid=$('ico-a').dataset.rid;$('ico-corpo').innerHTML=htmlComparativoISO(rid,+$('ico-a').value,+$('ico-b').value,$('ico-tudo').checked);
}
function imprimirComparativoISO(){
  const w=window.open('','_blank');if(!w){alert('Permita pop-ups para este site.');return;}
  const css=[...document.querySelectorAll('style')].map(s=>s.textContent).join('\n').match(/\.cmp-[^{]+\{[^}]*\}/g)||[];
  w.document.write(`<!DOCTYPE html><html lang="pt-BR"><head><meta charset="UTF-8"><title>${esc($('ico-titulo').textContent)}</title><style>body{font-family:Calibri,Arial,sans-serif;font-size:12px;margin:16px}h1{font-size:16px;color:#0C4982}.tabela-wrap{max-height:none!important;overflow:visible!important}${css.join('')}.cmp-tab th{position:static}</style></head><body><h1>${esc($('ico-titulo').textContent)}</h1>${$('ico-corpo').innerHTML}<p style="font-size:10px;color:#777">Gerado pelo CRM Grupo BVEK em ${esc(new Date().toLocaleString('pt-BR'))}.</p></body></html>`);
  w.document.close();setTimeout(()=>w.print(),300);
}
// lei nova que altera/revoga/regulamenta uma lei que já está na lista
function requisitoAlteradoPor(nov){
  const t=`${nov.titulo||''} ${nov.ementa||''}`;
  const re=/(altera|revoga|regulamenta|d[áa] nova reda[çc][ãa]o|acrescenta|modifica|substitui)[^.;]{0,200}?(lei|decreto|resolu[çc][ãa]o|portaria|norma)[^0-9]{0,30}([\d.]{2,9})/gi;let m;const nums=[];
  while((m=re.exec(t)))nums.push(m[3].replace(/\./g,''));
  if(!nums.length)return null;
  return todosRequisitos.find(r=>r.ativo!==false&&nums.some(n=>n.length>=2&&String(r.titulo||'').replace(/\./g,'').match(new RegExp('(^|\\D)'+n+'(\\D|$)'))))||null;
}
function compararNovidadeISO(id){
  const x=isoNovidades.find(n=>n.id===id),r=x&&requisitoAlteradoPor(x);if(!r)return;
  abrirRequisito(r.id);
  abrirNovaVersaoISO({requisito_id:r.id,nome:x.titulo,link:x.link,vigencia:x.data_publicacao||'',publicacao:x.data_publicacao||'',resumo:x.ementa||''});
  window._ivNovidade=id;
}
function abrirConfigISO(){
  $('ic-termos').value=(isoConfig.termos||[]).join('\n');$('ic-locais').value=(isoConfig.localidades||['federal','rio.de.janeiro']).join(', ');
  $('ic-dias').value=isoConfig.dias_busca||30;$('ic-ultimo').textContent=isoConfig.ultimo_resultado?'Última busca: '+isoConfig.ultimo_resultado:'';
  abrirModal('modal-iso-config');
}
async function salvarConfigISO(){
  const termos=[...new Set($('ic-termos').value.split('\n').map(t=>t.trim()).filter(Boolean))];
  if(!termos.length){alert('Informe pelo menos uma palavra.');return;}
  const localidades=$('ic-locais').value.split(/[,;\n]/).map(t=>t.trim().toLowerCase()).filter(Boolean);
  const dados={termos,localidades:localidades.length?localidades:['federal','rio.de.janeiro'],dias_busca:Math.min(365,Math.max(7,Math.round(Number($('ic-dias').value)||30))),atualizado_em:new Date().toISOString()};
  const{error}=await sb.from('iso_config').update(dados).eq('id',1);if(erroSB(error))return;
  Object.assign(isoConfig,dados);fecharModal('modal-iso-config');toast('Palavras da busca salvas');
}
function exportarISO(){
  // v79: uma linha por obrigação (formato da matriz que o auditor confere); lei sem obrigação sai numa linha só
  // v97: aplicabilidade, periodicidade, histórico de avaliações e tarefa aberta
  const l=[['Lei / norma / requisito','Órgão','ISO','Tipo','Esfera','Local','Empresas','Do que trata','Publicação','Prazo para atender','Adequação concluída em','Artigo','Obrigação (o que a lei exige)','Aplica-se a','Atividades','Aplicabilidade','Situação','Como cumprimos','Evidência','Responsável','Frequência','Repetir a cada (meses)','Próximo vencimento','Última avaliação','Histórico de avaliações','Tarefa aberta','Validação','Validado por','Tipo do validador','Registro','Validado em','Parecer / registro da validação','Última conferência geral','Próxima conferência geral','Link','Ativo']];
  const d=x=>x?fmtData(x):'',v97=v97Ok();
  const hist=o=>v97?avalDe(o.id).slice(0,8).map(a=>`${d(a.data)} ${ISO_TIPO_AVAL[a.tipo]||a.tipo}${a.situacao?': '+rotuloDe(ISO_SIT,a.situacao):''}${a.observacao?' — '+a.observacao:''}${a.avaliado_por?' ('+a.avaliado_por+')':''}`).join('\n'):'';
  const tarefa=o=>v97&&PERM.admin?tarefasAbertasObrig(o.id).map(t=>t.descricao+(t.data_prevista?' — prazo '+d(t.data_prevista):'')+(t.responsavel?' — '+t.responsavel:'')).join('\n'):'';
  todosRequisitos.slice().sort((a,b)=>String(a.titulo).localeCompare(String(b.titulo),'pt-BR')).forEach(r=>{
    const base=[r.titulo,r.orgao||'',r.norma==='ambas'?'9001 e 14001':r.norma,rotuloDe(ISO_TIPOS,r.tipo),ISO_ESF[r.esfera]||r.esfera,textoLocalISO(r),siglasEmpresas(r.empresas),r.ementa||'',d(r.data_publicacao),d(r.prazo_atender),d(r.adequado_em)];
    const fim=[d(r.ultima_revisao),d(r.proxima_revisao),r.link||'',r.ativo===false?'não':'sim'];
    const ob=obrigDe(r.id);
    if(!ob.length)l.push(base.concat(['','','','','',rotuloDe(ISO_SIT,r.situacao),r.como_atende||'',r.evidencia||'',r.responsavel||'','','','','','','','sem obrigações cadastradas','','','','',''],fim));
    else ob.forEach(o=>l.push(base.concat([o.artigo||'',o.obrigacao,o.aplicavel_a||'',ativDe(o).length?ativDe(o).map(rotuloAtiv).join(', '):'Todas',v97?rotuloDe(ISO_APLIC,aplicDe(o)):'',rotuloDe(ISO_SIT,o.situacao),o.como_atende||'',o.evidencia||'',o.responsavel||'',o.frequencia||'',
      o.periodicidade_meses||'',d(o.proximo_vencimento),d(o.ultima_avaliacao),hist(o),tarefa(o),
      ISO_VAL_ROT[validacaoObrig(o)],o.validado_nome||'',ISO_VAL_TIPO[o.validado_tipo]||'',o.validado_registro||'',d(o.validado_em),o.parecer||''],fim.slice(0,3),[o.ativo===false||r.ativo===false?'não':'sim'])));
  });
  planilha('BVK-GES-ISO-MATRIZ DE REQUISITOS LEGAIS','Requisitos',l);
}

/* v95: QUADRO PARA AUDITORIA — aplicabilidade legal por atividade (imprimir / salvar em PDF) */
function quadroAuditoriaISO(){
  if(!v95IsoOk()){alert('Rode antes as migrações v79 e v95 no Supabase.');return;}
  const emp=empresaAtual==='todas'?null:empresaAtual;
  const daEmpresa=ids=>!emp||!(ids||[]).length||(ids||[]).includes(emp);
  const leis=todosRequisitos.filter(r=>r.ativo!==false&&r.situacao!=='nao_aplicavel'&&daEmpresa(r.empresas));
  const linhas=[];leis.forEach(r=>obrigAtivasDe(r.id).filter(o=>o.situacao!=='nao_aplicavel'&&daEmpresa(o.empresas)).forEach(o=>linhas.push({r,o})));
  const semObrig=leis.filter(r=>!obrigAtivasDe(r.id).length);
  const ordEsf={federal:1,estadual:2,municipal:3,outro:4};
  const ordena=(a,b)=>(ordEsf[a.r.esfera]||9)-(ordEsf[b.r.esfera]||9)||String(textoLocalISO(a.r)).localeCompare(String(textoLocalISO(b.r)),'pt-BR')||String(a.r.titulo).localeCompare(String(b.r.titulo),'pt-BR')||(a.o.ordem||0)-(b.o.ordem||0);
  const locais=isoLocais.filter(l=>l.ativo!==false&&daEmpresa(l.empresas));
  const nomeEmp=emp?((empresaPorId(emp)||{}).nome||''):'Grupo BVEK (todas as empresas)';
  const h=esc,d=x=>x?fmtData(x):'';
  const sitTxt=o=>rotuloDe(ISO_SIT,o.situacao);
  const valTxt=o=>{const v=validacaoObrig(o);return v==='ok'?`${h(o.validado_nome||'')}${o.validado_registro?' ('+h(o.validado_registro)+')':''}<br>${h(ISO_VAL_TIPO[o.validado_tipo]||'')} · ${h(d(o.validado_em))}`:`<b>${h(ISO_VAL_ROT[v])}</b>`;};
  const tabela=lst=>`<table><thead><tr><th style="width:11%">Esfera / local</th><th style="width:17%">Requisito legal</th><th style="width:7%">Artigo</th><th style="width:22%">O que exige da empresa</th><th style="width:16%">Como cumprimos</th><th style="width:11%">Evidência</th><th style="width:7%">Situação</th><th style="width:9%">Validação</th></tr></thead><tbody>${
    lst.sort(ordena).map(({r,o})=>`<tr><td>${h(ISO_ESF[r.esfera]||r.esfera)}${r.esfera!=='federal'&&textoLocalISO(r)?'<br>'+h(textoLocalISO(r)):''}</td><td>${h(r.titulo)}${r.prazo_atender&&!r.adequado_em?`<br><i>prazo legal: ${h(d(r.prazo_atender))}</i>`:''}</td><td>${h(o.artigo||'')}</td><td>${h(o.obrigacao)}${o.frequencia?`<br><i>${h(o.frequencia)}</i>`:''}</td><td>${h(o.como_atende||'')}</td><td>${h(o.evidencia||'')}</td><td class="s-${h(o.situacao)}">${h(sitTxt(o))}${aplicDe(o)!=='direta'?`<br><i>${h(rotuloDe(ISO_APLIC,aplicDe(o)).toLowerCase())}</i>`:''}${o.periodicidade_meses?`<br><i>a cada ${o.periodicidade_meses} mês(es)${o.proximo_vencimento?'; próximo '+h(d(o.proximo_vencimento)):''}</i>`:''}</td><td>${valTxt(o)}</td></tr>`).join('')}</tbody></table>`;
  const resumo=ISO_ATIVIDADES.map(a=>{const l=linhas.filter(x=>ativDe(x.o).includes(a[0]));const at=l.filter(x=>x.o.situacao==='atendido').length;
    return`<tr><td><b>${h(a[1])}</b></td><td>${h(a[2])}</td><td style="text-align:center">${new Set(l.map(x=>x.r.id)).size}</td><td style="text-align:center">${l.length}</td><td style="text-align:center">${at} de ${l.length}</td></tr>`;}).join('');
  const gerais=linhas.filter(x=>!ativDe(x.o).length);
  const pend=linhas.filter(x=>x.o.situacao!=='atendido'&&aplicDe(x.o)!=='informativa');
  const prazo=leis.filter(r=>['vencido','alerta'].includes(prazoLegal(r).estado));
  const aval=linhas.filter(x=>aplicDe(x.o)!=='informativa'&&validacaoObrig(x.o)!=='ok');
  const v97=v97Ok(),idsLinhas=new Set(linhas.map(x=>x.o.id)),umAno=somarDias(hojeISO(),-365);
  const hist=v97?isoAval.filter(a=>idsLinhas.has(a.obrigacao_id)&&a.data>=umAno):[];
  const obPorId=Object.fromEntries(linhas.map(x=>[x.o.id,x]));
  const planos=v97&&PERM.admin?tarefasISO().filter(t=>t.status!=='feito'&&t.iso_tipo==='acao'&&(!t.iso_obrigacao_id||idsLinhas.has(t.iso_obrigacao_id))&&(t.iso_obrigacao_id||leis.some(r=>r.id===t.iso_requisito_id))):[];
  const venc=v97?linhas.filter(x=>aplicDe(x.o)!=='informativa'&&x.o.situacao!=='avaliar'&&x.o.proximo_vencimento&&x.o.proximo_vencimento<hojeISO()):[];
  const muniSem=locais.filter(l=>!leisDoLocal(l).length);
  const secoes=ISO_ATIVIDADES.map((a,i)=>{const l=linhas.filter(x=>ativDe(x.o).includes(a[0]));if(!l.length)return'';
    return`<h2>4.${i+1} ${h(a[1])}</h2><p class="desc">${h(a[2])}</p>${tabela(l)}`;}).join('');
  const html=`<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>Quadro de aplicabilidade legal - ${h(nomeEmp)}</title><style>
    @page{size:A4 landscape;margin:12mm}body{font-family:Arial,Helvetica,sans-serif;font-size:9.5pt;color:#222;margin:0}
    h1{font-size:15pt;margin:0 0 2px;color:#1E3A5F}h2{font-size:11.5pt;color:#1E3A5F;margin:16px 0 4px;border-bottom:1px solid #c9d3df;padding-bottom:2px}
    .sub{color:#555;margin:0 0 10px}.desc{margin:0 0 6px;color:#444}table{width:100%;border-collapse:collapse;margin:4px 0 8px}
    th,td{border:1px solid #c9d3df;padding:3px 5px;vertical-align:top;text-align:left}th{background:#eef2f7;font-size:8.5pt}
    td.s-atendido{color:#1b6e2e}td.s-nao_atendido{color:#b3261e;font-weight:bold}td.s-parcial,td.s-avaliar{color:#8a5a00}
    ul{margin:4px 0 8px 18px;padding:0}.barra{position:sticky;top:0;background:#fff;padding:6px 0;margin-bottom:6px}@media print{.barra{display:none}}
    ${CSS_QUEBRA_PAGINA}</style></head><body>
    <div class="barra"><button onclick="window.print()">Imprimir / salvar em PDF</button></div>
    <h1>Quadro de aplicabilidade legal por atividade</h1>
    <p class="sub">${h(nomeEmp)} · Sistema de gestão ISO 9001 / ISO 14001 · emitido em ${h(fmtData(hojeISO()))} pelo CRM (Gestão → Normas ISO)</p>
    <h2>1. Escopo: atividades da empresa e requisitos aplicáveis</h2>
    <table><thead><tr><th style="width:16%">Atividade</th><th>Descrição</th><th style="width:8%">Leis / normas</th><th style="width:8%">Obrigações</th><th style="width:10%">Atendidas</th></tr></thead><tbody>${resumo}
      <tr><td><b>Todas as atividades</b></td><td>Requisitos gerais da empresa (gestão de pessoas, saúde e segurança, cadastros e licenças).</td><td style="text-align:center">${new Set(gerais.map(x=>x.r.id)).size}</td><td style="text-align:center">${gerais.length}</td><td style="text-align:center">${gerais.filter(x=>x.o.situacao==='atendido').length} de ${gerais.length}</td></tr></tbody></table>
    <h2>2. Locais de atuação</h2>
    <p>${locais.length?locais.map(l=>h(l.municipio+'/'+l.uf)).join(' · '):'Nenhum município cadastrado.'}</p>
    <p class="desc">Aplicam-se as leis federais, as do estado de cada local e as dos municípios onde a empresa tem sede, unidade ou executa serviços.${muniSem.length?` Municípios ainda sem legislação municipal cadastrada: ${h(muniSem.map(l=>l.municipio).join(', '))}.`:''}</p>
    <h2>3. Como a aplicabilidade é definida e mantida</h2>
    <ul><li>Cada lei é desdobrada em obrigações (artigo e o que exige da empresa), ligadas às atividades acima; obrigação sem atividade vale para todas.</li>
      <li>Toda segunda-feira o sistema busca no LexML leis novas federais, estaduais e dos municípios de atuação; cada lei nova ou alterada tem prazo para atendimento (padrão de 90 dias a partir da publicação, ou o prazo da própria lei).</li>
      <li>A interpretação de cada obrigação é validada por especialista técnico habilitado; casos de dúvida jurídica exigem parecer de advogado. A conferência geral da matriz é feita a cada 12 meses.</li>
      <li>${v97?'A avaliação de atendimento (ISO 14001, 9.1.2) fica registrada no histórico de cada obrigação: data, situação, evidência, observação e quem avaliou. Obrigações periódicas (ex.: limpeza de reservatórios) têm vencimento calculado e geram tarefa com prazo para o responsável; a conclusão da tarefa entra no histórico.':'A avaliação de atendimento (ISO 14001, 9.1.2) fica registrada na data da última avaliação de cada obrigação, com a evidência correspondente.'}</li>
      ${v97?'<li>Cada obrigação é classificada como <b>direta</b> (obriga a própria empresa), <b>indireta</b> (obrigação de terceiro — fornecedor, destinador, fabricante — que a empresa controla e exige) ou <b>informativa</b> (referência sem obrigação, fora das pendências).</li><li>Obrigação não atendida ou atendida em parte recebe plano de ação (tarefa com responsável e prazo); concluído o plano, a obrigação é reavaliada.</li>':''}</ul>
    <h2>4. Requisitos por atividade</h2>
    ${secoes}
    ${gerais.length?`<h2>4.${ISO_ATIVIDADES.length+1} Todas as atividades (requisitos gerais)</h2>${tabela(gerais)}`:''}
    <h2>5. Pendências</h2>
    <ul><li>Obrigações não atendidas, em parte ou a avaliar: <b>${pend.length}</b> de ${linhas.length}.</li>
      <li>Obrigações aguardando validação ou parecer jurídico: <b>${aval.length}</b>.</li>
      <li>Leis com prazo legal vencido ou vencendo em até 30 dias: <b>${prazo.length}</b>${prazo.length?' — '+h(prazo.map(r=>r.titulo+' ('+d(r.prazo_atender)+')').join('; ')):''}.</li>
      ${semObrig.length?`<li>Leis ainda sem obrigações desdobradas: ${h(semObrig.map(r=>r.titulo).join('; '))}.</li>`:''}
      ${v97?`<li>Obrigações periódicas com vencimento passado: <b>${venc.length}</b>${venc.length?' — '+h(venc.map(x=>(x.o.artigo?x.o.artigo+' ':'')+x.r.titulo.split(' — ')[0]+' ('+d(x.o.proximo_vencimento)+')').join('; ')):''}.</li>`:''}</ul>
    ${v97&&PERM.admin?`<h2>6. Planos de ação em andamento</h2>${planos.length?`<table><thead><tr><th style="width:40%">Ação</th><th style="width:30%">Requisito legal</th><th style="width:15%">Responsável</th><th style="width:15%">Prazo</th></tr></thead><tbody>${planos.sort((a,b)=>String(a.data_prevista||'9').localeCompare(String(b.data_prevista||'9'))).map(t=>{const x=obPorId[t.iso_obrigacao_id];const r=x?x.r:todosRequisitos.find(q=>q.id===t.iso_requisito_id);return`<tr><td>${h(String(t.descricao).replace(/^ISO[^:]*:\s*/,''))}</td><td>${h(r?r.titulo:'')}${x&&x.o.artigo?' — '+h(x.o.artigo):''}</td><td>${h(t.responsavel||'')}</td><td>${h(t.data_prevista?fmtData(t.data_prevista):'')}</td></tr>`;}).join('')}</tbody></table>`:'<p>Nenhum plano de ação em aberto.</p>'}`:''}
    ${v97?`<h2>${PERM.admin?'7':'6'}. Histórico de avaliações (últimos 12 meses)</h2>${hist.length?`<table><thead><tr><th style="width:9%">Data</th><th style="width:25%">Requisito legal</th><th style="width:12%">Registro</th><th style="width:10%">Situação</th><th style="width:31%">Evidência / observação</th><th style="width:13%">Por</th></tr></thead><tbody>${hist.map(a=>{const x=obPorId[a.obrigacao_id];return`<tr><td>${h(d(a.data))}</td><td>${h(x?x.r.titulo:'')}${x&&x.o.artigo?' — '+h(x.o.artigo):''}</td><td>${h(ISO_TIPO_AVAL[a.tipo]||a.tipo)}</td><td>${h(a.situacao?rotuloDe(ISO_SIT,a.situacao):'')}</td><td>${h([a.evidencia,a.observacao].filter(Boolean).join(' · '))}</td><td>${h(a.avaliado_por||'')}</td></tr>`;}).join('')}</tbody></table>`:'<p>Nenhuma avaliação registrada nos últimos 12 meses.</p>'}`:''}
    </body></html>`;
  const w=window.open('','_blank');if(!w){alert('Permita pop-ups para este site.');return;}
  w.document.open();w.document.write(html);w.document.close();
}

/* ---------- v79: LOCAIS DE ATUAÇÃO, OBRIGAÇÕES, VALIDAÇÃO E PRAZO LEGAL ---------- */
// Pedido da consultoria da certificação: legislação de todos os municípios onde atuamos,
// o requisito aplicável (obrigação) de cada lei e o atendimento dentro do prazo legal
// (padrão: 90 dias da publicação) — a conferência geral a cada 12 meses continua como extra.
const ISO_PRAZO_DIAS=90,ISO_PRAZO_ALERTA=30;
const UF_NOMES={AC:'Acre',AL:'Alagoas',AP:'Amapá',AM:'Amazonas',BA:'Bahia',CE:'Ceará',DF:'Distrito Federal',ES:'Espírito Santo',GO:'Goiás',MA:'Maranhão',MT:'Mato Grosso',MS:'Mato Grosso do Sul',MG:'Minas Gerais',PA:'Pará',PB:'Paraíba',PR:'Paraná',PE:'Pernambuco',PI:'Piauí',RJ:'Rio de Janeiro',RN:'Rio Grande do Norte',RS:'Rio Grande do Sul',RO:'Rondônia',RR:'Roraima',SC:'Santa Catarina',SP:'São Paulo',SE:'Sergipe',TO:'Tocantins'};
const ISO_STOP=new Set(['de','do','da','dos','das','e']);
const slugLex=s=>semAcento(String(s||'')).toLowerCase().replace(/[^a-z0-9]+/g,'.').split('.').filter(p=>p&&!ISO_STOP.has(p)).join('.');
const UF_POR_SLUG=Object.fromEntries(Object.entries(UF_NOMES).map(([uf,n])=>[slugLex(n),uf]));
const ISO_VAL_ROT={ok:'Validada',pendente:'Aguardando validação',parecer:'Aguardando parecer jurídico'};
const ISO_VAL_TIPO={especialista:'Especialista técnico',advogado:'Advogado'};
let isoLocais=[],isoObrig=[],isoValid=[],v79IsoOk=true,obEditId=null,obRequisito=null,lcEditId=null,vlEditId=null;
// v95: atividades da empresa (aplicabilidade por atividade; obrigação sem atividade = todas)
const ISO_ATIVIDADES=[
  ['escritorio','Escritório','Escritório administrativo: atendimento, propostas, gestão de pessoas e documentos; consumo de água e energia, ar-condicionado, resíduos comuns, recicláveis e eletrônicos.'],
  ['oficina','Oficina de apoio','Oficina interna de pequenos ajustes em equipamentos e ferramentas (aperto, troca de peças simples), sem óleos nem combustíveis; manutenção de máquinas e veículos feita por oficinas terceirizadas.'],
  ['obras','Obras e manutenção predial','Obras, reformas e manutenção predial nos clientes: resíduos da construção civil, trabalho em altura, eletricidade, máquinas e áreas de vivência.'],
  ['areas_verdes','Paisagismo e áreas verdes','Implantação e manutenção de áreas verdes: plantio, jardinagem, adubação, irrigação e controle de vegetação.'],
  ['manejo_arboreo','Poda e manejo de árvores','Poda, supressão e transplante de árvores: autorizações ambientais, motosserra, trabalho em altura e fauna.'],
  ['capina','Roçada e capina','Roçada e capina manual e mecânica (roçadeira, enxada). A empresa não realiza capina química.'],
  ['residuos','Resíduos','Separação, armazenamento, transporte e destinação dos resíduos de todas as atividades (MTR, CDF, logística reversa, coleta seletiva).']];
const rotuloAtiv=k=>(ISO_ATIVIDADES.find(a=>a[0]===k)||[k,k])[1];
const ativDe=o=>Array.isArray(o&&o.atividades)?o.atividades:[];
const v95IsoOk=()=>v79IsoOk&&(!isoObrig.length||'atividades' in isoObrig[0]);
const obrigNaAtividade=(o,a)=>!a||!ativDe(o).length||ativDe(o).includes(a);
const AVISO_V79='<div class="info-box" style="display:block">Para usar locais de atuação, obrigações, validação e prazo legal, rode antes a migração <code>supabase/migracao_crm_v79_requisitos_legais_obrigacoes_prazo.sql</code> no Supabase.</div>';
async function carregarV79ISO(){
  const[l,o,v]=await Promise.all([sb.from('iso_locais').select('*').order('municipio'),
    sb.from('iso_obrigacoes').select('*').order('ordem').order('criado_em'),sb.from('iso_validadores').select('*').order('nome')]);
  const e=l.error||o.error||v.error;
  if(e){v79IsoOk=false;if(!/iso_locais|iso_obrigacoes|iso_validadores|schema cache|does not exist/i.test(e.message||''))console.warn(e);isoLocais=[];isoObrig=[];isoValid=[];return;}
  v79IsoOk=true;isoLocais=l.data||[];isoObrig=o.data||[];isoValid=v.data||[];
  await carregarV97ISO();
}
const obrigDe=rid=>isoObrig.filter(o=>o.requisito_id===rid);
const obrigAtivasDe=rid=>obrigDe(rid).filter(o=>o.ativo!==false);
// validação da interpretação: ok · pendente · parecer (só vale com advogado)
function validacaoObrig(o){if(!o.validado_em)return o.precisa_parecer?'parecer':'pendente';if(o.precisa_parecer&&o.validado_tipo!=='advogado')return'parecer';return'ok';}
const isoObrigAValidar=()=>isoObrig.filter(o=>o.ativo!==false&&aplicDe(o)!=='informativa'&&validacaoObrig(o)!=='ok'&&(todosRequisitos.find(r=>r.id===o.requisito_id)||{}).ativo!==false);
// situação da lei a partir das obrigações
function situacaoPelasObrig(rid){
  const l=obrigAtivasDe(rid);if(!l.length)return null;
  // v97: referência informativa não conta na situação da lei
  const ap=l.filter(o=>o.situacao!=='nao_aplicavel'&&aplicDe(o)!=='informativa');
  if(!ap.length)return l.every(o=>o.situacao==='nao_aplicavel')?'nao_aplicavel':null;
  const t=new Set(ap.map(o=>o.situacao));
  if(t.has('nao_atendido'))return'nao_atendido';
  if(t.size===1)return[...t][0];
  if(t.has('avaliar'))return'avaliar';
  return'parcial';
}
async function sincronizarSituacaoLei(rid){
  const s=situacaoPelasObrig(rid),r=todosRequisitos.find(x=>x.id===rid);
  if(s&&r&&r.situacao!==s){const{error}=await sb.from('iso_requisitos').update({situacao:s,atualizado_em:new Date().toISOString()}).eq('id',rid);if(!error)r.situacao=s;}
  return s;
}
// prazo legal da lei: sem · ok · alerta (≤30 dias) · vencido · adequado
function prazoLegal(r){
  if(!r||!r.prazo_atender)return{estado:'sem'};
  if(r.adequado_em)return{estado:'adequado'};
  const d=diasAte(r.prazo_atender);return{estado:d<0?'vencido':d<=ISO_PRAZO_ALERTA?'alerta':'ok',dias:d};
}
const isoPrazoPendente=()=>todosRequisitos.filter(r=>r.ativo!==false&&r.situacao!=='nao_aplicavel'&&['vencido','alerta'].includes(prazoLegal(r).estado));
function etiquetaDias(d){return`<span class="badge ${d<0?'badge-atraso':d<=ISO_PRAZO_ALERTA?'badge-hoje':'badge-cinza'}">${d<0?'vencido há '+(-d)+' dia(s)':d===0?'vence hoje':'faltam '+d+' dia(s)'}</span>`;}
function htmlPrazoLegal(r){
  const p=prazoLegal(r);if(p.estado==='sem')return'—';
  if(p.estado==='adequado')return`${esc(fmtData(r.prazo_atender))} <span class="badge badge-ok">adequado em ${esc(fmtData(r.adequado_em))}</span>`;
  return`${esc(fmtData(r.prazo_atender))} ${etiquetaDias(p.dias)}`;
}
function prazoNovidade(x){const base=x.data_publicacao||String(x.encontrado_em||'').slice(0,10)||hojeISO();return somarDias(base,ISO_PRAZO_DIAS);}
// local de uma lei do LexML pela URN (urn:lex:br;estado;municipio:esfera:…)
function localDaUrnISO(urn){
  const m=String(urn||'').match(/^urn:lex:([^:]+):([^:]+)/i);if(!m)return{};
  const seg=m[1].toLowerCase().split(';');if(seg.length<2)return{};
  const uf=UF_POR_SLUG[slugLex(seg[1])]||'';let municipio='';
  if(seg[2]){const sm=slugLex(seg[2]),l=isoLocais.find(x=>String(x.uf||'').toUpperCase()===uf&&slugLex(x.municipio)===sm);
    municipio=l?l.municipio:seg[2].split('.').map(p=>ISO_STOP.has(p)?p:p.charAt(0).toUpperCase()+p.slice(1)).join(' ');}
  return{uf,municipio};
}
function textoLocalISO(r){
  if(r.esfera==='federal')return'Brasil';
  if(r.esfera==='estadual')return r.uf?(UF_NOMES[r.uf]||r.uf):'';
  if(r.esfera==='municipal')return(r.municipio||'município não informado')+(r.uf?'/'+r.uf:'');
  return'';
}
const mesmoMunicipio=(r,l)=>r.esfera==='municipal'&&slugLex(r.municipio)===slugLex(l.municipio)&&String(r.uf||'RJ').toUpperCase()===String(l.uf||'').toUpperCase();
const leisDoLocal=l=>todosRequisitos.filter(r=>r.ativo!==false&&mesmoMunicipio(r,l));
const locaisSemLei=()=>isoLocais.filter(l=>l.ativo!==false&&!leisDoLocal(l).length);
function checksEmpresasIds(el,sel){el.innerHTML=todasEmpresas.map(e=>`<label style="display:inline-flex;gap:6px;align-items:center;font-weight:500;white-space:nowrap"><input type="checkbox" style="width:auto;flex:none;margin:0" value="${esc(e.id)}" ${sel.has(e.id)?'checked':''}> ${esc(e.sigla)} — ${esc(e.nome)}</label>`).join('');}
const siglasEmpresas=ids=>(ids||[]).length?(ids||[]).map(id=>(empresaPorId(id)||{}).sigla||'').filter(Boolean).join(', '):'Todas';

/* campos de local e prazo na janela da lei */
function rqLocalVisivel(){
  const esf=$('rq-esfera').value;
  $('rq-uf-box').style.display=['estadual','municipal'].includes(esf)?'':'none';
  $('rq-mun-box').style.display=esf==='municipal'?'':'none';
  const uf=$('rq-uf').value||'RJ';
  $('dl-iso-municipios').innerHTML=isoLocais.filter(l=>l.ativo!==false&&String(l.uf).toUpperCase()===uf).map(l=>`<option value="${esc(l.municipio)}">`).join('');
}
function rqPrazoSugerido(){
  const pub=$('rq-pub').value;if(!pub||$('rq-prazo').value)return;
  $('rq-prazo').value=somarDias(pub,ISO_PRAZO_DIAS);if(!$('rq-prazo-obs').value.trim())$('rq-prazo-obs').value='padrão: publicação + 90 dias';
}
function ivPrazoSugerido(){const pub=$('iv-pub').value;if(pub&&!$('iv-prazo').value)$('iv-prazo').value=somarDias(pub,ISO_PRAZO_DIAS);}

/* obrigações da lei */
function renderObrigacoesRequisito(rid){
  const box=$('rq-obrig-box');$('rq-obrig-novo').style.display=rid?'none':'';box.style.display=rid?'':'none';
  $('rq-sit').disabled=false;$('rq-sit-dica').textContent='';
  if(!rid)return;
  if(!v79IsoOk){$('rq-obrig').innerHTML=AVISO_V79;box.querySelector('button').style.display='none';return;}
  box.querySelector('button').style.display='';
  const l=obrigDe(rid).slice().sort((a,b)=>(a.ativo===false)-(b.ativo===false)||(a.ordem||0)-(b.ordem||0));
  const s=situacaoPelasObrig(rid);
  if(s){$('rq-sit').value=s;$('rq-sit').disabled=true;$('rq-sit-dica').textContent='Calculada pelas obrigações abaixo.';}
  const corVal={ok:'badge-ok',pendente:'badge-cinza',parecer:'badge-atraso'};
  $('rq-obrig').innerHTML=l.length?`<div class="tabela-wrap"><table class="tabela"><thead><tr><th>Artigo</th><th>O que a lei exige</th><th>Situação</th><th>Validação</th><th>Evidência</th></tr></thead><tbody>${l.map(o=>{const v=validacaoObrig(o);return`<tr class="${o.ativo===false?'inativo':''}" data-ob="${esc(o.id)}" style="cursor:pointer">
      <td style="white-space:nowrap">${esc(o.artigo||'—')}</td>
      <td>${esc(o.obrigacao)}${o.aplicavel_a?`<div class="dica" style="margin:0">Aplica-se a: ${esc(o.aplicavel_a)}</div>`:''}${v95IsoOk()?`<div style="margin-top:3px">${(ativDe(o).length?ativDe(o):['todas']).map(a=>`<span class="badge badge-cinza" style="margin:0 4px 2px 0">${esc(a==='todas'?'Todas as atividades':rotuloAtiv(a))}</span>`).join('')}</div>`:''}${o.como_atende?`<div style="font-size:12px;margin-top:2px">Como cumprimos: ${esc(o.como_atende)}</div>`:''}</td>
      <td>${esc(rotuloDe(ISO_SIT,o.situacao))}${o.ultima_avaliacao?`<div class="dica" style="margin:0">avaliada em ${esc(fmtData(o.ultima_avaliacao))}</div>`:''}${htmlPeriodoObrig(o)}${aplicDe(o)!=='direta'?`<div><span class="badge badge-cinza">${esc(rotuloDe(ISO_APLIC,aplicDe(o)))}</span></div>`:''}</td>
      <td><span class="badge ${corVal[v]}">${esc(ISO_VAL_ROT[v])}</span>${o.validado_em?`<div class="dica" style="margin:0">${esc(o.validado_nome||'')} · ${esc(fmtData(o.validado_em))}</div>`:''}</td>
      <td>${esc(o.evidencia||'')}</td></tr>`;}).join('')}</tbody></table></div>`
    :'<p class="vazio">Nenhuma obrigação cadastrada. Leia a lei e cadastre o que ela exige da empresa (um item por artigo ou exigência).</p>';
  $('rq-obrig').querySelectorAll('[data-ob]').forEach(tr=>tr.onclick=()=>abrirObrigacaoISO(tr.dataset.ob));
}
function abrirObrigacaoISO(id){
  if(!v79IsoOk){alert('Rode antes a migração v79 no Supabase.');return;}
  const rid=id?(isoObrig.find(o=>o.id===id)||{}).requisito_id:rqEditId;if(!rid)return;
  obEditId=id||null;obRequisito=rid;
  const o=id?isoObrig.find(x=>x.id===id):null,r=todosRequisitos.find(x=>x.id===rid)||{};
  const v=(k,d='')=>o&&o[k]!=null?o[k]:d;
  preencherSelect($('ob-sit'),ISO_SIT);pessoasDatalist();
  $('ob-titulo-modal').textContent=o?(o.artigo?o.artigo+' — ':'')+'Obrigação':'Nova obrigação';
  $('ob-sub').textContent=r.titulo||'';
  $('ob-artigo').value=v('artigo');$('ob-sit').value=v('situacao','avaliar');$('ob-obrig').value=v('obrigacao');$('ob-aplica').value=v('aplicavel_a');
  $('ob-como').value=v('como_atende');$('ob-evid').value=v('evidencia');$('ob-resp').value=v('responsavel',r.responsavel||'');$('ob-freq').value=v('frequencia');
  $('ob-aval').value=v('ultima_avaliacao');$('ob-ativo').checked=!o||o.ativo!==false;
  checksEmpresasIds($('ob-empresas'),new Set(o&&o.empresas||[]));
  $('ob-ativ-box').style.display=v95IsoOk()?'':'none';
  {const sel=new Set(ativDe(o));$('ob-atividades').innerHTML=ISO_ATIVIDADES.map(a=>`<label style="display:inline-flex;gap:6px;align-items:center;font-weight:500;white-space:nowrap"><input type="checkbox" style="width:auto;flex:none;margin:0" value="${esc(a[0])}" ${sel.has(a[0])?'checked':''}> ${esc(a[1])}</label>`).join('');}
  {const st=new Set((o&&o.tags)||[]);$('ob-tags').innerHTML=ISO_TAGS.map(t=>`<label style="display:inline-flex;gap:6px;align-items:center;font-weight:500;white-space:nowrap"><input type="checkbox" style="width:auto;flex:none;margin:0" value="${esc(t[0])}" ${st.has(t[0])?'checked':''}> ${esc(t[1])}</label>`).join('');}
  // validação
  const ativos=isoValid.filter(x=>x.ativo!==false||(o&&x.id===o.validador_id));
  $('ob-validador').innerHTML='<option value="">— ainda não validada —</option>'+ativos.map(x=>`<option value="${esc(x.id)}">${esc(x.nome)} — ${esc(ISO_VAL_TIPO[x.tipo]||x.tipo)}${x.registro?' ('+esc(x.registro)+')':''}</option>`).join('');
  $('ob-validador').value=v('validador_id');$('ob-valid-em').value=v('validado_em');$('ob-parecer').value=v('parecer');$('ob-valid-obs').value=v('validacao_obs');
  $('ob-parecer-obrig').checked=!!(o&&o.precisa_parecer);
  const consultoria=!PERM.admin;
  ['ob-validador','ob-valid-em','ob-parecer'].forEach(k=>$(k).disabled=consultoria);
  const st=o?validacaoObrig(o):'pendente';
  $('ob-valid-info').innerHTML=(consultoria?'A consultoria cadastra e ajusta as obrigações; a validação da interpretação é feita pelo especialista ou advogado da empresa (o administrador registra aqui). ':'')+
    (o&&o.validado_em?`Validada por <strong>${esc(o.validado_nome||'')}</strong> (${esc(ISO_VAL_TIPO[o.validado_tipo]||o.validado_tipo||'')}${o.validado_registro?', '+esc(o.validado_registro):''}) em ${esc(fmtData(o.validado_em))}. `:'')+
    (st==='parecer'?'<strong>Aguardando parecer jurídico.</strong> ':'')+
    (!isoValid.length&&!consultoria?'Cadastre primeiro quem valida em <strong>Quem valida</strong>.':'');
  $('ob-btn-excluir').style.display=o&&PERM.admin?'':'none';$('ob-btn-avaliado').style.display=o?'':'none';
  preencherV97Obrig(o);
  abrirModal('modal-iso-obrig');if(!o)setTimeout(()=>$('ob-artigo').focus(),50);
}
async function salvarObrigacaoISO(avaliadoHoje){
  const rid=obRequisito;if(!rid)return;
  const obrigacao=$('ob-obrig').value.trim();if(!obrigacao){alert('Escreva o que a lei exige da empresa.');return;}
  const o=obEditId?isoObrig.find(x=>x.id===obEditId):null;
  const d={requisito_id:rid,artigo:$('ob-artigo').value.trim()||null,obrigacao,aplicavel_a:$('ob-aplica').value.trim()||null,
    empresas:[...$('ob-empresas').querySelectorAll('input:checked')].map(i=>i.value),situacao:$('ob-sit').value,
    como_atende:$('ob-como').value.trim()||null,evidencia:$('ob-evid').value.trim()||null,responsavel:$('ob-resp').value.trim()||null,
    frequencia:$('ob-freq').value.trim()||null,ultima_avaliacao:avaliadoHoje?hojeISO():($('ob-aval').value||null),
    precisa_parecer:$('ob-parecer-obrig').checked,validacao_obs:$('ob-valid-obs').value.trim()||null,ativo:$('ob-ativo').checked,atualizado_em:new Date().toISOString()};
  d.tags=[...$('ob-tags').querySelectorAll('input:checked')].map(i=>i.value);
  if(v95IsoOk())d.atividades=[...$('ob-atividades').querySelectorAll('input:checked')].map(i=>i.value);
  // v97: aplicabilidade, periodicidade e registro no histórico de avaliações
  let aval=null;
  if(v97Ok()){
    d.aplicabilidade=$('ob-aplic').value||'direta';
    const pm=Math.round(Number($('ob-period').value));d.periodicidade_meses=pm>=1&&pm<=120?pm:null;
    if($('ob-period').value&&!d.periodicidade_meses){alert('Repetir a cada: use de 1 a 120 meses (ou deixe vazio).');return;}
    const obs=$('ob-obs-aval').value.trim()||null;
    const sitMudou=o?o.situacao!==d.situacao:d.situacao!=='avaliar';
    const dataMudou=o?!!(d.ultima_avaliacao&&d.ultima_avaliacao!==o.ultima_avaliacao):!!d.ultima_avaliacao;
    if(avaliadoHoje||sitMudou||dataMudou||obs){
      const data=dataMudou&&!avaliadoHoje?d.ultima_avaliacao:hojeISO();
      if(!d.ultima_avaliacao||data>d.ultima_avaliacao)d.ultima_avaliacao=data;
      aval={tipo:'avaliacao',data,situacao:d.situacao,evidencia:d.evidencia,observacao:obs,avaliado_por:quemSou(),origem:'manual'};
    }
  }
  const textoMudou=o&&o.validado_em&&((o.obrigacao||'')!==obrigacao||(o.artigo||'')!==(d.artigo||''));
  if(PERM.admin){
    const vid=$('ob-validador').value||null,vem=$('ob-valid-em').value||null,val=vid?isoValid.find(x=>x.id===vid):null;
    if(vem&&!vid){alert('Escolha quem validou (ou apague a data da validação).');return;}
    const mudouValid=!o||(o.validador_id||null)!==vid||(o.validado_em||null)!==vem;
    if(textoMudou&&!mudouValid){
      if(!confirm('O texto da obrigação mudou depois de validado. A validação será retirada e precisa ser feita de novo. Continuar?'))return;
      Object.assign(d,{validador_id:null,validado_tipo:null,validado_nome:null,validado_registro:null,validado_em:null});
    }else{
      d.validador_id=vid;d.validado_em=vid?(vem||hojeISO()):null;
      d.validado_tipo=val?val.tipo:null;d.validado_nome=val?val.nome:null;d.validado_registro=val?(val.registro||null):null;
      d.parecer=$('ob-parecer').value.trim()||null;
      if(val&&d.precisa_parecer&&val.tipo!=='advogado'&&!confirm('Esta obrigação precisa de parecer jurídico e quem validou não é advogado. Ela continua como "aguardando parecer jurídico". Salvar assim mesmo?'))return;
    }
  }else if(textoMudou&&!confirm('O texto da obrigação mudou depois de validado. A validação será retirada e o administrador terá de registrar a nova validação. Continuar?'))return;
  let r;
  if(obEditId)r=await sb.from('iso_obrigacoes').update(d).eq('id',obEditId);
  else r=await sb.from('iso_obrigacoes').insert(Object.assign(d,{ordem:obrigDe(rid).length+1,criado_por:quemSou()})).select('id').single();
  if(erroSB(r.error))return;
  if(aval){const ra=await sb.from('iso_avaliacoes').insert(Object.assign(aval,{obrigacao_id:obEditId||r.data.id}));
    if(ra.error)alert('A obrigação foi salva, mas a avaliação não entrou no histórico: '+(ra.error.message||ra.error));}
  fecharModal('modal-iso-obrig');
  await carregarV79ISO();await sincronizarSituacaoLei(rid);
  if(PERM.admin&&v97Ok())await carregarAtividades();
  renderObrigacoesRequisito(rid);renderISO();atualizarBadgeGestao();toast('Obrigação salva');
}
function obrigacaoAvaliadaHoje(){salvarObrigacaoISO(true);}
async function excluirObrigacaoISO(){
  if(!PERM.admin||!obEditId||!confirm('Excluir esta obrigação? (Se deixou de valer, prefira desmarcar "Ativa" — o histórico fica para o auditor.)'))return;
  const rid=obRequisito;const{error}=await sb.from('iso_obrigacoes').delete().eq('id',obEditId);if(erroSB(error))return;
  fecharModal('modal-iso-obrig');await carregarV79ISO();await sincronizarSituacaoLei(rid);renderObrigacoesRequisito(rid);renderISO();atualizarBadgeGestao();toast('Excluída');
}

/* ---------- v97: HISTÓRICO DE AVALIAÇÕES, APLICABILIDADE, PERIODICIDADE E TAREFAS ---------- */
// Ideias tiradas das propostas de consultoria (não contratadas): histórico das avaliações de
// atendimento, classificação direta/indireta/informativa, obrigações periódicas com tarefa
// sincronizada (o banco cria e recria a tarefa; concluir registra no histórico) e planos de ação
// sugeridos a partir da matriz.
const ISO_APLIC=[['direta','Direta'],['indireta','Indireta'],['informativa','Informativa']];
const ISO_APLIC_DICA={direta:'Direta: a lei obriga a própria empresa (ex.: emitir o MTR, limpar a caixa d’água).',
  indireta:'Indireta: a obrigação é de terceiro (fornecedor, destinador, fabricante, cliente); a empresa controla e exige o comprovante.',
  informativa:'Informativa: referência ou boa prática, sem obrigação para a empresa. Não conta na situação da lei nem nas pendências.'};
const ISO_TIPO_AVAL={avaliacao:'Avaliação',execucao:'Execução (periódica)',acao:'Plano de ação concluído'};
const ISO_SUG_CAT={acao:['Plano de ação','badge-atraso'],prazo:['Prazo legal','badge-atraso'],reavaliar:['Reavaliar','badge-hoje'],avaliar:['Avaliar','badge-cinza'],validar:['Validar','badge-cinza']};
let isoAval=[],v97IsoOk=true,isoSug=[],isoSugAberto=false;
const aplicDe=o=>(o&&o.aplicabilidade)||'direta';
const obrigConta=o=>o.ativo!==false&&aplicDe(o)!=='informativa';
const v97Ok=()=>v79IsoOk&&v97IsoOk&&(!isoObrig.length||'aplicabilidade' in isoObrig[0]);
const avalDe=oid=>isoAval.filter(a=>a.obrigacao_id===oid);
const tarefasISO=()=>(Array.isArray(todasAtividades)?todasAtividades:[]).filter(a=>a.iso_obrigacao_id||a.iso_requisito_id);
const tarefasAbertasObrig=oid=>tarefasISO().filter(a=>a.iso_obrigacao_id===oid&&a.status!=='feito');
const curtoISO=(t,n)=>{t=String(t||'').replace(/\s+/g,' ').trim();return t.length>n?t.slice(0,n-1)+'…':t;};
const leiCurtaISO=r=>String((r&&r.titulo)||'').split(' — ')[0];
async function carregarV97ISO(){
  const r=await sb.from('iso_avaliacoes').select('*').order('data',{ascending:false}).order('criado_em',{ascending:false});
  if(r.error){v97IsoOk=false;isoAval=[];return;}
  v97IsoOk=true;isoAval=r.data||[];
}
function mesesDaFrequencia(t){
  t=semAcento(String(t||'')).toLowerCase();
  if(/mensal/.test(t))return 1;if(/trimestral/.test(t))return 3;if(/semestral/.test(t))return 6;
  if(/2 anos|bienal/.test(t))return 24;if(/anual/.test(t))return 12;return null;
}
function sugerirPeriodoISO(){if(!v97Ok()||$('ob-period').value)return;const m=mesesDaFrequencia($('ob-freq').value);if(m)$('ob-period').value=m;}
function dicaAplicISO(){$('ob-aplic-dica').textContent=ISO_APLIC_DICA[$('ob-aplic').value]||'';}
function htmlPeriodoObrig(o){
  if(!o.periodicidade_meses)return'';
  const d=o.proximo_vencimento?diasAte(o.proximo_vencimento):null;
  const aviso=o.situacao==='avaliar'||o.situacao==='nao_aplicavel'||aplicDe(o)==='informativa'?'':d!=null&&d<0?' <span class="badge badge-atraso">vencida</span>':d!=null&&d<=30?' <span class="badge badge-hoje">vence em breve</span>':'';
  return`<div class="dica" style="margin:0">repete a cada ${o.periodicidade_meses} ${o.periodicidade_meses===1?'mês':'meses'}${o.proximo_vencimento&&o.situacao!=='avaliar'?' · próximo '+esc(fmtData(o.proximo_vencimento)):''}${aviso}</div>`;
}

/* janela da obrigação: aplicabilidade, periodicidade, histórico e tarefas */
function preencherV97Obrig(o){
  const ok=v97Ok();
  ['ob-aplic-campo','ob-aplic-dica','ob-period-campo','ob-prox-campo','ob-obs-campo','ob-v97'].forEach(k=>$(k).style.display=ok?'':'none');
  if(!ok)return;
  preencherSelect($('ob-aplic'),ISO_APLIC);$('ob-aplic').value=aplicDe(o);dicaAplicISO();
  $('ob-period').value=o&&o.periodicidade_meses?o.periodicidade_meses:'';
  $('ob-prox').value=o&&o.proximo_vencimento?fmtData(o.proximo_vencimento)+(o.situacao==='avaliar'?' (depois de avaliada)':''):'';
  $('ob-obs-aval').value='';
  renderHistObrig(o);renderTarefasObrig(o);
}
function renderHistObrig(o){
  const l=o?avalDe(o.id):[];
  $('ob-hist').innerHTML=!o?'<p class="dica">O histórico começa na primeira avaliação desta obrigação.</p>'
    :l.length?`<div class="tabela-wrap"><table class="tabela"><thead><tr><th>Data</th><th>Registro</th><th>Situação</th><th>Evidência / observação</th><th>Por</th></tr></thead><tbody>${l.map(a=>`<tr>
      <td style="white-space:nowrap">${esc(fmtData(a.data))}</td><td>${esc(ISO_TIPO_AVAL[a.tipo]||a.tipo)}${a.origem==='tarefa'?'<div class="dica" style="margin:0">pela aba Tarefas</div>':''}</td>
      <td>${a.situacao?esc(rotuloDe(ISO_SIT,a.situacao)):'—'}</td><td>${esc([a.evidencia,a.observacao].filter(Boolean).join(' · '))}</td><td>${esc(a.avaliado_por||'')}</td></tr>`).join('')}</tbody></table></div>`
    :'<p class="dica">Nenhuma avaliação registrada ainda. Mudar a situação, a data da última avaliação ou clicar "Avaliado hoje" registra aqui.</p>';
}
function renderTarefasObrig(o){
  $('ob-tf-box').style.display=PERM.admin?'':'none';if(!PERM.admin)return;
  if(!o){$('ob-tarefas').innerHTML='<p class="dica">Salve a obrigação para ligar tarefas a ela.</p>';return;}
  const l=tarefasISO().filter(a=>a.iso_obrigacao_id===o.id).sort((a,b)=>(a.status==='feito')-(b.status==='feito')||String(a.data_prevista||'9').localeCompare(String(b.data_prevista||'9')));
  const per=o.periodicidade_meses?(o.situacao==='avaliar'?'A tarefa da próxima execução é criada sozinha depois que a obrigação for avaliada (atendida, em parte ou não atendida).':aplicDe(o)==='informativa'?'Referência informativa não gera tarefa.':'A tarefa da próxima execução é criada e atualizada sozinha; ao ser concluída, entra no histórico e a seguinte é criada.'):'';
  $('ob-tarefas').innerHTML=(per?`<p class="dica" style="margin:0 0 6px">${esc(per)}</p>`:'')+
    (l.length?`<div class="tabela-wrap"><table class="tabela"><thead><tr><th>Tarefa</th><th>Prazo</th><th>Responsável</th><th>Coluna</th><th></th></tr></thead><tbody>${l.map(t=>`<tr class="${t.status==='feito'?'inativo':''}">
      <td>${esc(t.descricao)}<div class="dica" style="margin:0">${t.iso_tipo==='periodica'?'execução periódica':t.iso_tipo==='acao'?'plano de ação':'avaliação'}</div></td>
      <td style="white-space:nowrap">${t.data_prevista?esc(fmtData(t.data_prevista)):'—'}</td><td>${esc(t.responsavel||'')}</td><td>${esc(STATUS_TAREFA_LABEL[t.status]||t.status)}</td>
      <td><button class="btn-link" data-tf-iso="${esc(t.id)}">abrir</button></td></tr>`).join('')}</tbody></table></div>`:'')+
    `<div style="margin-top:6px"><button class="btn-sec" onclick="novoPlanoAcaoObrig()">+ Tarefa de plano de ação</button></div>`;
  $('ob-tarefas').querySelectorAll('[data-tf-iso]').forEach(b=>b.onclick=()=>abrirTarefaDaISO(b.dataset.tfIso));
}
function abrirTarefaDaISO(id){abrirTarefa(id);}
function sugestaoAcaoObrig(o,r){
  const hoje=hojeISO();
  return{cat:'acao',marcado:true,descricao:`ISO plano de ação: ${curtoISO(o.obrigacao,100)} (${leiCurtaISO(r)})`,
    detalhes:detalhesTarefaISO(r,o)+`\nSituação: ${rotuloDe(ISO_SIT,o.situacao)}. Ao concluir, o CRM registra no histórico da obrigação e sugere reavaliá-la.`,
    prazo:r.prazo_atender&&!r.adequado_em&&r.prazo_atender>=hoje?r.prazo_atender:somarDias(hoje,30),
    responsavel:o.responsavel||r.responsavel||'',prioridade:o.situacao==='nao_atendido'?'alta':'normal',
    iso_obrigacao_id:o.id,iso_requisito_id:r.id,iso_tipo:'acao',lei:r.titulo};
}
function detalhesTarefaISO(r,o){
  return[`Requisito legal: ${r.titulo}`,o&&o.artigo?`Artigo: ${o.artigo}`:'',o?`O que exige: ${o.obrigacao}`:'',o&&o.como_atende?`Como cumprimos hoje: ${o.como_atende}`:'',o&&o.evidencia?`Evidência: ${o.evidencia}`:'','Detalhes em Gestão → Normas ISO.'].filter(Boolean).join('\n');
}
async function novoPlanoAcaoObrig(){
  const o=isoObrig.find(x=>x.id===obEditId),r=o&&todosRequisitos.find(x=>x.id===o.requisito_id);if(!o||!r)return;
  const c=await criarTarefasISO([sugestaoAcaoObrig(o,r)]);if(!c||!c.length)return;
  toast('Tarefa criada — ajuste o que precisar');abrirTarefaDaISO(c[0].id);
}
async function criarTarefasISO(lista){
  const linhas=lista.map((x,i)=>({tipo:'tarefa',descricao:x.descricao,detalhes:x.detalhes||null,status:'a_fazer',prioridade:x.prioridade||'normal',
    responsavel:x.responsavel||null,data_prevista:x.prazo?localParaISO(x.prazo+'T09:00'):null,visibilidade:'equipe',etiquetas:x.etiquetas||['ISO'],
    criado_por:usuario?usuario.email:null,ordem:Date.now()/1000+i/1000,iso_obrigacao_id:x.iso_obrigacao_id||null,iso_requisito_id:x.iso_requisito_id||null,iso_tipo:x.iso_tipo}));
  const r=await sb.from('atividades').insert(linhas).select('id');if(erroSB(r.error))return null;
  await carregarAtividades();return r.data||[];
}

/* sugestões de tarefas a partir da matriz */
function sugestoesISO(){
  if(!PERM.admin||!v97Ok())return[];
  const abertas=tarefasISO().filter(a=>a.status!=='feito'),hoje=hojeISO(),s=[];
  isoObrig.forEach(o=>{
    const r=todosRequisitos.find(x=>x.id===o.requisito_id);if(!r||r.ativo===false||r.situacao==='nao_aplicavel'||!obrigConta(o))return;
    const temAberta=t=>abertas.some(a=>a.iso_obrigacao_id===o.id&&a.iso_tipo===t);
    const ultAcao=avalDe(o.id).find(a=>a.tipo==='acao');
    const reavaliarAntes=ultAcao&&(!o.ultima_avaliacao||o.ultima_avaliacao<=ultAcao.data);
    if(['nao_atendido','parcial'].includes(o.situacao)&&!temAberta('acao')&&!reavaliarAntes)s.push(sugestaoAcaoObrig(o,r));
    if(ultAcao&&o.situacao!=='atendido'&&(!o.ultima_avaliacao||o.ultima_avaliacao<=ultAcao.data)&&!temAberta('avaliacao')&&!temAberta('acao'))
      s.push({cat:'reavaliar',marcado:true,descricao:`ISO reavaliar: ${curtoISO(o.obrigacao,100)} (${leiCurtaISO(r)})`,
        detalhes:detalhesTarefaISO(r,o)+`\nO plano de ação foi concluído em ${fmtData(ultAcao.data)}. Confira a evidência e registre a nova avaliação na obrigação.`,
        prazo:somarDias(hoje,7),responsavel:o.responsavel||r.responsavel||'',iso_obrigacao_id:o.id,iso_requisito_id:r.id,iso_tipo:'avaliacao',lei:r.titulo});
  });
  todosRequisitos.filter(r=>r.ativo!==false&&r.situacao!=='nao_aplicavel').forEach(r=>{
    const daLei=et=>abertas.some(a=>a.iso_requisito_id===r.id&&!a.iso_obrigacao_id&&(a.etiquetas||[]).includes(et));
    const p=prazoLegal(r);
    if(['vencido','alerta'].includes(p.estado)&&!daLei('Prazo legal'))
      s.push({cat:'prazo',marcado:true,descricao:`ISO prazo legal: adequar à ${leiCurtaISO(r)}`,
        detalhes:detalhesTarefaISO(r,null)+`\nPrazo para atender: ${fmtData(r.prazo_atender)}. Ao concluir, preencha "Adequação concluída em" na lei.`,
        prazo:r.prazo_atender<hoje?somarDias(hoje,7):r.prazo_atender,responsavel:r.responsavel||'',prioridade:p.estado==='vencido'?'urgente':'alta',
        iso_requisito_id:r.id,iso_tipo:'acao',etiquetas:['ISO','Prazo legal'],lei:r.titulo});
    const ob=obrigAtivasDe(r.id).filter(obrigConta);
    const av=ob.filter(o=>o.situacao==='avaliar');
    if(av.length&&!daLei('Avaliação'))
      s.push({cat:'avaliar',marcado:false,descricao:`ISO avaliar ${av.length} obrigação(ões): ${leiCurtaISO(r)}`,
        detalhes:detalhesTarefaISO(r,null)+'\nObrigações a avaliar:\n'+av.map(o=>'• '+(o.artigo?o.artigo+' — ':'')+o.obrigacao).join('\n')+'\nPara cada uma: confirmar se se aplica, como cumprimos e a evidência, e registrar a avaliação na obrigação.',
        prazo:somarDias(hoje,30),responsavel:r.responsavel||'',iso_requisito_id:r.id,iso_tipo:'avaliacao',etiquetas:['ISO','Avaliação'],lei:r.titulo});
    const vl=ob.filter(o=>o.situacao!=='nao_aplicavel'&&validacaoObrig(o)!=='ok');
    if(vl.length&&!daLei('Validação'))
      s.push({cat:'validar',marcado:false,descricao:`ISO validar a interpretação de ${vl.length} obrigação(ões): ${leiCurtaISO(r)}`,
        detalhes:detalhesTarefaISO(r,null)+'\nObrigações a validar:\n'+vl.map(o=>'• '+(o.artigo?o.artigo+' — ':'')+o.obrigacao+(o.precisa_parecer?' (precisa de parecer jurídico)':'')).join('\n')+'\nO especialista (ou o advogado, quando indicado) confirma a leitura; o administrador registra a validação na obrigação.',
        prazo:somarDias(hoje,30),responsavel:'',iso_requisito_id:r.id,iso_tipo:'avaliacao',etiquetas:['ISO','Validação'],lei:r.titulo});
  });
  const ord={prazo:0,acao:1,reavaliar:2,avaliar:3,validar:4};
  return s.sort((a,b)=>ord[a.cat]-ord[b.cat]||String(a.prazo).localeCompare(String(b.prazo)));
}
function renderSugestoesISO(){
  const box=$('iso-sugestoes');if(!box)return;
  if(!PERM.admin||!v97Ok()){box.innerHTML='';return;}
  isoSug=sugestoesISO();pessoasDatalist();
  const abertas=tarefasISO().filter(a=>a.status!=='feito').sort((a,b)=>String(a.data_prevista||'9').localeCompare(String(b.data_prevista||'9')));
  const atras=abertas.filter(a=>a.data_prevista&&new Date(a.data_prevista)<fimDoDia()).length;
  const marc=isoSug.filter(x=>x.marcado).length;
  box.innerHTML=`<details class="painel" style="margin-top:10px" id="iso-sug-det" ${isoSugAberto?'open':''}><summary style="cursor:pointer"><strong>Tarefas das normas ISO</strong> — ${abertas.length} aberta(s) na aba Tarefas${atras?` · <span style="color:var(--perigo,#c0392b)">${atras} com prazo vencido ou para hoje</span>`:''} · ${isoSug.length} sugestão(ões)${marc?` (${marc} recomendada(s))`:''}</summary>
    <div class="dica" style="margin:8px 0">O CRM sugere tarefas a partir da matriz: plano de ação para obrigação não atendida ou atendida em parte, adequação de lei nova dentro do prazo legal, reavaliação depois de um plano de ação concluído, e avaliação e validação das obrigações pendentes. As obrigações periódicas (ex.: limpeza da caixa d’água) criam a própria tarefa sozinhas depois de avaliadas. Concluir a tarefa na aba Tarefas registra no histórico da obrigação.</div>
    ${isoSug.length?`<div class="tabela-wrap"><table class="tabela"><thead><tr><th><input type="checkbox" id="iso-sug-todas" title="Marcar / desmarcar todas"></th><th>Tipo</th><th>Tarefa sugerida</th><th>Prazo</th><th>Responsável</th></tr></thead><tbody>${isoSug.map((x,i)=>`<tr>
      <td><input type="checkbox" data-sg="${i}" ${x.marcado?'checked':''}></td><td><span class="badge ${ISO_SUG_CAT[x.cat][1]}">${esc(ISO_SUG_CAT[x.cat][0])}</span></td>
      <td>${esc(x.descricao)}${x.prioridade&&x.prioridade!=='normal'?` <span class="dica">· prioridade ${esc(x.prioridade)}</span>`:''}</td>
      <td><input type="date" data-sg-pz="${i}" value="${esc(x.prazo||'')}" style="width:140px"></td>
      <td><input type="text" data-sg-resp="${i}" value="${esc(x.responsavel||'')}" list="dl-pessoas-ms" style="width:160px"></td></tr>`).join('')}</tbody></table></div>
      <div style="display:flex;gap:8px;justify-content:flex-end;margin-top:8px"><button class="btn-salvar" onclick="criarSugeridasISO()">Criar tarefas marcadas</button></div>`:'<p class="vazio">Nenhuma tarefa a sugerir agora.</p>'}
    ${abertas.length?`<div class="secao">Abertas na aba Tarefas</div><div class="tabela-wrap"><table class="tabela"><thead><tr><th>Prazo</th><th>Tarefa</th><th>Responsável</th><th>Coluna</th><th></th></tr></thead><tbody>${abertas.slice(0,40).map(t=>`<tr>
      <td style="white-space:nowrap">${t.data_prevista?esc(fmtData(t.data_prevista)):'—'}${t.data_prevista&&new Date(t.data_prevista)<fimDoDia()?' <span class="badge badge-atraso">vencida</span>':''}</td>
      <td>${esc(t.descricao)}</td><td>${esc(t.responsavel||'')}</td><td>${esc(STATUS_TAREFA_LABEL[t.status]||t.status)}</td><td><button class="btn-link" data-sg-tf="${esc(t.id)}">abrir</button></td></tr>`).join('')}</tbody></table></div>${abertas.length>40?`<p class="dica">… e mais ${abertas.length-40} na aba Tarefas (etiqueta ISO).</p>`:''}`:''}
  </details>`;
  const det=$('iso-sug-det');det.addEventListener('toggle',()=>{isoSugAberto=det.open;});
  const todas=$('iso-sug-todas');if(todas){const cks=[...box.querySelectorAll('[data-sg]')];const acerta=()=>{const n=cks.filter(c=>c.checked).length;todas.checked=n===cks.length;todas.indeterminate=n>0&&n<cks.length;};acerta();
    todas.onchange=()=>{cks.forEach(c=>c.checked=todas.checked);acerta();};cks.forEach(c=>c.addEventListener('change',acerta));}
  box.querySelectorAll('[data-sg-tf]').forEach(b=>b.onclick=()=>abrirTarefa(b.dataset.sgTf));
}
async function criarSugeridasISO(){
  const box=$('iso-sugestoes');
  const l=[...box.querySelectorAll('[data-sg]:checked')].map(c=>{const i=+c.dataset.sg;return Object.assign({},isoSug[i],{
    prazo:(box.querySelector(`[data-sg-pz="${i}"]`)||{}).value||isoSug[i].prazo,responsavel:((box.querySelector(`[data-sg-resp="${i}"]`)||{}).value||'').trim()});});
  if(!l.length){alert('Marque as tarefas que quer criar.');return;}
  const c=await criarTarefasISO(l);if(!c)return;
  renderISO();toast(`${c.length} tarefa(s) criada(s) na aba Tarefas`);
}

/* janela da tarefa: de onde ela veio */
function infoISOTarefa(a){
  const el=$('tf-m-iso');if(!el)return;
  if(!a||!(a.iso_obrigacao_id||a.iso_requisito_id)){el.style.display='none';el.innerHTML='';return;}
  const o=a.iso_obrigacao_id?isoObrig.find(x=>x.id===a.iso_obrigacao_id):null;
  const r=todosRequisitos.find(x=>x.id===(a.iso_requisito_id||(o&&o.requisito_id)));
  const efeito=a.iso_tipo==='periodica'?'Ao concluir, o CRM registra a execução no histórico da obrigação e cria a próxima tarefa.'
    :a.iso_tipo==='acao'&&a.iso_obrigacao_id?'Ao concluir, o CRM registra o plano de ação no histórico da obrigação e sugere reavaliá-la.'
    :a.iso_tipo==='avaliacao'?'A avaliação é registrada na própria obrigação, em Gestão → Normas ISO.':'';
  el.style.display='';
  el.innerHTML=`<strong>Requisito legal (normas ISO)</strong>${r?': '+esc(r.titulo):''}${o?`<br>${o.artigo?esc(o.artigo)+' — ':''}${esc(curtoISO(o.obrigacao,220))}`:''}${efeito?`<br>${esc(efeito)}`:''}`+
    (PERM.gestao&&r?` <button class="btn-link" id="tf-m-iso-abrir">abrir na Gestão</button>`:'');
  const b=$('tf-m-iso-abrir');if(b)b.onclick=()=>{fecharModal('modal-tarefa');abrirRequisito(r.id);if(o)abrirObrigacaoISO(o.id);};
}

/* locais de atuação */
function abrirLocaisISO(){
  if(!v79IsoOk){alert('Rode antes a migração v79 no Supabase.');return;}
  preencherSelect($('lc-uf'),Object.keys(UF_NOMES).map(u=>[u,u+' — '+UF_NOMES[u]]));
  limparLocalISO();renderLocaisISO();abrirModal('modal-iso-locais');
}
function limparLocalISO(){lcEditId=null;$('lc-mun').value='';$('lc-uf').value='RJ';$('lc-obs').value='';$('lc-ativo').checked=true;
  const vb=todasEmpresas.find(e=>e.sigla==='VB');checksEmpresasIds($('lc-empresas'),new Set(vb?[vb.id]:[]));}
function editarLocalISO(id,base){
  const l=id?isoLocais.find(x=>x.id===id):base;if(!l)return;lcEditId=id||null;
  $('lc-mun').value=l.municipio||'';$('lc-uf').value=(l.uf||'RJ').toUpperCase();$('lc-obs').value=l.observacoes||'';$('lc-ativo').checked=l.ativo!==false;
  if(id)checksEmpresasIds($('lc-empresas'),new Set(l.empresas||[]));
  $('lc-mun').focus();
}
async function salvarLocalISO(){
  const municipio=$('lc-mun').value.trim().replace(/\s+/g,' ');if(!municipio){alert('Informe o município.');return;}
  const d={municipio,uf:$('lc-uf').value||'RJ',empresas:[...$('lc-empresas').querySelectorAll('input:checked')].map(i=>i.value),
    observacoes:$('lc-obs').value.trim()||null,ativo:$('lc-ativo').checked,atualizado_em:new Date().toISOString()};
  const r=lcEditId?await sb.from('iso_locais').update(d).eq('id',lcEditId):await sb.from('iso_locais').insert(Object.assign(d,{origem:window._lcDeCliente?'cliente':'manual',criado_por:quemSou()}));
  window._lcDeCliente=false;
  if(r.error&&/duplicate|iso_locais_uk/i.test(r.error.message||'')){alert('Este município já está na lista.');return;}
  if(erroSB(r.error))return;
  await carregarV79ISO();limparLocalISO();renderLocaisISO();renderISO();atualizarBadgeGestao();toast('Município salvo. A próxima busca de leis já inclui ele.');
}
// cidade escrita no local do contrato ou no endereço do cliente
function cidadeDoTextoISO(t){
  const txt=String(t||''),n=' '+semAcento(txt).toLowerCase().replace(/[^a-z0-9]+/g,' ')+' ';
  const cad=isoLocais.filter(x=>x.ativo!==false).sort((a,b)=>b.municipio.length-a.municipio.length)
    .find(x=>n.includes(' '+semAcento(x.municipio).toLowerCase().replace(/[^a-z0-9]+/g,' ')+' '));
  if(cad)return{municipio:cad.municipio,uf:cad.uf,status:'cadastrado'};
  const ms=[...txt.matchAll(/([A-Za-zÀ-ÿ'][A-Za-zÀ-ÿ' .]{1,40}?)\s*[\/–-]\s*([A-Z]{2})\b/g)].filter(m=>UF_NOMES[m[2]]);
  if(ms.length){const m=ms[ms.length-1];return{municipio:m[1].trim(),uf:m[2],status:'fora'};}
  if(/(,|-|–)\s*RJ\s*\.?\s*$/.test(txt.trim()))return{municipio:'Rio de Janeiro',uf:'RJ',status:'provavel'};
  return null;
}
function clientesLocaisISO(){
  if(!PERM.admin)return[];
  const porCli=new Map();
  (todosProjetos||[]).forEach(p=>{if(!p.cliente_id)return;const a=porCli.get(p.cliente_id)||[];if(p.local&&String(p.local).trim())a.push(String(p.local).trim());porCli.set(p.cliente_id,a);});
  const l=[];
  porCli.forEach((locs,cid)=>{
    const c=(todosClientes||[]).find(x=>x.id===cid);if(!c)return;
    const textos=locs.length?[...new Set(locs)]:[c.endereco||''],vistos=new Set();
    textos.forEach(t=>{const cd=cidadeDoTextoISO(t),k=cd?cd.municipio+'/'+cd.uf:'?'+t;if(vistos.has(k))return;vistos.add(k);
      l.push({cliente:c,texto:t,cidade:cd,status:cd?cd.status:'sem'});});
  });
  return l;
}
const cidadesForaISO=()=>{const m=new Map();clientesLocaisISO().filter(x=>x.status==='fora').forEach(x=>{const k=slugLex(x.cidade.municipio)+'|'+x.cidade.uf;if(!m.has(k))m.set(k,Object.assign({clientes:[]},x.cidade));m.get(k).clientes.push(x.cliente);});return[...m.values()];};
function renderLocaisISO(){
  const ordem=isoLocais.slice().sort((a,b)=>(a.ativo===false)-(b.ativo===false)||String(a.municipio).localeCompare(String(b.municipio),'pt-BR'));
  const ufs=[...new Set(isoLocais.filter(l=>l.ativo!==false).map(l=>String(l.uf).toUpperCase()))];
  const nEst=uf=>todosRequisitos.filter(r=>r.ativo!==false&&r.esfera==='estadual'&&String(r.uf||'').toUpperCase()===uf).length;
  $('lc-lista').innerHTML=(ufs.length?`<div class="dica" style="margin:0 0 6px">${ufs.map(u=>`Estado ${esc(u)}: ${nEst(u)} lei(s) estadual(is) na matriz`).join(' · ')}</div>`:'')+
    `<div class="tabela-wrap"><table class="tabela"><thead><tr><th>Município</th><th>UF</th><th>Empresas</th><th>Leis municipais na matriz</th><th></th></tr></thead><tbody>${ordem.map(l=>{const n=leisDoLocal(l).length;return`<tr class="${l.ativo===false?'inativo':''}">
      <td><strong>${esc(l.municipio)}</strong>${l.observacoes?`<div class="dica" style="margin:0">${esc(l.observacoes)}</div>`:''}</td><td>${esc(l.uf)}</td><td>${esc(siglasEmpresas(l.empresas))}</td>
      <td>${n?n:'<span class="badge badge-atraso">nenhuma</span> <span class="dica">cadastre a legislação municipal</span>'}</td>
      <td style="white-space:nowrap"><button class="btn-link" data-lc-ver="${esc(l.id)}">ver leis</button> <button class="btn-link" data-lc-ed="${esc(l.id)}">alterar</button></td></tr>`;}).join('')||'<tr><td colspan="5" class="vazio">Nenhum município cadastrado.</td></tr>'}</tbody></table></div>`;
  $('lc-lista').querySelectorAll('[data-lc-ed]').forEach(b=>b.onclick=()=>editarLocalISO(b.dataset.lcEd));
  $('lc-lista').querySelectorAll('[data-lc-ver]').forEach(b=>b.onclick=()=>{const l=isoLocais.find(x=>x.id===b.dataset.lcVer);fecharModal('modal-iso-locais');$('iso-esfera').value='';renderISO();$('iso-local').value='mun:'+slugLex(l.municipio)+'|'+String(l.uf).toUpperCase();renderISO();});
  // clientes com contrato: cidade fora da lista
  if(!PERM.admin){$('lc-clientes').innerHTML='';return;}
  const cl=clientesLocaisISO(),fora=cl.filter(x=>x.status==='fora'),prov=cl.filter(x=>x.status==='provavel'),sem=cl.filter(x=>x.status==='sem');
  const linha=x=>`<tr><td>${esc(x.cliente.codigo||'')} ${esc(x.cliente.nome||'')}</td><td>${esc(x.texto||'(sem endereço)')}</td><td>${x.cidade?esc(x.cidade.municipio+'/'+x.cidade.uf):'—'}</td></tr>`;
  $('lc-clientes').innerHTML=`<div class="secao">Clientes com contrato: onde executamos</div>
    <div class="dica" style="margin:0 0 6px">O CRM lê o local de cada contrato (ou o endereço do cliente) e aponta as cidades que ainda não estão na lista. ${cl.length-fora.length-prov.length-sem.length} de ${cl.length} local(is) já batem com um município cadastrado.</div>
    ${fora.length?`<div class="painel" style="margin:6px 0"><strong>Cidades fora da lista (${cidadesForaISO().length})</strong><div class="tabela-wrap"><table class="tabela"><thead><tr><th>Cidade</th><th>Clientes</th><th></th></tr></thead><tbody>${cidadesForaISO().map((c,i)=>`<tr><td><strong>${esc(c.municipio)}/${esc(c.uf)}</strong></td><td>${esc(c.clientes.map(x=>(x.codigo||'')+' '+(x.nome||'')).join(', '))}</td><td><button class="btn-salvar" style="padding:5px 10px;font-size:12px" data-lc-inc="${i}">Incluir na lista</button></td></tr>`).join('')}</tbody></table></div></div>`:'<p class="dica">Nenhum contrato em cidade fora da lista.</p>'}
    ${prov.length?`<details style="margin:6px 0"><summary>Endereço só com "RJ" — provavelmente Rio de Janeiro (${prov.length})</summary><div class="tabela-wrap"><table class="tabela"><tbody>${prov.map(linha).join('')}</tbody></table></div></details>`:''}
    ${sem.length?`<details style="margin:6px 0"><summary>Sem cidade no local do contrato nem no endereço do cliente (${sem.length}) — vale preencher</summary><div class="tabela-wrap"><table class="tabela"><tbody>${sem.map(linha).join('')}</tbody></table></div></details>`:''}`;
  const cf=cidadesForaISO();
  $('lc-clientes').querySelectorAll('[data-lc-inc]').forEach(b=>b.onclick=()=>{const c=cf[+b.dataset.lcInc];limparLocalISO();editarLocalISO(null,{municipio:c.municipio,uf:c.uf,observacoes:'Contrato de '+c.clientes.map(x=>x.codigo||x.nome).join(', ')});window._lcDeCliente=true;$('lc-mun').scrollIntoView({block:'center'});});
}

/* quem valida */
function abrirValidadoresISO(){
  if(!v79IsoOk){alert('Rode antes a migração v79 no Supabase.');return;}
  $('vl-form').style.display=PERM.admin?'':'none';limparValidadorISO();renderValidadoresISO();abrirModal('modal-iso-validadores');
}
function limparValidadorISO(){vlEditId=null;['vl-nome','vl-formacao','vl-registro','vl-comprovante','vl-contato'].forEach(k=>$(k).value='');$('vl-tipo').value='especialista';$('vl-ativo').checked=true;}
function renderValidadoresISO(){
  const n=id=>isoObrig.filter(o=>o.validador_id===id&&o.ativo!==false).length;
  $('vl-lista').innerHTML=`<div class="tabela-wrap"><table class="tabela"><thead><tr><th>Nome</th><th>Tipo</th><th>Formação / registro</th><th>Comprovante</th><th>Obrigações validadas</th><th></th></tr></thead><tbody>${isoValid.map(v=>`<tr class="${v.ativo===false?'inativo':''}">
    <td><strong>${esc(v.nome)}</strong>${v.contato?`<div class="dica" style="margin:0">${esc(v.contato)}</div>`:''}</td><td>${esc(ISO_VAL_TIPO[v.tipo]||v.tipo)}</td>
    <td>${esc(v.formacao||'')}${v.registro?`<div class="dica" style="margin:0">${esc(v.registro)}</div>`:''}</td>
    <td>${v.comprovante?esc(v.comprovante):'<span class="badge badge-atraso">falta</span>'}</td><td>${n(v.id)}</td>
    <td>${PERM.admin?`<button class="btn-link" data-vl-ed="${esc(v.id)}">alterar</button>`:''}</td></tr>`).join('')||'<tr><td colspan="6" class="vazio">Ninguém cadastrado ainda.</td></tr>'}</tbody></table></div>`;
  $('vl-lista').querySelectorAll('[data-vl-ed]').forEach(b=>b.onclick=()=>{const v=isoValid.find(x=>x.id===b.dataset.vlEd);if(!v)return;vlEditId=v.id;
    $('vl-nome').value=v.nome||'';$('vl-tipo').value=v.tipo||'especialista';$('vl-formacao').value=v.formacao||'';$('vl-registro').value=v.registro||'';
    $('vl-comprovante').value=v.comprovante||'';$('vl-contato').value=v.contato||'';$('vl-ativo').checked=v.ativo!==false;$('vl-nome').focus();});
}
async function salvarValidadorISO(){
  if(!PERM.admin)return;const nome=$('vl-nome').value.trim();if(!nome){alert('Informe o nome.');return;}
  const d={nome,tipo:$('vl-tipo').value,formacao:$('vl-formacao').value.trim()||null,registro:$('vl-registro').value.trim()||null,
    comprovante:$('vl-comprovante').value.trim()||null,contato:$('vl-contato').value.trim()||null,ativo:$('vl-ativo').checked,atualizado_em:new Date().toISOString()};
  if(!d.registro&&!confirm(d.tipo==='advogado'?'Salvar sem o número da OAB?':'Salvar sem o registro no conselho (CREA, CRBio, CRQ…)? O auditor costuma pedir a prova de competência.'))return;
  const r=vlEditId?await sb.from('iso_validadores').update(d).eq('id',vlEditId):await sb.from('iso_validadores').insert(Object.assign(d,{criado_por:quemSou()}));
  if(erroSB(r.error))return;await carregarV79ISO();limparValidadorISO();renderValidadoresISO();toast('Salvo');
}

/* ---------- CONTAS E ACESSOS (só administrador, sem senha) ---------- */
const AC_CATS=[['banco','Banco'],['governo','Governo (gov.br, e-CAC, prefeitura, INEA…)'],['dominio','Domínio / hospedagem'],['email','E-mail / Microsoft 365'],['sistema','Sistema'],['fornecedor','Fornecedor / portal de cliente'],['rede_social','Rede social'],['outro','Outro']];
const AC_2FA=[['microsoft_authenticator','Microsoft Authenticator'],['sms','SMS'],['email','Código por e-mail'],['app_banco','App / token do banco'],['token_fisico','Token / certificado físico'],['outro','Outro'],['nenhum','Sem verificação em 2 etapas']];
let todosAcessos=[],acEditId=null;
const acRevisar=a=>!a.ultima_revisao||diasAte(a.ultima_revisao)<-365;
function renderAcessos(){
  if(!PERM.gestao)return;
  if(!v56Ok){avisoV56($('ac-kpis'));$('tabela-acessos').innerHTML='';return;}
  if(!$('ac-categoria').options.length)preencherSelect($('ac-categoria'),AC_CATS,'Todas as categorias');
  const cat=$('ac-categoria').value,st=$('ac-situacao').value,q=norm($('ac-busca').value);
  const at=filtraEmpresa(todosAcessos).filter(a=>a.ativo!==false);
  const sem=at.filter(a=>!a.dois_fatores||a.dois_fatores==='nenhum').length,rev=at.filter(acRevisar).length;
  $('ac-kpis').innerHTML=[['Contas ativas',String(at.length),'sites e sistemas'],['Sem 2 etapas',String(sem),sem?'ative onde o site permitir':'todas protegidas '],['Revisar',String(rev),'sem revisão há mais de 12 meses'],['Fora do McAfee',String(at.filter(a=>!/mcafee/i.test(a.onde_senha||'')).length),'senha guardada em outro lugar']]
    .map(([r,v,s])=>`<div class="kpi"><div class="rot">${esc(r)}</div><div class="val">${esc(v)}</div><div class="sub">${esc(s)}</div></div>`).join('');
  const l=filtraEmpresa(todosAcessos).filter(a=>{
    if(st==='inativos'?a.ativo!==false:st!=='todos'&&a.ativo===false)return false;
    if(st==='revisar'&&!acRevisar(a))return false;if(st==='sem2fa'&&a.dois_fatores&&a.dois_fatores!=='nenhum')return false;
    if(cat&&a.categoria!==cat)return false;
    return!q||norm([a.servico,a.site,a.login,a.responsavel,a.observacoes,a.dois_fatores_onde].join(' ')).includes(q);})
    .sort((a,b)=>String(a.servico).localeCompare(String(b.servico),'pt-BR'));
  $('tabela-acessos').innerHTML='<thead><tr><th>Site / sistema</th><th>Login</th><th>Empresa</th><th>Quem usa</th><th>Senha</th><th>2 etapas</th><th>Revisão</th><th></th></tr></thead><tbody>'+
    (l.length?l.map(a=>{const e=empresaPorId(a.empresa_id),sem2=!a.dois_fatores||a.dois_fatores==='nenhum';return`<tr class="${a.ativo===false?'inativo':''}">
      <td><strong>${esc(a.servico)}</strong><div class="dica" style="margin:0">${esc(rotuloDe(AC_CATS,a.categoria))}</div></td>
      <td>${a.login?`<span style="font-family:monospace">${esc(a.login)}</span> <button class="btn-link" data-ac-cp="${esc(a.login)}" title="Copiar o login">copiar</button>`:'—'}</td>
      <td>${e?esc(e.sigla):'Grupo'}</td><td>${esc(a.responsavel||'')}</td><td>${esc(a.onde_senha||'—')}</td>
      <td>${sem2?'<span class="badge badge-atraso">sem 2 etapas</span>':esc(rotuloDe(AC_2FA,a.dois_fatores))}${a.dois_fatores_onde?`<div class="dica" style="margin:0">${esc(a.dois_fatores_onde)}</div>`:''}</td>
      <td>${a.ultima_revisao?esc(fmtData(a.ultima_revisao)):'—'}${acRevisar(a)&&a.ativo!==false?' <span class="badge badge-hoje">revisar</span>':''}</td>
      <td style="white-space:nowrap">${a.site?`<a class="btn-link" href="${esc(a.site)}" target="_blank" rel="noopener">abrir site</a> `:''}<button class="btn-link" data-ac-ed="${esc(a.id)}">editar</button></td></tr>`;}).join('')
    :'<tr><td colspan="8" class="vazio">Nenhuma conta nesta lista. Clique em + Conta / acesso.</td></tr>')+'</tbody>';
  $('tabela-acessos').querySelectorAll('[data-ac-ed]').forEach(b=>b.onclick=()=>abrirAcesso(b.dataset.acEd));
  $('tabela-acessos').querySelectorAll('[data-ac-cp]').forEach(b=>b.onclick=()=>{navigator.clipboard&&navigator.clipboard.writeText(b.dataset.acCp).then(()=>toast('Login copiado'));});
}
function abrirAcesso(id){
  if(!PERM.gestao)return;if(!v56Ok){alert('Rode a migração v56 no Supabase antes.');return;}
  acEditId=id||null;const a=id?todosAcessos.find(x=>x.id===id):null;
  preencherSelect($('ac-cat'),AC_CATS);preencherSelect($('ac-2fa'),AC_2FA,'—');selEmpresas($('ac-empresa'));pessoasDatalist();
  preencherSelect($('ac-mens'),todasMensalidades.filter(m=>m.ativo||(a&&a.mensalidade_id===m.id)).map(m=>[m.id,m.descricao]),'— nenhuma —');
  const v=(k,d='')=>a&&a[k]!=null?a[k]:d;
  $('ac-servico').value=v('servico');$('ac-cat').value=v('categoria','outro');$('ac-empresa').value=v('empresa_id');$('ac-site').value=v('site');
  $('ac-login').value=v('login');$('ac-resp').value=v('responsavel');$('ac-onde').value=v('onde_senha','McAfee');$('ac-2fa').value=v('dois_fatores');
  $('ac-2fa-onde').value=v('dois_fatores_onde');$('ac-recup').value=v('recuperacao');$('ac-mens').value=v('mensalidade_id');
  $('ac-revisao').value=v('ultima_revisao',a?'':hojeISO());$('ac-obs').value=v('observacoes');$('ac-ativo').checked=!a||a.ativo!==false;
  $('ac-titulo').textContent=a?a.servico:'Nova conta / acesso';$('ac-btn-excluir').style.display=a?'':'none';
  abrirModal('modal-acesso');if(!a)setTimeout(()=>$('ac-servico').focus(),50);
}
async function salvarAcesso(){
  const servico=$('ac-servico').value.trim();if(!servico){alert('Informe o site ou sistema.');return;}
  const obs=$('ac-obs').value.trim();
  if(/\b(senha|password|pwd|pass)\b\s*[:=]/i.test(obs)&&!confirm('Parece que há uma SENHA nas observações. A senha deve ficar só no McAfee.\n\nSalvar assim mesmo?'))return;
  const dados={servico,categoria:$('ac-cat').value||'outro',empresa_id:$('ac-empresa').value||null,site:$('ac-site').value.trim()||null,login:$('ac-login').value.trim()||null,
    responsavel:$('ac-resp').value.trim()||null,onde_senha:$('ac-onde').value.trim()||null,dois_fatores:$('ac-2fa').value||null,dois_fatores_onde:$('ac-2fa-onde').value.trim()||null,
    recuperacao:$('ac-recup').value.trim()||null,mensalidade_id:$('ac-mens').value||null,ultima_revisao:$('ac-revisao').value||null,observacoes:obs||null,ativo:$('ac-ativo').checked,atualizado_em:new Date().toISOString()};
  const q=acEditId?sb.from('contas_acessos').update(dados).eq('id',acEditId):sb.from('contas_acessos').insert(Object.assign(dados,{criado_por:quemSou()}));
  const{error}=await q;if(erroSB(error))return;
  fecharModal('modal-acesso');await carregarGestao();renderAcessos();toast('Conta salva');
}
async function excluirAcesso(){
  if(!acEditId||!confirm('Excluir esta conta da lista? (Se só foi encerrada, prefira desmarcar "Ativo".)'))return;
  const{error}=await sb.from('contas_acessos').delete().eq('id',acEditId);if(erroSB(error))return;
  fecharModal('modal-acesso');await carregarGestao();renderAcessos();toast('Excluída');
}



/* ---------- pop-ups: cabeçalho com × e fundo parado (igual ao CRM) ---------- */
function prepararModaisGestao(){
  document.querySelectorAll('.modal-overlay').forEach(ov=>{
    const m=ov.querySelector(':scope>.modal');if(!m||m.querySelector(':scope>.modal-cab'))return;
    const cab=document.createElement('div');cab.className='modal-cab';
    if(m.firstElementChild)cab.appendChild(m.firstElementChild);
    const x=document.createElement('button');x.type='button';x.className='modal-x';x.title='Fechar (Esc)';x.setAttribute('aria-label','Fechar');x.innerHTML='<svg width="14" height="14" viewBox="0 0 14 14" aria-hidden="true"><path d="M2 2L12 12M12 2L2 12" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>';
    x.onclick=()=>fecharModal(ov.id);cab.appendChild(x);m.prepend(cab);
  });
  const sinc=()=>document.body.classList.toggle('modal-aberto',!!document.querySelector('.modal-overlay.aberto'));
  const ob=new MutationObserver(sinc);
  document.querySelectorAll('.modal-overlay').forEach(ov=>ob.observe(ov,{attributes:true,attributeFilter:['class']}));
  document.addEventListener('keydown',e=>{if(e.key==='Escape'){const ab=[...document.querySelectorAll('.modal-overlay.aberto')];if(ab.length)fecharModal(ab[ab.length-1].id);}});
}
