# Gera o site estático da Verde Brasilis (visual aprovado em 16/12/2026).
# Uso: python3 build.py  → escreve em ./site
import json, os, html

BASE = 'https://www.verdebrasilis.com.br'
GTM = 'GTM-MDBBGL6B'
TEL = '(21) 3040-3700'
EMAIL = 'comercial@verdebrasilis.com.br'
WA = 'https://wa.me/552130403700?text=Ol%C3%A1%2C%20vim%20pelo%20site%20da%20Verde%20Brasilis%20e%20gostaria%20de%20um%20or%C3%A7amento.'
CNPJ = '27.400.958/0001-26'
NRS = 'NR-01, NR-06, NR-10, NR-12, NR-18, NR-33 e NR-35'
P = lambda t: f'<mark class="pend">[{t}]</mark>'
CLIENTES = ['Vibra', 'Sesc', 'Infraero', 'Hospital Copa D’Or', 'Casa França-Brasil']
import glob as _g
def F(pre, nome, alt, prop):
    """Foto real (WebP 640/1200) no lugar da caixa cinza."""
    if nome.startswith('http'):
        src = ', '.join(f'{nome}?w={t}&q=72&fm=webp&fit=crop&crop=top&ar={prop.replace("/",":")} {t}w' for t in (640,1200))
        return (f'<div class="foto com-img" style="aspect-ratio:{prop}"><img src="{nome}?w=1200&q=72&fm=webp&fit=crop&crop=top&ar={prop.replace("/",":")}" srcset="{src}" '
                f'sizes="(max-width:900px) 100vw, 600px" alt="{html.escape(alt)}" loading="lazy" decoding="async"></div>')
    tam = sorted(int(x.rsplit('-',1)[1][:-5]) for x in _g.glob(f'{os.path.dirname(os.path.abspath(__file__))}/../img/fotos/{nome}-*.webp'))
    src = ', '.join(f'{pre}img/fotos/{nome}-{t}.webp {t}w' for t in tam)
    return (f'<div class="foto com-img" style="aspect-ratio:{prop}"><img src="{pre}img/fotos/{nome}-{tam[-1]}.webp" srcset="{src}" '
            f'sizes="(max-width:900px) 100vw, 600px" alt="{html.escape(alt)}" loading="lazy" decoding="async"></div>')  # só nomes, sem logos; os demais aguardam confirmação

SERVICOS = [
 dict(slug='controle-de-vegetacao-com-manta', n='01', t='Controle de vegetação com ground cover', curto='Controle com ground cover', ancora=True,
  resumo='Ground cover sob dutovias, cercas, pátios e subestações.',
  lead='Instalamos ground cover onde o mato não pode crescer: sob dutovias, em cercas, subestações e pátios. Uma instalação substitui anos de roçada.',
  foto=('manta-detalhe','Ground cover instalado sob os racks de tubulação de uma fábrica de lubrificantes'),
  prob_t='Roçar a mesma área todo mês não resolve.',
  prob=[('Inspeção prejudicada','A vegetação cobre suportes, juntas e pontos de vazamento.'),('Animais peçonhentos','Mato alto sob tubulação é abrigo para cobras e escorpiões.'),('Risco de incêndio','Massa seca acumulada junto a áreas com produto inflamável.'),('Custo que não para','Equipe, equipamento e permissão de trabalho a cada nova roçada.')],
  onde=['Dutovias e racks de tubulação','Cercas e alambrados','Subestações','Pátios e aceiros','Bases de tanques'],
  passos=[('Visita técnica','Agrônomo mede a área e define a solução.'),('Preparo do solo','Roçada, retirada de raízes e nivelamento.'),('Lançamento','Ground cover passado sob a tubulação, com sobreposição nas emendas.'),('Fixação','Grampeamento das emendas, ancoragem das bordas e recortes nos suportes.'),('Inspeção','Vistorias periódicas, relatório com fotos e reposição programada.')],
  ficha=[('Material','Tecido de polipropileno (ráfia de solo)'),('Gramatura','90 g/m²'),('Proteção UV','Sim'),('Drenagem','Permeável: a chuva infiltra pela trama'),('Fixação','Grampeamento das emendas e ancoragem das bordas'),('Garantia','24 meses, com reposição programada'),('Responsável técnico','Eng. agrônomo · ART')],
  comp=True,
  faq=[('O ground cover deixa a água passar?','Sim. O ground cover é permeável: a chuva infiltra no solo e não empoça sobre a área.'),('Precisa de herbicida depois?','Não. O ground cover bloqueia a luz e impede a germinação; a manutenção se resume a inspeções e à limpeza das bordas.'),('Dá para instalar com a planta em operação?','Sim. A instalação é programada por trecho, com permissão de trabalho e sem interferir na tubulação.')]),
 dict(slug='rocada-mecanizada', n='02', t='Roçada mecanizada', curto='Roçada mecanizada',
  resumo='Roçadeiras e robô roçador de controle remoto para taludes e grandes áreas.',
  lead='Roçada de grandes áreas, taludes, aceiros e faixas de dutos com roçadeiras e robô roçador de controle remoto, que trabalha cerca de quatro vezes mais rápido e espalha menos material.',
  foto=('robo-talude','Robô roçador de controle remoto trabalhando em talude gramado'),
  prob_t='Área grande pede máquina, não mutirão.',
  prob=[('Talude perigoso','Roçar encosta íngreme com roçadeira costal expõe a equipe a quedas.'),('Pedras e detritos','O lançamento de material atinge pessoas, veículos e equipamentos.'),('Prazo curto','Paradas, auditorias e visitas pedem a área pronta em poucos dias.'),('Aceiro em dia','Faixas sem vegetação reduzem o risco de incêndio no período seco.')],
  onde=['Taludes e encostas','Aceiros','Faixas de dutos e linhas','Terrenos e glebas','Margens de vias internas'],
  passos=[('Visita técnica','Medição da área e escolha do equipamento.'),('Plano de roçada','Trechos, janela de trabalho e isolamento da área.'),('Execução','Robô roçador nos taludes e roçadeiras nos acabamentos.'),('Recolhimento','Material roçado recolhido e destinado.'),('Medição','Relatório com fotos e metragem executada.')],
  faq=[('O robô funciona em qualquer talude?','Ele foi feito para encostas e terrenos irregulares, onde a roçadeira costal é lenta e arriscada. Na visita técnica avaliamos a inclinação e o acesso.'),('Fazem roçada periódica?','Sim. Montamos um calendário anual de roçadas por área, com medição mensal.'),('Recolhem o material roçado?','Sim, quando o contrato prevê. O material é recolhido e destinado conforme a orientação do cliente.')]),
 dict(slug='manutencao-de-areas-verdes', n='03', t='Manutenção de áreas verdes', curto='Manutenção de áreas verdes',
  resumo='Contratos contínuos com equipe fixa no posto, rotina e relatório de medição.',
  lead='Contratos contínuos de manutenção de jardins, gramados e áreas verdes, com equipe fixa no posto, rotina planejada pelo agrônomo e relatório de medição.',
  foto=('area-verde-sesc','Canteiros e área verde mantidos no Sesc Fazendinha'),
  prob_t='Área verde sem rotina vira problema.',
  prob=[('Aparência irregular','Sem calendário, o jardim alterna entre bem cuidado e abandonado.'),('Contrato sem medição','Sem relatório, o gestor não sabe o que foi feito no mês.'),('Equipe que muda sempre','Rotatividade faz perder o conhecimento da área.'),('Plantas doentes','Sem acompanhamento técnico, pragas e falta de nutrientes passam despercebidas.')],
  onde=['Sedes e campi','Unidades institucionais','Parques e áreas de lazer','Áreas externas de indústrias','Condomínios empresariais'],
  passos=[('Diagnóstico','Levantamento das áreas e do estado das plantas.'),('Plano anual','Rotina de corte, poda, adubação e replantio.'),('Equipe no posto','Jardineiros fixos e supervisão.'),('Medição mensal','Relatório com fotos do que foi feito.'),('Acompanhamento','Visitas do agrônomo responsável.')],
  faq=[('A equipe fica fixa no local?','Sim, nos contratos contínuos. A equipe conhece a área e o supervisor acompanha a rotina.'),('Como sei o que foi feito no mês?','Cada mês fecha com relatório de medição e fotos, no formato que o seu contrato exigir.'),('Atendem órgãos e instituições?','Sim. Trabalhamos com contratos institucionais e com a documentação exigida em licitações.')]),
 dict(slug='corte-poda-e-destoca', n='04', t='Corte, poda e destoca', curto='Corte, poda e destoca',
  resumo='Motosserras licenciadas no IBAMA, destoca mecânica e trituração de galhos.',
  lead='Corte e poda de árvores com motosserras licenciadas no IBAMA, destoca mecânica com destocador e trituração dos galhos, com segurança e responsável técnico.',
  foto=('triturador-galhos','Equipe Verde Brasilis com uniforme e luvas operando o triturador de galhos'),
  prob_t='Árvore no lugar errado é risco.',
  prob=[('Queda de galhos','Galhos secos ou mal podados caem sobre pessoas, veículos e redes.'),('Raízes e tocos','Tocos atrapalham obras, roçadas e a circulação.'),('Conflito com a rede','Copas encostando em redes elétricas e estruturas.'),('Documentação','Corte sem autorização gera multa para o dono da área.')],
  onde=['Áreas industriais','Pátios e estacionamentos','Áreas de obra','Margens de vias','Unidades institucionais'],
  passos=[('Vistoria','Avaliação das árvores e do risco.'),('Autorização','Apoio ao cliente na autorização ambiental, quando exigida.'),('Corte e poda','Equipe com EPI, isolamento e motosserras licenciadas.'),('Destoca','Remoção mecânica dos tocos.'),('Destinação','Trituração dos galhos e limpeza da área.')],
  faq=[('Precisa de autorização para cortar?','Depende da espécie, do local e do município. Na vistoria indicamos o que é necessário e apoiamos o pedido.'),('Fazem só a destoca?','Sim. A destoca mecânica pode ser contratada à parte, inclusive de tocos antigos.'),('O que acontece com os galhos?','São triturados no local e destinados conforme a orientação do cliente.')]),
 dict(slug='irrigacao-automatizada', n='05', t='Irrigação automatizada', curto='Irrigação automatizada',
  resumo='Gotejamento, aspersão e nebulização, com automação e manutenção.',
  lead='Projeto, instalação e manutenção de sistemas de irrigação por gotejamento, aspersão e nebulização, com automação para regar na hora certa e gastar menos água.',
  foto=('irrigacao-aspersao','Irrigação por aspersão em canteiros de horta institucional'),
  prob_t='Regar à mão custa caro e rega mal.',
  prob=[('Desperdício de água','Mangueira e regador molham demais em uns pontos e de menos em outros.'),('Plantas perdidas','Falta de rega em período seco mata o que foi plantado.'),('Mão de obra presa','Equipe ocupada regando em vez de cuidar das áreas.'),('Sistema parado','Irrigação instalada e sem manutenção para de funcionar.')],
  onde=['Jardins e canteiros','Gramados','Hortas e estufas','Viveiros de mudas','Áreas institucionais'],
  passos=[('Levantamento','Áreas, plantas e ponto de água.'),('Projeto','Tipo de irrigação e setorização.'),('Instalação','Tubulação, emissores e controlador.'),('Programação','Horários e tempos por setor.'),('Manutenção','Revisões periódicas e ajustes.')],
  faq=[('Qual sistema é melhor?','Depende da área: gotejamento para canteiros e hortas, aspersão para gramados e nebulização para estufas e viveiros.'),('Dá para automatizar um sistema existente?','Na maioria dos casos, sim. Avaliamos a tubulação e instalamos o controlador.'),('Fazem só a manutenção?','Sim, inclusive de sistemas instalados por terceiros.')]),
 dict(slug='hortas-viveiros-e-mudas', n='06', t='Hortas, viveiros e mudas', curto='Hortas, viveiros e mudas',
  resumo='Hortas institucionais e pedagógicas, estufas e viveiro de mudas.',
  lead='Implantação e gestão de hortas institucionais e pedagógicas, estufas e viveiros de mudas, com orientação de engenheiro agrônomo.',
  foto=('horta-sesc','Canteiros da horta institucional do Sesc Fazendinha'),
  prob_t='Horta precisa de método para dar resultado.',
  prob=[('Produção irregular','Sem planejamento, a horta alterna excesso e falta.'),('Pragas','Sem acompanhamento técnico, a produção se perde.'),('Uso pedagógico','A horta precisa estar pronta para receber visitas e atividades.'),('Mudas','Replantio sai caro quando as mudas são compradas a cada vez.')],
  onde=['Hortas institucionais','Hortas pedagógicas','Estufas','Viveiros de mudas','Unidades de alimentação'],
  passos=[('Diagnóstico','Área, solo, água e objetivo da horta.'),('Implantação','Canteiros, irrigação e plantio.'),('Gestão','Equipe, calendário de plantio e colheita.'),('Mudas','Produção própria para replantio.'),('Relatório','Acompanhamento mensal da produção.')],
  faq=[('Cuidam de hortas já existentes?','Sim. Assumimos a gestão e reorganizamos o calendário de plantio.'),('Atendem projetos pedagógicos?','Sim. A horta é mantida pronta para visitas e atividades com o público.'),('Usam agrotóxico?','O manejo é definido com o cliente e com o agrônomo responsável, conforme o uso da horta.')]),
]

def head(titulo, desc, caminho, pre):
    can = BASE + ('/' + caminho if caminho else '/')
    ld = {"@context":"https://schema.org","@type":"LocalBusiness","name":"Verde Brasilis","legalName":"Verde Brasilis Engenharia e Agronomia Ltda.","taxID":CNPJ,"url":BASE+"/","logo":BASE+"/img/verde-brasilis-logo.png","telephone":"+55-21-3040-3700","email":EMAIL,"areaServed":"Rio de Janeiro","address":{"@type":"PostalAddress","addressLocality":"Rio de Janeiro","addressRegion":"RJ","addressCountry":"BR"},"parentOrganization":{"@type":"Organization","name":"Grupo BVEK","url":"https://www.bvek.com.br/"}}
    return f'''<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(titulo)}</title>
<meta name="claude:search" content="Site institucional da Verde Brasilis, empresa de controle de vegetação e áreas verdes do Grupo BVEK no Rio de Janeiro. Páginas de serviços, setores, obras, documentação e pedido de visita técnica. Visual branco e verde-escuro com o logo laranja e verde.">
<meta name="description" content="{html.escape(desc)}">
<link rel="canonical" href="{can}">
<meta property="og:title" content="{html.escape(titulo)}"><meta property="og:description" content="{html.escape(desc)}"><meta property="og:url" content="{can}"><meta property="og:type" content="website"><meta property="og:locale" content="pt_BR"><meta property="og:image" content="{BASE}/img/fotos/og-verde-brasilis.jpg">
<link rel="icon" href="{pre}img/favicon.png" type="image/png">
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Raleway:wght@500;600;700;800&display=swap">
<link rel="stylesheet" href="{pre}css/vb.css">
<script>(function(w,d,s,l,i){{w[l]=w[l]||[];w[l].push({{'gtm.start':new Date().getTime(),event:'gtm.js'}});var f=d.getElementsByTagName(s)[0],j=d.createElement(s),dl=l!='dataLayer'?'&l='+l:'';j.async=true;j.src='https://www.googletagmanager.com/gtm.js?id='+i+dl;f.parentNode.insertBefore(j,f);}})(window,document,'script','dataLayer','{GTM}');</script>
<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>
</head>
<body>
<noscript><iframe src="https://www.googletagmanager.com/ns.html?id={GTM}" height="0" width="0" style="display:none;visibility:hidden"></iframe></noscript>
'''

def topo(pre, atual):
    itens = [('servicos/index.html','Serviços','servicos'),('setores.html','Setores','setores'),('trabalhos.html','Trabalhos realizados','obras'),('sobre.html','Sobre','sobre'),('documentacao.html','Documentação','docs'),('contato.html','Contato','contato')]
    nav = ''.join(f'<a href="{pre}{h}"{" aria-current=page" if k==atual else ""}>{t}</a>' for h,t,k in itens)
    return f'''<div class="faixa-topo"><div class="w"><span>Uma empresa <a href="https://www.bvek.com.br/" target="_blank" rel="noopener">Grupo BVEK</a></span><span><a href="tel:+552130403700">{TEL}</a> · <a href="{WA}" target="_blank" rel="noopener">WhatsApp</a> · <a href="mailto:{EMAIL}">{EMAIL}</a></span></div></div>
<header class="topo"><div class="w">
<a class="marca" href="{pre}index.html" aria-label="Verde Brasilis, página inicial"><img src="{pre}img/verde-brasilis-logo.png" alt="Verde Brasilis — Engenharia, Serviços &amp; Áreas Verdes" width="98" height="60"></a>
<button class="abre" aria-label="Abrir menu" aria-expanded="false" aria-controls="menu">☰</button>
<nav class="menu" id="menu" aria-label="Principal">{nav}</nav>
<a class="btn cta" href="{pre}contato.html">Solicitar visita técnica</a>
</div></header>
<main>
'''

def rodape(pre):
    serv = '<br>'.join(f'<a href="{pre}servicos/{s["slug"]}.html">{s["curto"]}</a>' for s in SERVICOS)
    return f'''</main>
<footer class="rodape"><div class="w">
<div class="rod-g">
<div><div class="rod-marca"><svg width="38" height="38" viewBox="0 0 46 46" aria-hidden="true"><circle cx="21" cy="25" r="17" fill="none" stroke="#F68734" stroke-width="5"/><path d="M11 24l9 9L41 6" fill="none" stroke="#3CC23C" stroke-width="7"/></svg>Verde Brasilis</div><p style="line-height:1.6;margin:14px 0 0">Controle de vegetação e manutenção de áreas verdes para indústrias e instituições no Rio de Janeiro.</p></div>
<div><b>Serviços</b>{serv}</div>
<div><b>Empresa</b><a href="{pre}sobre.html">Sobre</a><br><a href="{pre}setores.html">Setores atendidos</a><br><a href="{pre}trabalhos.html">Trabalhos realizados</a><br><a href="{pre}documentacao.html">Documentação</a><br><a href="{pre}privacidade.html">Política de privacidade</a></div>
<div><b>Contato</b><a href="tel:+552130403700">{TEL}</a><br><a href="{WA}" target="_blank" rel="noopener">WhatsApp {TEL}</a><br><a href="mailto:{EMAIL}">{EMAIL}</a><br>Rio de Janeiro · RJ</div>
</div>
<div class="rod-base"><span class="grupo">Uma empresa Grupo BVEK — Uma empresa, todos os serviços.</span>
<span class="marcas"><a href="https://www.bvek.com.br/" target="_blank" rel="noopener">Grupo BVEK</a><a href="https://www.engekat.com.br/" target="_blank" rel="noopener">Engekat</a><a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener">BrasiLimp</a><a href="https://www.katseguros.com.br/" target="_blank" rel="noopener">Kat Seguros</a></span></div>
<div class="legal">Verde Brasilis Engenharia e Agronomia Ltda. · CNPJ {CNPJ} · © 2026 Verde Brasilis</div>
</div></footer>
<script>{{const b=document.querySelector('.abre'),m=document.getElementById('menu');b.addEventListener('click',()=>{{const a=m.classList.toggle('aberto');b.setAttribute('aria-expanded',a)}})}}</script>
<script src="{pre}js/orcamento.js" defer></script>
</body>
</html>
'''

def form(pre, titulo='Mande a área. <span>A gente mede.</span>', servico=''):
    opts = ''.join(f'<option value="{s["n"]} {s["t"]}"{" selected" if s["slug"]==servico else ""}>{s["t"]}</option>' for s in SERVICOS)
    return f'''<section class="orc-sec" id="orcamento"><div class="w">
<div><h2>{titulo}</h2><p>Resposta em até 1 dia útil. A proposta sai com metragem, prazo e responsável técnico.</p>
<div class="ct"><a href="tel:+552130403700">{TEL}</a><br><a href="{WA}" target="_blank" rel="noopener">WhatsApp {TEL}</a><br><a href="mailto:{EMAIL}">{EMAIL}</a></div></div>
<form class="orc" data-orcamento data-marca="verdebrasilis" data-to="{EMAIL}" data-ok="{pre}obrigado.html" novalidate>
<label>Empresa<input name="empresa" required autocomplete="organization"></label>
<label>Nome e cargo<input name="nome" required autocomplete="name"></label>
<label>E-mail<input type="email" name="email" required autocomplete="email"></label>
<label>Telefone<input type="tel" name="telefone" autocomplete="tel"></label>
<label>Serviço<select name="servico"><option value="">Selecione</option>{opts}<option value="Outro">Outro / mais de um</option></select></label>
<label>Município<input name="local"></label>
<label class="full">Área aproximada e o que precisa ser feito<textarea name="mensagem"></textarea></label>
<button type="submit">Solicitar visita técnica</button>
<small>Ao enviar, você concorda com a <a href="{pre}privacidade.html">política de privacidade</a>. Usamos seus dados só para responder a esta solicitação.</small>
</form></div></section>
'''

def pagina(caminho, titulo, desc, atual, corpo):
    pre = '../' if '/' in caminho else ''
    url = caminho.replace('index.html','').replace('.html','')
    s = head(titulo, desc, url, pre) + topo(pre, atual) + corpo(pre) + rodape(pre)
    os.makedirs(os.path.dirname('site/' + caminho) or 'site', exist_ok=True)
    open('site/' + caminho, 'w', encoding='utf-8').write(s)

def cards(pre):
    out = ''
    for s in SERVICOS:
        cls = 'serv ancora' if s.get('ancora') else 'serv'
        tag = '<span class="tag">Serviço-âncora</span>' if s.get('ancora') else ''
        img = F(pre, *s["foto"], '3/2') if s.get("foto") else ''
        out += f'<a class="{cls}" href="{pre}servicos/{s["slug"]}.html">{img}<span class="corpo"><span class="num">{s["n"]}</span>{tag}<span class="t">{s["t"]}</span><span>{s["resumo"]}</span><span class="v">Ver serviço →</span></span></a>'
    return f'<div class="servs">{out}</div>'

SETORES = '''<div class="setores">
<div class="setor"><h3 class="d">Indústria, terminais e óleo e gás</h3><p>Menos intervenção nas áreas operacionais, segurança e documentação em dia.</p><div class="s">Ground cover · Roçada · Destoca</div></div>
<div class="setor"><h3 class="d">Instituições e órgãos públicos</h3><p>Documentação completa para licitação, medição mensal e cuidado ambiental.</p><div class="s">Manutenção · Hortas · Irrigação</div></div>
<div class="setor"><h3 class="d">Grandes empresas</h3><p>Áreas verdes sempre apresentáveis, com um contrato e um responsável.</p><div class="s">Manutenção · Irrigação · Roçada</div></div>
</div>'''

def nomes():
    return '<p class="nomes-clientes">' + ' <span aria-hidden="true">·</span> '.join(CLIENTES) + f'</p>'

# ---------------- início
pagina('index.html', 'Verde Brasilis — Controle de vegetação e áreas verdes no Rio de Janeiro',
 'Controle de vegetação com ground cover, roçada mecanizada, manutenção de áreas verdes, corte e destoca para indústrias e instituições no RJ.', 'inicio', lambda pre: f'''
<section class="hero-full"><picture><source media="(max-width:700px)" srcset="{pre}img/fotos/hero-talude-1200.webp"><img src="{pre}img/fotos/hero-talude-2000.webp" alt="Talude gramado e racks de tubulação em área industrial mantida pela Verde Brasilis" fetchpriority="high"></picture>
<div class="w"><div class="hero-txt"><div class="e">Controle de vegetação · Áreas verdes · Rio de Janeiro</div>
<h1>Vegetação sob controle em áreas industriais.</h1>
<p class="lead">Ground cover, roçada mecanizada e manutenção de áreas verdes para indústrias e instituições, com engenheiro agrônomo responsável e equipe própria.</p>
<div class="acoes"><a class="btn" href="contato.html">Solicitar visita técnica</a><a class="btn-b" href="trabalhos.html">Ver trabalhos realizados</a></div></div></div></section>
<section class="selos"><div class="w"><div><b>CREA-RJ</b>2017200613</div><div><b>IBAMA · CTF</b>6849001</div><div><b>CRA-RJ</b>90-11101</div><div><b>Equipe treinada</b>NR-01 · 06 · 10 · 12 · 18 · 33 · 35</div><div><b>Motosserras</b>licenciadas no IBAMA</div></div></section>
<section class="sec"><div class="w"><div class="cab-sec"><div><div class="e">Serviços</div><h2 class="d">Seis frentes, uma equipe técnica.</h2></div><a href="servicos/index.html" class="mais">Todos os serviços →</a></div>
{cards(pre)}</div></section>
<section class="sec cz"><div class="w ad">
<div class="ad-fotos"><figure>{F(pre,'antes-dutovia','Vegetação crescendo sob os racks de tubulação','4/5')}<figcaption>Antes · mato sob os dutos</figcaption></figure><figure>{F(pre,'depois-dutovia','Dutos com ground cover instalado por baixo','4/5')}<figcaption class="ok">Depois · ground cover instalado</figcaption></figure></div>
<div><div class="e">Serviço-âncora</div><h2 class="d">Uma instalação no lugar de anos de roçada.</h2><p class="lead">A ground cover bloqueia a luz e impede o mato de nascer sob dutovias, racks, cercas e subestações. A chuva infiltra normalmente e a área fica livre para inspeção.</p>
<ul class="lista ck"><li>Menos permissões de trabalho em área operacional</li><li>Sem abrigo para cobras e escorpiões sob a tubulação</li><li>Sem herbicida</li></ul>
<a class="btn" href="servicos/controle-de-vegetacao-com-manta.html" style="margin-top:20px">Conhecer o serviço</a></div>
</div></section>
<section class="sec"><div class="w"><div class="cab-sec"><div><div class="e">Trabalhos realizados</div><h2 class="d">Quem já trabalha com a gente.</h2></div><a href="trabalhos.html" class="mais">Ver todos →</a></div>
<div class="trabs">
<a class="trab" href="{pre}trabalhos.html#vibra-manta">{F(pre,'obra-vibra-manta','Racks de tubulação com ground cover na fábrica da Vibra','4/3')}<span class="cli">Vibra · fábrica de lubrificantes</span><span class="tt">Ground cover sob a dutovia</span><span>O mato deixou de crescer sob os racks de tubulação, no lugar da roçada periódica.</span></a>
<a class="trab" href="{pre}trabalhos.html#vibra-taludes">{F(pre,'obra-vibra-talude','Talude gramado ao lado dos racks de tubulação na Vibra','4/3')}<span class="cli">Vibra · fábrica de lubrificantes</span><span class="tt">Roçada de taludes e faixas</span><span>Taludes e faixas ao longo da dutovia mantidos com equipe própria.</span></a>
<a class="trab" href="{pre}trabalhos.html#sesc-fazendinha">{F(pre,'obra-sesc-hortas','Canteiros da horta do Sesc Fazendinha','4/3')}<span class="cli">Sesc Fazendinha · Penha, RJ</span><span class="tt">Hortas e áreas verdes</span><span>Contrato contínuo com equipe no posto cuidando das hortas e das áreas verdes.</span></a>
</div>
<p class="globo">A Verde Brasilis também apareceu no Globo Rural, cuidando da horta do Sesc.</p></div></section>
<section class="sec escura"><div class="w"><div class="e">Setores atendidos</div><h2 style="font-size:40px;font-weight:800;margin:12px 0 0">Para quem trabalhamos.</h2>{SETORES}</div></section>
<section class="chamada"><div class="w"><div style="flex:1 1 520px"><h2 class="d">Quanto mato tem na sua planta hoje?</h2><p style="font-size:18px;margin:16px 0 0;max-width:560px">Agende uma visita técnica. Nosso agrônomo avalia a área e envia a proposta com metragem e prazo.</p></div><a class="btn" style="background:var(--vd)" href="contato.html">Solicitar visita técnica</a></div></section>
''')

# ---------------- serviços (índice)
pagina('servicos/index.html', 'Serviços — Verde Brasilis', 'Controle de vegetação com ground cover, roçada mecanizada, manutenção de áreas verdes, corte, poda e destoca, irrigação e hortas.', 'servicos', lambda pre: f'''
<section class="cab"><div class="w"><div class="trilha"><a href="{pre}index.html">Início</a> / Serviços</div>
<h1 class="d" style="font-size:clamp(36px,4.4vw,50px);margin-top:24px">Serviços</h1><p class="lead" style="font-size:19px;max-width:640px;margin:20px 0 0">Seis frentes de controle de vegetação e áreas verdes, com engenheiro agrônomo responsável e equipe própria.</p></div></section>
<section class="sec" style="padding-top:24px"><div class="w">{cards(pre)}
<p style="margin-top:40px;font-size:15px">Limpeza fica com a <a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener">BrasiLimp</a>; obras, pintura e fachadas, com a <a href="https://www.engekat.com.br/" target="_blank" rel="noopener">Engekat</a>, empresas do mesmo grupo.</p></div></section>
{form(pre)}''')

# ---------------- cada serviço
for s in SERVICOS:
    def corpo(pre, s=s):
        tag = '<span class="e" style="color:#B5560E">Serviço-âncora</span>' if s.get('ancora') else ''
        prob = ''.join(f'<div><h3 class="d">{a}</h3><p>{b}</p></div>' for a,b in s['prob'])
        onde = ''.join(f'<span>{o}</span>' for o in s['onde'])
        passos = ''.join(f'<div><span class="num">{i+1:02d}</span><h3 class="d">{a}</h3><p>{b}</p></div>' for i,(a,b) in enumerate(s['passos']))
        faq = ''.join(f'<details><summary>{q}</summary><p>{r}</p></details>' for q,r in s['faq'])
        ficha = ''
        if s.get('ficha'):
            linhas = ''.join(f'<div class="k">{a}</div><div>{b}</div>' for a,b in s['ficha'])
            comp = ''
            if s.get('comp'):
                comp = f'''<div><div class="e">Comparativo</div><h2 class="d" style="font-size:38px;margin-top:12px">Roçada × ground cover</h2>
<div class="ficha tres"><div></div><div class="k">Roçada</div><div class="m">Ground cover</div>
<div class="k">Permissões de trabalho</div><div>A cada roçada</div><div class="m">Só na instalação</div>
<div class="k">Herbicida</div><div>Pode exigir</div><div class="m">Não usa</div>
<div class="k">Equipe na área operacional</div><div>Toda vez que o mato volta</div><div class="m">Só nas vistorias</div>
<div class="k">Água da chuva</div><div>Infiltra</div><div class="m">Infiltra pela trama</div></div></div>'''
            ficha = f'''<section class="sec" id="ficha"><div class="w duas"><div><div class="e">Ficha técnica</div><h2 class="d" style="font-size:38px;margin-top:12px">Material e serviço</h2><div class="ficha">{linhas}</div></div>{comp}</div></section>'''
        outros = '<br>'.join(f'<a href="{x["slug"]}.html">{x["t"]}</a>' for x in SERVICOS if x is not s)
        return f'''
<section class="cab"><div class="w"><div class="trilha"><a href="{pre}index.html">Início</a> / <a href="index.html">Serviços</a> / {s["curto"]}</div>
<div class="cab-g"><div style="flex:1 1 520px"><div style="display:flex;align-items:center;gap:18px"><span class="num">{s["n"]}</span>{tag}</div>
<h1 class="d">{s["t"]}</h1><p class="lead">{s["lead"]}</p>
<div class="acoes"><a class="btn" href="#orcamento">Solicitar visita técnica</a>{'<a class="btn-l" href="#ficha">Ver ficha técnica</a>' if s.get('ficha') else ''}</div></div>
{f'<div style="flex:1 1 480px">'+F(pre,*s["foto"],'4/3')+(f'<div class="credito">{s["credito"]}</div>' if s.get("credito") else '')+'</div>' if s["foto"] else ''}</div></div></section>
<section class="sec"><div class="w duas"><div style="flex:1 1 360px"><div class="e">O problema</div><h2 class="d" style="font-size:38px;margin-top:12px">{s["prob_t"]}</h2></div><div style="flex:2 1 560px" class="problemas">{prob}</div></div></section>
<section class="sec escura"><div class="w"><div class="e">Onde aplicamos</div><div class="tags">{onde}</div>
<div class="e" style="margin-top:64px">Como fazemos</div><div class="passos">{passos}</div></div></section>
{ficha}
<section class="sec cz"><div class="w duas"><div class="faq"><div class="e">Perguntas frequentes</div><h2 class="d" style="font-size:34px;margin:12px 0 16px">Dúvidas comuns</h2>{faq}</div>
<div><div class="e">Outros serviços</div><p style="line-height:2.1;font-weight:700;margin-top:16px">{outros}</p></div></div></section>
{form(pre, servico=s["slug"])}'''
    pagina(f'servicos/{s["slug"]}.html', f'{s["t"]} no Rio de Janeiro — Verde Brasilis', s['lead'], 'servicos', corpo)

# ---------------- setores
pagina('setores.html', 'Setores atendidos — Verde Brasilis', 'Indústrias, terminais e óleo e gás, instituições e órgãos públicos e grandes empresas no Rio de Janeiro.', 'setores', lambda pre: f'''
<section class="cab"><div class="w"><div class="trilha"><a href="index.html">Início</a> / Setores</div><h1 class="d" style="margin-top:24px">Setores atendidos</h1><p class="lead">Cada setor tem a sua exigência de segurança, documentação e rotina. O plano de trabalho parte dela.</p></div></section>
<section class="sec escura"><div class="w"><div class="e">Para quem trabalhamos</div>{SETORES}</div></section>
<section class="sec"><div class="w duas">
<div><h2 class="d" style="font-size:30px">Indústria, terminais e óleo e gás</h2><ul class="lista"><li>Controle de vegetação sob dutovias, racks e bases de tanques</li><li>Roçada de aceiros e faixas com permissão de trabalho</li><li>Integração de segurança e documentação para cadastro de fornecedor</li></ul></div>
<div><h2 class="d" style="font-size:30px">Instituições e órgãos públicos</h2><ul class="lista"><li>Manutenção contínua com equipe no posto e medição mensal</li><li>Hortas institucionais e pedagógicas</li><li>Documentação para licitação e contratação</li></ul></div>
</div></section>
{form(pre)}''')

# ---------------- trabalhos realizados
pagina('trabalhos.html', 'Trabalhos realizados — Verde Brasilis', 'Trabalhos da Verde Brasilis em controle de vegetação e áreas verdes para indústrias e instituições no Rio de Janeiro.', 'obras', lambda pre: f'''
<section class="cab"><div class="w"><div class="trilha"><a href="index.html">Início</a> / Trabalhos realizados</div><h1 class="d" style="margin-top:24px">Trabalhos realizados</h1><p class="lead">Controle de vegetação e áreas verdes para indústrias e instituições no Rio de Janeiro.</p></div></section>
<section class="sec"><div class="w"><div class="e">Clientes</div>{nomes()}
<div class="caso" id="vibra-manta"><div>{F(pre,'obra-vibra-manta','Racks de tubulação com ground cover na fábrica da Vibra','3/2')}</div><div><div class="cli">Vibra · fábrica de lubrificantes</div><h2 class="d">Ground cover sob a dutovia</h2><p>Um trecho de 800 m sob os racks de tubulação recebeu ground cover de polipropileno 90 g/m² com proteção UV. O mato deixou de crescer entre os dutos e a inspeção ficou livre, sem a roçada periódica em área operacional.</p></div></div>
<div class="caso" id="vibra-taludes"><div>{F(pre,'obra-vibra-talude','Talude gramado ao lado dos racks de tubulação na Vibra','3/2')}</div><div><div class="cli">Vibra · fábrica de lubrificantes</div><h2 class="d">Roçada de taludes e faixas</h2><p>Roçada dos taludes e das faixas ao longo da dutovia, com equipe própria e equipamentos de proteção.</p></div></div>
<div class="caso" id="sesc-fazendinha"><div>{F(pre,'obra-sesc-hortas','Canteiros da horta do Sesc Fazendinha','3/2')}</div><div><div class="cli">Sesc Fazendinha · Penha, Rio de Janeiro</div><h2 class="d">Hortas e áreas verdes</h2><p>Contrato contínuo com equipe no posto cuidando das hortas e das áreas verdes da unidade. A horta apareceu no Globo Rural.</p></div></div>
</div></section>
<section class="chamada"><div class="w"><h2 class="d">Tem uma área parecida na sua planta?</h2><a class="btn" href="contato.html">Falar com a Verde Brasilis</a></div></section>''')

# ---------------- sobre
pagina('sobre.html', 'Sobre a Verde Brasilis', 'Verde Brasilis Engenharia e Agronomia: controle de vegetação e áreas verdes com equipe própria e engenheiro agrônomo responsável. Uma empresa Grupo BVEK.', 'sobre', lambda pre: f'''
<section class="cab"><div class="w"><div class="trilha"><a href="index.html">Início</a> / Sobre</div><h1 class="d" style="margin-top:24px">Sobre a Verde Brasilis</h1><p class="lead">Engenharia e agronomia aplicadas ao controle de vegetação e às áreas verdes de indústrias e instituições.</p></div></section>
<section class="sec"><div class="w duas">
<div><h2 class="d" style="font-size:32px">Quem somos</h2><p>A Verde Brasilis Engenharia e Agronomia trabalha no Rio de Janeiro com controle de vegetação, manutenção de áreas verdes, corte e destoca, irrigação e hortas. Cada contrato tem engenheiro agrônomo responsável, equipe própria e rotina registrada.</p>
<h2 class="d" style="font-size:32px;margin-top:40px">Como trabalhamos</h2><ul class="lista"><li>Visita técnica e medição antes de toda proposta</li><li>Equipe própria, uniformizada e com EPI</li><li>Equipe treinada nas normas regulamentadoras {NRS}</li><li>Motosserras licenciadas no IBAMA</li><li>Relatório com fotos e metragem ao fim de cada serviço ou mês</li></ul></div>
<div id="grupo"><h2 class="d" style="font-size:32px">Uma empresa Grupo BVEK</h2><p>A Verde Brasilis faz parte do Grupo BVEK, que reúne empresas independentes de engenharia e serviços. Cada uma tem a sua especialidade:</p>
<ul class="lista"><li><a href="https://www.engekat.com.br/" target="_blank" rel="noopener">Engekat Construções</a>: obras, pintura industrial e manutenção</li><li><a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener">BrasiLimp</a>: limpeza técnica e conservação</li><li><a href="https://www.katseguros.com.br/" target="_blank" rel="noopener">Kat Seguros</a>: seguros e garantias</li></ul>
<p><a href="https://www.bvek.com.br/" target="_blank" rel="noopener">Conheça o Grupo BVEK →</a></p></div>
</div></section>
{form(pre)}''')

# ---------------- documentação
pagina('documentacao.html', 'Documentação para fornecedor — Verde Brasilis', 'Dados cadastrais, registros e documentação de segurança da Verde Brasilis para cadastro de fornecedor.', 'docs', lambda pre: f'''
<section class="cab"><div class="w"><div class="trilha"><a href="index.html">Início</a> / Documentação</div><h1 class="d" style="margin-top:24px">Documentação para fornecedor</h1><p class="lead">Os dados para o seu cadastro de fornecedor. Certidões atualizadas são enviadas por e-mail, mediante solicitação.</p></div></section>
<section class="sec"><div class="w"><div class="docs">
<div class="doc"><div class="r">Razão social</div><div class="v">Verde Brasilis Engenharia e Agronomia Ltda.</div></div>
<div class="doc"><div class="r">CNPJ</div><div class="v">{CNPJ}</div></div>
<div class="doc"><div class="r">CREA-RJ</div><div class="v">2017200613</div></div>
<div class="doc"><div class="r">IBAMA · CTF</div><div class="v">6849001</div></div><div class="doc"><div class="r">CRA-RJ</div><div class="v">90-11101</div></div>
<div class="doc"><div class="r">Motosserras</div><div class="v">Licenciadas no IBAMA</div></div>
<div class="doc"><div class="r">Treinamentos da equipe</div><div class="v">NR-01, 06, 10, 12, 18, 33 e 35</div></div>
</div>
<p style="margin-top:40px">Certidões fiscais e trabalhistas, ART e documentação de segurança do trabalho são enviadas para o cadastro e a integração. Peça pelo e-mail <a href="mailto:{EMAIL}">{EMAIL}</a>.</p></div></section>''')

# ---------------- contato
pagina('contato.html', 'Contato e visita técnica — Verde Brasilis', f'Peça uma visita técnica à Verde Brasilis: {TEL}, WhatsApp ou {EMAIL}.', 'contato', lambda pre: f'''
<section class="cab" style="padding-bottom:48px"><div class="w"><div class="trilha"><a href="index.html">Início</a> / Contato</div><h1 class="d" style="margin-top:24px">Solicitar visita técnica</h1><p class="lead">Conte onde é a área e o que precisa ser feito. O agrônomo agenda a visita e envia a proposta.</p></div></section>
{form(pre)}''')

# ---------------- obrigado, privacidade, 404
pagina('obrigado.html', 'Pedido recebido — Verde Brasilis', 'Recebemos o seu pedido de visita técnica.', '', lambda pre: f'''
<section class="sec"><div class="w"><h1 class="d" style="font-size:44px">Pedido recebido.</h1><p class="lead" style="font-size:19px;max-width:620px">Obrigado. Respondemos em até 1 dia útil para agendar a visita técnica. Se for urgente, chame no <a href="{WA}" target="_blank" rel="noopener">WhatsApp</a> ou ligue {TEL}.</p><div class="acoes"><a class="btn" href="index.html">Voltar ao início</a><a class="btn-l" href="servicos/index.html">Ver serviços</a></div></div></section>''')
pagina('privacidade.html', 'Política de privacidade — Verde Brasilis', 'Como a Verde Brasilis trata os dados enviados pelo site.', '', lambda pre: f'''
<section class="sec"><div class="w" style="max-width:860px"><h1 class="d" style="font-size:44px">Política de privacidade</h1>
<p>Esta política explica como a Verde Brasilis Engenharia e Agronomia Ltda. (CNPJ {CNPJ}) trata os dados enviados por este site, conforme a Lei Geral de Proteção de Dados (Lei 13.709/2018).</p>
<h2 class="d" style="font-size:26px;margin-top:32px">Dados que coletamos</h2><p>Nome, cargo, empresa, e-mail, telefone, município e a mensagem que você envia pelo formulário. Também usamos o Google Analytics, pelo Google Tag Manager, para medir visitas de forma agregada.</p>
<h2 class="d" style="font-size:26px;margin-top:32px">Para que usamos</h2><p>Só para responder ao seu pedido, agendar a visita técnica e enviar a proposta. Não vendemos nem cedemos seus dados.</p>
<h2 class="d" style="font-size:26px;margin-top:32px">Seus direitos</h2><p>Você pode pedir acesso, correção ou exclusão dos seus dados pelo e-mail <a href="mailto:{EMAIL}">{EMAIL}</a>.</p></div></section>''')
pagina('404.html', 'Página não encontrada — Verde Brasilis', 'Página não encontrada.', '', lambda pre: f'''
<section class="sec"><div class="w"><h1 class="d" style="font-size:44px">Página não encontrada.</h1><p class="lead" style="font-size:19px">O endereço mudou ou não existe mais. O site da Verde Brasilis foi renovado.</p><div class="acoes"><a class="btn" href="/">Ir para o início</a><a class="btn-l" href="/servicos">Ver serviços</a></div></div></section>''')

# ---------------- vercel.json, sitemap, robots
urls = ['', 'servicos', *[f'servicos/{s["slug"]}' for s in SERVICOS], 'setores', 'trabalhos', 'sobre', 'documentacao', 'contato', 'privacidade']
open('site/sitemap.xml','w').write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + ''.join(f'<url><loc>{BASE}/{u}</loc></url>\n' for u in urls) + '</urlset>\n')
open('site/robots.txt','w').write(f'User-agent: *\nAllow: /\nSitemap: {BASE}/sitemap.xml\n')
vercel = {"cleanUrls": True, "trailingSlash": False,
  "redirects": [
    {"source": "/:path*", "has": [{"type": "host", "value": "verdebrasilis.com.br"}], "destination": "https://www.verdebrasilis.com.br/:path*", "permanent": True},
    {"source": "/index.php", "destination": "/", "permanent": True},
    {"source": "/obras", "destination": "/trabalhos", "permanent": True},
    {"source": "/pintura/:path*", "destination": "https://www.engekat.com.br/", "permanent": True},
    {"source": "/drywall/:path*", "destination": "https://www.engekat.com.br/", "permanent": True},
    {"source": "/steel-frame/:path*", "destination": "https://www.engekat.com.br/", "permanent": True},
    {"source": "/intranet/:path*", "destination": "https://grupo-bvek.vercel.app/", "permanent": False}],
  "headers": [{"source": "/(.*)", "headers": [{"key": "X-Content-Type-Options", "value": "nosniff"}, {"key": "Referrer-Policy", "value": "strict-origin-when-cross-origin"}]}]}
open('site/vercel.json','w').write(json.dumps(vercel, indent=2, ensure_ascii=False))
print('ok', len(urls), 'endereços')
