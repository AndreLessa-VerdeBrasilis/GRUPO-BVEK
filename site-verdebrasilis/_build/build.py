# Gera o site estático da Verde Brasilis (v5, 22/12/2026).
# Uso: python3 build.py  → escreve em ./site
import json, os, html

BASE = 'https://www.verdebrasilis.com.br'
GTM = 'GTM-MDBBGL6B'
TEL = '(21) 3040-3700'
EMAIL = 'comercial@verdebrasilis.com.br'
WA = 'https://wa.me/552130403700?text=Ol%C3%A1%2C%20vim%20pelo%20site%20da%20Verde%20Brasilis%20e%20gostaria%20de%20um%20or%C3%A7amento.'
CNPJ = '27.400.958/0001-26'
CAU = 'PJ79420-1'
NRS = 'NR-01, NR-06, NR-10, NR-12, NR-18, NR-33 e NR-35'
P = lambda t: f'<mark class="pend">[{t}]</mark>'
CLIENTES = ['Vibra', 'Moove', 'Infineum', 'Afton Chemical', 'Ilha Terminal', 'TEDUC', 'Arkema', 'P&amp;G', 'Laboratório Merck', 'Sesc', 'Sesi', 'Senac', 'Firjan', 'FGV', 'Infraero', 'Hospital Copa D’Or', 'Casa França-Brasil']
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
 dict(slug='inventario-florestal-e-levantamento-de-fauna-e-flora', n='07', t='Inventário florestal e levantamento arbóreo, de fauna e flora', curto='Inventário e levantamentos',
  resumo='Cadastro das árvores e estudo da vegetação e da fauna, com mapa e laudo.',
  lead='Identificamos, medimos e mapeamos as árvores e a vegetação da área, e levantamos a flora e a fauna presentes. O resultado é a base técnica para obras, licenciamento, supressão e manejo.',
  foto=('vistoria-arvores',''),
  prob_t='Sem levantamento, a obra para na licença.',
  prob=[('Licença parada','O pedido de supressão ou de manejo precisa do cadastro das árvores com espécie, porte e localização.'),('Compensação mal calculada','Sem inventário, não há como estimar as mudas e o custo da medida compensatória.'),('Projeto refeito','Descobrir uma árvore protegida depois do projeto pronto custa tempo e dinheiro.'),('Risco sem registro','Árvores comprometidas passam despercebidas sem um cadastro com o estado de cada uma.')],
  onde=['Áreas de expansão industrial','Terrenos para obras','Faixas de dutos e de servidão','Pátios e estacionamentos arborizados','Campi e unidades institucionais'],
  passos=[('Escopo','Definição da área e do que o órgão ambiental ou o projeto exige.'),('Campo','Identificação das espécies, medição de altura e diâmetro, fotos e localização de cada árvore.'),('Flora e fauna','Registro da vegetação e dos animais observados na área, com profissional habilitado.'),('Mapa e planilha','Planta com a posição das árvores e planilha com os dados de cada uma.'),('Laudo','Relatório técnico com ART, pronto para o processo.')],
  ficha=[('Dados por árvore','Espécie, altura, diâmetro, estado e localização'),('Entrega','Planta, planilha, fotos e laudo técnico'),('Responsável técnico','Profissional habilitado · ART')],
  faq=[('Qual a diferença entre inventário florestal e levantamento arbóreo?','O inventário florestal estima ou mede a vegetação de uma área maior, como um trecho de mata. O levantamento arbóreo cadastra as árvores uma a uma e é comum em pátios, terrenos urbanos e plantas industriais.'),('O levantamento serve para pedir a autorização de corte?','Serve de base para o pedido. O conteúdo exigido varia com o órgão ambiental e o município, por isso conferimos as exigências antes de ir a campo.'),('Cuidam do restante do licenciamento?','Sim. Apoiamos o pedido junto ao órgão ambiental, a medida compensatória e a execução do corte ou do transplantio.')]),
]

# =====================================================================
# v3 (22/12/2026): redesenho completo. Mata + papel, Bricolage Grotesque
# nos títulos, Source Sans 3 no texto, fotos reais com legenda de campo.
# =====================================================================
FOTOS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'img', 'fotos')

def IMG(pre, nome, alt, prop=None, sizes='(max-width:900px) 100vw, 50vw', eager=False):
    tam = sorted(int(x.rsplit('-', 1)[1][:-5]) for x in _g.glob(f'{FOTOS_DIR}/{nome}-*.webp'))
    src = ', '.join(f'{pre}img/fotos/{nome}-{t}.webp {t}w' for t in tam)
    est = f' style="aspect-ratio:{prop}"' if prop else ''
    carga = 'fetchpriority="high"' if eager else 'loading="lazy"'
    return (f'<img class="ft"{est} src="{pre}img/fotos/{nome}-{tam[-1]}.webp" srcset="{src}" sizes="{sizes}" '
            f'alt="{html.escape(alt)}" {carga} decoding="async">')

def FIG(pre, nome, alt, legenda, prop='3/2', onde='', sizes='(max-width:900px) 100vw, 50vw'):
    o = f'<span class="onde">{onde}</span>' if onde else ''
    return f'<figure class="campo">{IMG(pre, nome, alt, prop, sizes)}<figcaption>{o}{legenda}</figcaption></figure>'

# fotos e legendas de cada serviço
FOTO_SERV = {
 'controle-de-vegetacao-com-manta': ('ground-cover-dutos', 'Ground cover instalado sob os racks de tubulação', 'Ground cover sob os racks de tubulação', 'Vibra, fábrica de lubrificantes'),
 'rocada-mecanizada': ('robo-talude', 'Robô roçador de controle remoto em talude gramado', 'Robô roçador em talude', 'Roçada mecanizada'),
 'manutencao-de-areas-verdes': ('plantio', 'Jardineiro uniformizado e com luvas plantando em canteiro', 'Canteiros mantidos pela equipe no posto', 'Sesc Fazendinha, Penha'),
 'corte-poda-e-destoca': ('corte-motosserra', 'Operador com capacete de viseira, protetor auricular, luvas e calça de proteção cortando galhos com motosserra', 'Corte e remoção de galhos com motosserra', 'Equipe Verde Brasilis com EPI completo'),
 'irrigacao-automatizada': ('estufa-nebulizacao', 'Nebulização em estufa de mudas', 'Irrigação por aspersão nos canteiros', 'Sesc Fazendinha, Penha'),
 'inventario-florestal-e-levantamento-de-fauna-e-flora': ('vistoria-arvores', 'Dois profissionais com capacete e uniforme avaliando árvores em área industrial', '', ''),
 'hortas-viveiros-e-mudas': ('horta-larga', 'Canteiros da horta institucional', 'Horta institucional', 'Sesc Fazendinha, Penha'),
}


# =====================================================================
# v4 (22/12/2026): estrutura inspirada no site da BrasiLimp (cartões com
# foto, barra lateral nos serviços, passos, faixa de chamada), com a
# identidade da Verde Brasilis: mata + laranja, Bricolage Grotesque e o
# anel laranja com o check do logo como elemento gráfico.
# =====================================================================
MARCA_SVG = '<svg class="anel" viewBox="0 0 46 46" aria-hidden="true"><circle cx="21" cy="25" r="16" fill="none" stroke="#F28A2E" stroke-width="5"/><path d="M12 24l8 8L40 7" fill="none" stroke="#3CB043" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/></svg>'

def head(titulo, desc, caminho, pre):
    can = BASE + ('/' + caminho if caminho else '/')
    ld = {"@context":"https://schema.org","@type":"LocalBusiness","name":"Verde Brasilis","legalName":"Verde Brasilis Engenharia e Agronomia Ltda.","taxID":CNPJ,"url":BASE+"/","logo":BASE+"/img/verde-brasilis-logo.png","image":BASE+"/img/fotos/og-verde-brasilis.jpg","telephone":"+55-21-3040-3700","email":EMAIL,"areaServed":"Rio de Janeiro","address":{"@type":"PostalAddress","addressLocality":"Rio de Janeiro","addressRegion":"RJ","addressCountry":"BR"},"parentOrganization":{"@type":"Organization","name":"Grupo BVEK","url":"https://www.bvek.com.br/"}}
    return f'''<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(titulo)}</title>
<meta name="description" content="{html.escape(desc)}">
<link rel="canonical" href="{can}">
<meta property="og:title" content="{html.escape(titulo)}"><meta property="og:description" content="{html.escape(desc)}"><meta property="og:url" content="{can}"><meta property="og:type" content="website"><meta property="og:locale" content="pt_BR"><meta property="og:image" content="{BASE}/img/fotos/og-verde-brasilis.jpg">
<meta name="theme-color" content="#0B3018">
<link rel="icon" href="{pre}img/favicon.png" type="image/png">
<link rel="stylesheet" href="{pre}css/vb.css">
<script>(function(w,d,s,l,i){{w[l]=w[l]||[];w[l].push({{'gtm.start':new Date().getTime(),event:'gtm.js'}});var f=d.getElementsByTagName(s)[0],j=d.createElement(s),dl=l!='dataLayer'?'&l='+l:'';j.async=true;j.src='https://www.googletagmanager.com/gtm.js?id='+i+dl;f.parentNode.insertBefore(j,f);}})(window,document,'script','dataLayer','{GTM}');</script>
<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>
</head>
<body>
<noscript><iframe src="https://www.googletagmanager.com/ns.html?id={GTM}" height="0" width="0" style="display:none;visibility:hidden"></iframe></noscript>
<a class="pular" href="#conteudo">Pular para o conteúdo</a>
'''

def topo(pre, atual):
    itens = [('como-trabalhamos.html','Como trabalhamos','como'),('trabalhos.html','Trabalhos','obras'),('sobre.html','Empresa','sobre')]
    nav = ''.join(f'<a href="{pre}{h}"{" aria-current=page" if k==atual else ""}>{t}</a>' for h,t,k in itens)
    sub = ''.join(f'<a href="{pre}servicos/{s["slug"]}.html">{s["t"]}</a>' for s in SERVICOS) + f'<a href="{pre}servicos/index.html"><b>Todos os serviços</b></a>'
    return f'''<div class="barra"><div class="w"><span>Uma empresa <a href="https://www.bvek.com.br/" target="_blank" rel="noopener">Grupo BVEK</a></span><span><a href="tel:+552130403700">{TEL}</a><a href="mailto:{EMAIL}">{EMAIL}</a></span></div></div>
<header class="topo"><div class="w">
<a class="marca" href="{pre}index.html" aria-label="Verde Brasilis, página inicial"><img src="{pre}img/verde-brasilis-logo.png" alt="Verde Brasilis" width="128" height="78"></a>
<button class="abre" aria-expanded="false" aria-controls="menu">Menu</button>
<nav class="menu" id="menu" aria-label="Principal"><div class="tem"><a href="{pre}servicos/index.html"{" aria-current=page" if atual=="servicos" else ""}>Serviços</a><div class="sub">{sub}</div></div>{nav}<a class="menu-cta" href="{pre}contato.html">Pedir visita técnica</a></nav>
</div></header>
<main id="conteudo">
'''

def chamada(pre, titulo='Vamos olhar a sua área?', texto='Agendamos uma visita técnica sem custo. O engenheiro agrônomo mede a área e envia a proposta com metragem, prazo e responsável técnico.'):
    return f'''<section class="chamada">{IMG(pre,'hero-talude','',None,'100vw')}<div class="w"><h2>{titulo}</h2><p class="lead" style="color:inherit">{texto}</p><a class="btn" href="{pre}contato.html">Pedir visita técnica</a></div></section>'''

def rodape(pre):
    serv = ''.join(f'<li><a href="{pre}servicos/{s["slug"]}.html">{s["t"]}</a></li>' for s in SERVICOS) + f'<li><a href="{pre}servicos/index.html"><b>Todos os serviços</b></a></li>'
    return f'''</main>
<footer class="rodape"><div class="w">
<div class="rod-topo">
<div class="rod-id"><span class="rod-logo"><img src="{pre}img/verde-brasilis-logo.png" alt="Verde Brasilis" width="130" height="80"></span><p>Controle de vegetação e áreas verdes para indústrias, instituições e grandes empresas no estado do Rio de Janeiro.</p></div>
<div><h2>Serviços</h2><ul>{serv}</ul></div>
<div><h2>Verde Brasilis</h2><ul><li><a href="{pre}como-trabalhamos.html">Como trabalhamos</a></li><li><a href="{pre}trabalhos.html">Trabalhos realizados</a></li><li><a href="{pre}setores.html">Setores atendidos</a></li><li><a href="{pre}sobre.html">Empresa</a></li><li><a href="{pre}documentacao.html">Documentação para fornecedor</a></li><li><a href="{pre}codigo-de-etica.html">Código de Ética e Conduta</a></li><li><a href="https://www.bvek.com.br/ouvidoria" target="_blank" rel="noopener">Ouvidoria</a></li><li><a href="{pre}privacidade.html">Política de privacidade</a></li></ul></div>
<div><h2>Contato</h2><ul><li><a href="tel:+552130403700">{TEL}</a></li><li><a href="{WA}" target="_blank" rel="noopener">WhatsApp {TEL}</a></li><li><a href="mailto:{EMAIL}">{EMAIL}</a></li><li>Segunda a sexta, 8h às 18h</li><li>Rio de Janeiro, RJ</li></ul></div>
</div>
<div class="rod-grupo"><b>Uma empresa Grupo BVEK</b><a href="https://www.bvek.com.br/" target="_blank" rel="noopener">Grupo BVEK</a><a href="https://www.engekat.com.br/" target="_blank" rel="noopener">Engekat</a><a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener">BrasiLimp</a><a href="https://www.katseguros.com.br/" target="_blank" rel="noopener">Kat Seguros</a></div>
<div class="legal"><span>Verde Brasilis Engenharia e Agronomia Ltda., CNPJ {CNPJ}. CREA-RJ 2017200613, CAU {CAU}, IBAMA CTF 6849001, CRA-RJ 90-11101.</span><span>© 2026 Verde Brasilis</span></div>
</div></footer>
<script>{{const b=document.querySelector('.abre');b.addEventListener('click',()=>{{const a=document.body.classList.toggle('menu-aberto');b.setAttribute('aria-expanded',a)}})}}</script>
<script src="{pre}js/orcamento.js" defer></script>
</body>
</html>
'''

def form(pre, servico=''):
    opts = ''.join(f'<option value="{html.escape(n)}">{html.escape(n)}</option>' for n in TODOS_SERVICOS)
    return f'''<form class="orc" data-orcamento data-marca="verdebrasilis" data-to="{EMAIL}" data-ok="{pre}obrigado.html" novalidate>
<label>Empresa<input name="empresa" required autocomplete="organization"></label>
<label>Nome e cargo<input name="nome" required autocomplete="name"></label>
<label>E-mail<input type="email" name="email" required autocomplete="email"></label>
<label>Telefone<input type="tel" name="telefone" autocomplete="tel"></label>
<label>Serviço<select name="servico"><option value="">Escolha</option>{opts}<option value="Outro">Outro ou mais de um</option></select></label>
<label>Município<input name="local"></label>
<label class="full">Tamanho aproximado da área e o que precisa ser feito<textarea name="mensagem" rows="5"></textarea></label>
<button type="submit" class="btn">Pedir visita técnica</button>
<small>Ao enviar, você concorda com a <a href="{pre}privacidade.html">política de privacidade</a>. Usamos seus dados só para responder a este pedido.</small>
</form>'''

def pagina(caminho, titulo, desc, atual, corpo):
    pre = '../' if '/' in caminho else ''
    url = caminho.replace('index.html','').replace('.html','')
    s = head(titulo, desc, url, pre) + topo(pre, atual) + corpo(pre) + rodape(pre)
    os.makedirs(os.path.dirname('site/' + caminho) or 'site', exist_ok=True)
    open('site/' + caminho, 'w', encoding='utf-8').write(s)

def foto_canto(pre, nome, alt, prop='4/3', sizes='(max-width:900px) 100vw, 50vw', eager=False, classe=''):
    return f'<div class="foto-canto {classe}">{IMG(pre, nome, alt, prop, sizes, eager)}</div>'
CONTATO = None
CATALOGO = [
 ('Controle de vegetação', [
   ('Ground cover sob dutovias, racks e cercas', 'controle-de-vegetacao-com-manta'),
   ('Roçada de mato, capim e gramado em grandes áreas', 'rocada-mecanizada'),
   ('Roçadas e capinas em taludes, áreas inclinadas e áreas classificadas', 'rocada-mecanizada'),
   ('Operadores de roçadeira com NR-35 para trabalho em áreas altas', 'rocada-mecanizada'),
   ('Roçada com robô de controle remoto', 'rocada-mecanizada')]),
 ('Árvores e palmeiras', [
   ('Corte, poda e destoca', 'corte-poda-e-destoca'),
   ('Poda técnica de alto risco', 'corte-poda-e-destoca'),
   ('Transplantio de árvores e palmeiras de grande porte', CONTATO),
   ('Trituração de galhos e destinação', 'corte-poda-e-destoca')]),
 ('Meio ambiente e licenciamento', [
   ('Licenciamento junto aos órgãos ambientais', CONTATO),
   ('Inventário florestal', 'inventario-florestal-e-levantamento-de-fauna-e-flora'),
   ('Levantamento arbóreo', 'inventario-florestal-e-levantamento-de-fauna-e-flora'),
   ('Levantamento de fauna e flora', 'inventario-florestal-e-levantamento-de-fauna-e-flora'),
   ('Medida compensatória', CONTATO),
   ('Laudos e autorizações para supressão e poda', CONTATO)]),
 ('Jardinagem e paisagismo', [
   ('Contratos de jardinagem com equipe no posto', 'manutencao-de-areas-verdes'),
   ('Projetos de paisagismo', CONTATO),
   ('Jardins verticais', CONTATO),
   ('Telhado ecológico', CONTATO),
   ('Áreas de descompressão para funcionários', CONTATO),
   ('Irrigação automatizada', 'irrigacao-automatizada'),
   ('Hortas, viveiros e mudas', 'hortas-viveiros-e-mudas')]),
]
TODOS_SERVICOS = [n for _, itens in CATALOGO for n, _ in itens]

def catalogo(pre):
    col = ''
    for g, itens in CATALOGO:
        li = ''
        for n, slug in itens:
            href = f'{pre}servicos/{slug}.html' if slug else f'{pre}contato.html'
            li += f'<li><a href="{href}">{n}</a></li>'
        col += f'<div class="cat-grupo"><h3>{g}</h3><ul class="cat">{li}</ul></div>'
    return f'<div class="catalogo">{col}</div>'

CAMPO = [
 ('campo-poda-escalada', 'Arborista ancorado na árvore com cinto, cordas, capacete e viseira, cortando com motosserra', 'Poda técnica de alto risco por escalada'),
 ('campo-plataforma', 'Plataforma elevatória posicionada junto à copa de uma árvore durante a poda', 'Poda com plataforma elevatória'),
 ('transplantio-guindaste', 'Palmeira de grande porte sendo içada por guindaste, com apoio de retroescavadeira', 'Transplantio de palmeiras de grande porte'),
 ('campo-rocada-talude', 'Operador com capacete, viseira e roçadeira trabalhando em talude inclinado', 'Roçada em talude e área inclinada'),
 ('campo-rocada-nr35', 'Operador de roçadeira preso por corda de segurança em talude íngreme', 'Roçadeira com NR-35 em áreas altas'),
 ('campo-equipe', 'Equipe com cintos de segurança e capacetes preparando o trabalho em encosta', 'Equipe própria, treinada e com EPI'),
]
def galeria(pre):
    return '<div class="galeria">' + ''.join(f'<figure>{IMG(pre,n,a,None,"(max-width:760px) 50vw, 42vw")}<figcaption>{c}</figcaption></figure>' for n,a,c in CAMPO) + '</div>'
def cards_serv(pre, excluir=None):
    out = ''
    ordem = {'controle-de-vegetacao-com-manta':'g','inventario-florestal-e-levantamento-de-fauna-e-flora':'l'}
    for s in SERVICOS:
        nome, alt, _, _ = FOTO_SERV[s['slug']]
        c = ordem.get(s['slug'], '')
        out += f'''<a class="{c}" href="{pre}servicos/{s["slug"]}.html">{IMG(pre, nome, alt, None, '(max-width:1020px) 100vw, 50vw' if c else '(max-width:1020px) 50vw, 25vw')}<div><h3>{s["t"]}</h3><p>{s["resumo"]}</p></div></a>'''
    out += f'<a class="t" href="{pre}{"contato.html" if pre else "servicos/index.html"}"><div><h3>{"Não achou o que precisa? Fale com o agrônomo" if pre else "Licenciamento, paisagismo e todos os serviços"}</h3></div></a>'
    return f'<div class="mosaico">{out}</div>'
def cab(pre, trilha, titulo, lead, foto=None):
    f = f'<div class="cab-foto">{IMG(pre, foto[0], foto[1], None, "(max-width:900px) 100vw, 50vw", True)}</div>' if foto else ''
    return f'''<section class="cab{' com-foto' if foto else ''}"><div class="w cab-g"><nav class="trilha" aria-label="Você está em"><a href="{pre}index.html">Início</a> <span aria-hidden="true">›</span> {trilha}</nav><h1>{titulo}</h1><p class="lead">{lead}</p></div>{f}</section>'''
def lista_ck(itens, classe=''):
    return f'<ul class="ck {classe}">' + ''.join(f'<li>{i}</li>' for i in itens) + '</ul>'
PILARES = [('Agrônomo responsável','Cada contrato tem engenheiro agrônomo responsável e ART.'),
           ('Equipe própria','Profissionais contratados, treinados e uniformizados, com EPI.'),
           ('Registros em dia','CREA-RJ, IBAMA e CRA, motosserras licenciadas no IBAMA.'),
           ('Relatório com fotos','Metragem, fotos e o que foi feito, por serviço ou por mês.')]

SETORES_LISTA = [('Indústrias e fábricas','Áreas de produção, utilidades, pátios e taludes, com integração de segurança.'),
 ('Óleo e gás e terminais','Dutovias, racks, bases de tanques e aceiros, com permissão de trabalho.'),
 ('Instituições e órgãos públicos','Contratos contínuos com equipe no posto e medição mensal.'),
 ('Hospitais e saúde','Áreas verdes e jardins mantidos sem atrapalhar a rotina da unidade.'),
 ('Sedes e escritórios','Jardins, gramados e irrigação de sedes de grandes empresas.'),
 ('Grandes áreas externas','Terrenos, glebas, margens de vias e faixas de domínio.')]

CLIENTES_HTML = '<ul class="clientes">' + ''.join(f'<li>{c}</li>' for c in CLIENTES) + '</ul>'

TRABALHOS = [
 ('vibra-manta', 'depois-dutovia', 'Dutos com ground cover preto instalado por baixo', 'Vibra, fábrica de lubrificantes', 'Ground cover sob 800 m de dutovia',
  'Um trecho de 800 m sob os racks de tubulação recebeu ground cover de polipropileno 90 g/m² com proteção UV. O mato parou de crescer entre os dutos e a inspeção ficou livre, sem roçada periódica em área operacional.'),
 ('vibra-taludes', 'obra-vibra-talude', 'Talude gramado ao lado dos racks de tubulação', 'Vibra, fábrica de lubrificantes', 'Roçada de taludes e faixas',
  'Roçada dos taludes e das faixas ao longo da dutovia, com equipe própria e equipamentos de proteção.'),
 ('sesc-fazendinha', 'obra-sesc-hortas', 'Canteiros da horta do Sesc Fazendinha', 'Sesc Fazendinha, Penha', 'Hortas e áreas verdes com equipe no posto',
  'Contrato contínuo: a equipe fica no posto e cuida das hortas e das áreas verdes da unidade. A horta já apareceu no Globo Rural.'),
]

def cards_trab(pre):
    def c(x, prop, cl=''):
        a,img,alt,onde,tit,_ = x
        return f'<a class="{cl}" href="{pre}trabalhos.html#{a}">{foto_canto(pre,img,alt,prop,"(max-width:820px) 100vw, 55vw")}<span class="cli">{onde}</span><h3>{tit}</h3></a>'
    return f'<div class="trab">{c(TRABALHOS[0],"4/3.6","um")}<div class="dois">{c(TRABALHOS[1],"16/8")}{c(TRABALHOS[2],"16/8")}</div></div>'
# ---------------- início
REGS = [('CREA-RJ','2017200613'),('CAU',CAU),('IBAMA, cadastro técnico','6849001'),('CRA-RJ','90-11101')]
pagina('index.html', 'Verde Brasilis: controle de vegetação e áreas verdes industriais no RJ',
 'Ground cover sob dutovias, roçada mecanizada, áreas verdes, corte e destoca, inventário florestal e licenciamento para indústrias e instituições no Rio de Janeiro.', 'inicio', lambda pre: f'''
<section class="ab">
<div class="ab-txt"><h1>Vegetação sob controle em áreas industriais.</h1>
<p class="lead">Controle de vegetação, arborismo, licenciamento ambiental e áreas verdes para indústrias, terminais e instituições no Rio de Janeiro. Equipe própria e engenheiro agrônomo responsável em cada contrato.</p>
<div class="acoes"><a class="btn" href="contato.html">Pedir visita técnica</a><a class="btn-linha" href="servicos/index.html">Ver os serviços</a></div></div>
<figure class="ab-foto">{IMG(pre,'abertura-caminhao','Profissional da Verde Brasilis com cinto de segurança, talabarte, capacete com abafador e uniforme refletivo, diante de uma árvore de grande porte e do caminhão com guindaste',None,'(max-width:900px) 100vw, 55vw',True)}</figure>
</section>
<section class="regs" aria-label="Registros da empresa"><div class="w"><dl>{''.join(f'<div><dt>{a}</dt><dd>{b}</dd></div>' for a,b in REGS)}</dl></div></section>
<section class="sec"><div class="w">
<div class="sec-cab"><h2>Do mato sob a dutovia à árvore de grande porte.</h2><p>Sete frentes de trabalho, cada uma com método, equipe e equipamento próprios.</p></div>
{cards_serv(pre)}</div></section>
<section class="sec escuro"><div class="w">
<div class="duas"><h2>Ground cover no lugar da roçada de todo mês.</h2><div><p class="lead" style="color:inherit">Sem luz, o mato não nasce. A chuva continua infiltrando no solo e a faixa sob os dutos fica livre para inspeção, sem equipe voltando à área operacional a cada mês.</p>
<div class="acoes"><a class="btn" href="servicos/controle-de-vegetacao-com-manta.html">Conhecer o ground cover</a></div></div></div>
<dl class="dados"><div><dt>800 m</dt><dd>de dutovia cobertos na fábrica de lubrificantes da Vibra</dd></div><div><dt>24 meses</dt><dd>de garantia, com reposição programada</dd></div><div><dt>90 g/m²</dt><dd>de polipropileno com proteção UV</dd></div></dl>
<div class="ad"><figure>{IMG(pre,'antes-dutovia','Vegetação alta crescendo sob os racks de tubulação')}<figcaption>Antes</figcaption></figure><figure>{IMG(pre,'depois-dutovia','Dutos com ground cover preto instalado por baixo')}<figcaption>Depois</figcaption></figure></div>
<p>Trechos diferentes da mesma fábrica.</p>
</div></section>
<section class="sec"><div class="w">
<div class="sec-cab"><h2>Altura, encosta e máquina pesada.</h2><p>Trabalho com cinto, ancoragem e equipe treinada em {NRS.split(',')[0]}, NR-12, NR-33 e NR-35, entre outras normas.</p></div>
{galeria(pre)}</div></section>
<section class="sec claro"><div class="w">
<div class="sec-cab"><h2>Tudo o que fazemos</h2><p>Contrato contínuo ou serviço pontual, sempre com responsável técnico.</p></div>
{catalogo(pre)}</div></section>
<section class="sec"><div class="w">
<div class="sec-cab"><h2>Trabalhos realizados</h2><p><a class="mais" href="trabalhos.html">Ver todos os trabalhos</a></p></div>
{cards_trab(pre)}
<div class="quem"><h3>Quem já contratou</h3>{CLIENTES_HTML}</div>
</div></section>
<section class="sec claro"><div class="w"><div class="sec-cab"><h2>Onde trabalhamos</h2></div>
<ul class="setores">{''.join(f'<li><h3>{a}</h3><p>{b}</p></li>' for a,b in SETORES_LISTA)}</ul></div></section>
{chamada(pre)}''')

# ---------------- serviços (índice)
pagina('servicos/index.html', 'Serviços: Verde Brasilis', 'Ground cover, roçada mecanizada, manutenção de áreas verdes, corte, poda e destoca, irrigação e hortas no Rio de Janeiro.', 'servicos', lambda pre: f'''
{cab(pre,'Serviços','Serviços','Do controle de vegetação ao paisagismo, do corte de árvores ao licenciamento ambiental. Contrato contínuo ou serviço pontual, sempre com responsável técnico.')}
<section class="sec"><div class="w">{cards_serv(pre)}
<h2 style="margin:clamp(64px,8vw,112px) 0 40px">Todos os serviços</h2>{catalogo(pre)}
<p class="nota">Limpeza técnica fica com a <a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener">BrasiLimp</a>. Obras, pintura e fachadas, com a <a href="https://www.engekat.com.br/" target="_blank" rel="noopener">Engekat</a>. As duas são empresas do Grupo BVEK.</p></div></section>
{chamada(pre)}''')

# ---------------- cada serviço
def lateral(pre, atual):
    outros = ''.join(f'<li><a href="{pre}servicos/{x["slug"]}.html"{" aria-current=page" if x["slug"]==atual else ""}>{x["t"]}</a></li>' for x in SERVICOS)
    return f'''<aside class="lateral">
<div class="lat-box"><h2>Serviços</h2><ul class="lat-lista">{outros}<li><a href="{pre}servicos/index.html"><b>Todos os serviços</b></a></li></ul></div>
<div class="lat-box"><h2>Fale com a Verde Brasilis</h2><p><a href="tel:+552130403700">{TEL}</a><br><a href="{WA}" target="_blank" rel="noopener">WhatsApp</a><br><a href="mailto:{EMAIL}">{EMAIL}</a></p><a class="btn" href="{pre}contato.html">Pedir visita técnica</a></div>
<div class="lat-box reg"><h2>Registros</h2><dl><div><dt>CREA-RJ</dt><dd>2017200613</dd></div><div><dt>CAU</dt><dd>'''+CAU+f'''</dd></div><div><dt>IBAMA, CTF</dt><dd>6849001</dd></div><div><dt>CRA-RJ</dt><dd>90-11101</dd></div></dl></div>
</aside>'''

for s in SERVICOS:
    def corpo(pre, s=s):
        nome, alt, leg, onde = FOTO_SERV[s['slug']]
        prob = ''.join(f'<li><h3>{a}</h3><p>{b}</p></li>' for a,b in s['prob'])
        passos = ''.join(f'<li><span class="n">{i+1}</span><h3>{a}</h3><p>{b}</p></li>' for i,(a,b) in enumerate(s['passos']))
        faq = ''.join(f'<details><summary>{q}</summary><p>{r}</p></details>' for q,r in s['faq'])
        ficha = ''
        if s.get('ficha'):
            linhas = ''.join(f'<tr><th scope="row">{a}</th><td>{b}</td></tr>' for a,b in s['ficha'])
            ficha = f'<h2 id="ficha">Ficha técnica</h2><table class="spec"><tbody>{linhas}</tbody></table>'
            if s.get('comp'):
                ficha += '''<h2>Roçada ou ground cover</h2><table class="spec comp"><thead><tr><th></th><th scope="col">Roçada</th><th scope="col">Ground cover</th></tr></thead><tbody>
<tr><th scope="row">Permissões de trabalho</th><td>A cada roçada</td><td>Só na instalação</td></tr>
<tr><th scope="row">Equipe na área operacional</th><td>Toda vez que o mato volta</td><td>Só nas vistorias</td></tr>
<tr><th scope="row">Água da chuva</th><td>Infiltra</td><td>Infiltra pela trama</td></tr></tbody></table>'''
        return f'''
{cab(pre, f'<a href="index.html">Serviços</a> <span aria-hidden="true">›</span> {s["curto"]}', s["t"], s["lead"], (nome, alt)).replace('</p></div><div class="cab-foto">', '</p><div class="acoes"><a class="btn" href="'+pre+'contato.html">Pedir visita técnica</a></div></div><div class="cab-foto">',1)}
<section class="sec"><div class="w com-lateral">
<div class="conteudo">
<h2>{s["prob_t"]}</h2><ul class="probs">{prob}</ul>
<h2>Onde aplicamos</h2>{lista_ck(s["onde"])}
<h2>Como funciona</h2><ol class="passos">{passos}</ol>
{ficha}
<h2>Perguntas frequentes</h2><div class="faq">{faq}</div>
</div>
{lateral(pre, s["slug"])}
</div></section>
{chamada(pre)}'''
    pagina(f'servicos/{s["slug"]}.html', f'{s["t"]} no Rio de Janeiro: Verde Brasilis', s['lead'], 'servicos', corpo)

# ---------------- como trabalhamos
COMO = [('Visita técnica','O engenheiro agrônomo vai até a área, mede e entende a rotina da unidade, os acessos e as exigências de segurança.'),
        ('Plano e proposta','Proposta com metragem, método, equipe, equipamentos, prazo e responsável técnico. Sem valor escondido.'),
        ('Integração e documentação','Documentos de segurança, ART e integração da equipe antes de entrar na área.'),
        ('Execução com equipe própria','Equipe uniformizada e com EPI, supervisor no campo e equipamentos licenciados.'),
        ('Relatório e medição','Relatório com fotos e metragem ao fim de cada serviço ou mês, no formato que o seu contrato exigir.')]
pagina('como-trabalhamos.html', 'Como trabalhamos: Verde Brasilis', 'Da visita técnica ao relatório com fotos: como a Verde Brasilis planeja e executa o controle de vegetação.', 'como', lambda pre: f'''
{cab(pre,'Como trabalhamos','Como trabalhamos','Antes de cortar qualquer coisa, a gente mede e planeja. Depois, executa com equipe própria e registra o que foi feito.',('corte-motosserra','Operador com capacete de viseira e EPI completo cortando galhos com motosserra'))}
<section class="sec"><div class="w"><ol class="passos grande">{''.join(f'<li><span class="n">{i+1}</span><h3>{a}</h3><p>{b}</p></li>' for i,(a,b) in enumerate(COMO))}</ol></div></section>
<section class="sec claro"><div class="w duas centro"><div><h2>Segurança e conformidade</h2>{lista_ck(['Engenheiro agrônomo responsável e ART','Equipe treinada nas normas '+NRS,'Motosserras licenciadas no IBAMA (LPU)','CREA-RJ 2017200613, CAU '+CAU+', IBAMA CTF 6849001, CRA-RJ 90-11101','Documentação para cadastro de fornecedor e integração'],'uma')}<a class="btn-linha" href="documentacao.html">Documentação para fornecedor</a></div>
{foto_canto(pre,'hero-rocada','Operador com EPI completo roçando talude','4/3')}</div></section>
{chamada(pre)}''')

# ---------------- setores
pagina('setores.html', 'Setores atendidos: Verde Brasilis', 'Indústrias, óleo e gás e terminais, instituições, hospitais, sedes de empresas e grandes áreas externas no Rio de Janeiro.', 'setores', lambda pre: f'''
{cab(pre,'Setores','Setores atendidos','Cada setor tem as suas exigências de segurança, documentação e rotina. O plano de trabalho parte delas.')}
<section class="sec"><div class="w"><ul class="setores">{''.join(f'<li><h3>{a}</h3><p>{b}</p></li>' for a,b in SETORES_LISTA)}</ul></div></section>
{chamada(pre)}''')

# ---------------- trabalhos realizados
pagina('trabalhos.html', 'Trabalhos realizados: Verde Brasilis', 'Trabalhos da Verde Brasilis em controle de vegetação e áreas verdes para indústrias e instituições no Rio de Janeiro.', 'obras', lambda pre: f'''
{cab(pre,'Trabalhos realizados','Trabalhos realizados','Controle de vegetação e áreas verdes para indústrias e instituições no Rio de Janeiro.')}
<section class="sec"><div class="w">
{''.join(f'<article class="caso" id="{a}">{foto_canto(pre,img,alt,"3/2","(max-width:900px) 100vw, 55vw")}<div><span class="cli">{onde}</span><h2>{tit}</h2><p>{txt}</p></div></article>' for a,img,alt,onde,tit,txt in TRABALHOS)}
<div class="quem"><h3>Quem já contratou a Verde Brasilis</h3>{CLIENTES_HTML}</div>
</div></section>
{chamada(pre,'Tem uma área parecida na sua planta?')}''')

# ---------------- empresa
pagina('sobre.html', 'Empresa: Verde Brasilis', 'Verde Brasilis Engenharia e Agronomia: controle de vegetação e áreas verdes com equipe própria e engenheiro agrônomo responsável. Uma empresa do Grupo BVEK.', 'sobre', lambda pre: f'''
{cab(pre,'Empresa','Engenharia e agronomia aplicadas às áreas verdes','A Verde Brasilis cuida da vegetação de indústrias e instituições no Rio de Janeiro desde 2011.',('campo-equipe','Equipe com cintos de segurança e capacetes preparando o trabalho em encosta'))}
<section class="sec"><div class="w duas"><div><h2>Quem somos</h2><p>A Verde Brasilis Engenharia e Agronomia trabalha com controle de vegetação, áreas verdes, arborismo, inventário florestal, irrigação e hortas. Cada contrato tem engenheiro agrônomo responsável, equipe própria e rotina registrada.</p>{lista_ck(['Visita técnica e medição antes de toda proposta','Equipe própria, uniformizada e com EPI','Relatório com fotos e metragem'],'uma')}</div>
<div><h2>Uma empresa do Grupo BVEK</h2><p>O Grupo BVEK reúne empresas independentes de engenharia e serviços, cada uma com a sua especialidade e o seu time.</p>
<ul class="grupo-lista"><li><a href="https://www.engekat.com.br/" target="_blank" rel="noopener"><b>Engekat Construções</b>Obras, pintura industrial e manutenção</a></li><li><a href="https://www.brasilimp.com.br/" target="_blank" rel="noopener"><b>BrasiLimp</b>Limpeza técnica e conservação</a></li><li><a href="https://www.katseguros.com.br/" target="_blank" rel="noopener"><b>Kat Seguros</b>Seguros e garantias</a></li><li><a href="https://www.bvek.com.br/" target="_blank" rel="noopener"><b>Grupo BVEK</b>Conheça o grupo</a></li></ul></div></div></section>
{chamada(pre)}''')

# ---------------- documentação
pagina('documentacao.html', 'Documentação para fornecedor: Verde Brasilis', 'Dados cadastrais, registros e documentação de segurança da Verde Brasilis para cadastro de fornecedor.', 'sobre', lambda pre: f'''
{cab(pre,'Documentação','Documentação para fornecedor','Os dados para o seu cadastro. Certidões atualizadas seguem por e-mail, quando solicitadas.')}
<section class="sec"><div class="w estreita">
<table class="spec"><tbody>
<tr><th scope="row">Razão social</th><td>Verde Brasilis Engenharia e Agronomia Ltda.</td></tr>
<tr><th scope="row">CNPJ</th><td>{CNPJ}</td></tr>
<tr><th scope="row">CREA-RJ</th><td>2017200613</td></tr>
<tr><th scope="row">CAU</th><td>{CAU}</td></tr>
<tr><th scope="row">IBAMA, cadastro técnico federal</th><td>6849001</td></tr>
<tr><th scope="row">CRA-RJ</th><td>90-11101</td></tr>
<tr><th scope="row">Motosserras</th><td>Licenciadas no IBAMA</td></tr>
<tr><th scope="row">Treinamentos da equipe</th><td>{NRS}</td></tr>
</tbody></table>
<p class="nota">Certidões fiscais e trabalhistas, ART e documentação de segurança do trabalho são enviadas para o cadastro e a integração. Peça pelo e-mail <a href="mailto:{EMAIL}">{EMAIL}</a>. O <a href="codigo-de-etica.html">Código de Ética e Conduta</a> está publicado neste site.</p></div></section>
{chamada(pre)}''')

# ---------------- código de ética (texto oficial, lido de site/codigo-de-etica.html)
import re as _re
_et = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'site', 'codigo-de-etica.html'), encoding='utf-8').read()
_sum = _re.search(r'<ol>(.*?)</ol>\s*</aside>', _et, _re.S).group(1)
_art = _re.search(r'<article class="texto">(.*?)</article>', _et, _re.S).group(1).replace('href="ouvidoria"', 'href="https://www.bvek.com.br/ouvidoria" target="_blank" rel="noopener"').replace('btn btn-pri', 'btn')
pagina('codigo-de-etica.html', 'Código de Ética e Conduta: Verde Brasilis', 'Valores, princípios e regras que orientam sócios, colaboradores, fornecedores e parceiros da Verde Brasilis.', 'sobre', lambda pre: f'''
{cab(pre,'<a href="sobre.html">Empresa</a> <span aria-hidden="true">›</span> Código de ética','Código de Ética e Conduta','Os valores, princípios e regras que orientam sócios, colaboradores, fornecedores e parceiros em todas as nossas relações. Edição 00, revisão 01.')}
<section class="sec"><div class="w doc"><aside class="sumario" aria-label="Sumário"><h2>Sumário</h2><ol>{_sum}</ol></aside><article class="etica">{_art}</article></div></section>''')

# ---------------- contato
pagina('contato.html', 'Pedir visita técnica: Verde Brasilis', f'Peça uma visita técnica à Verde Brasilis: {TEL}, WhatsApp ou {EMAIL}.', 'contato', lambda pre: f'''
{cab(pre,'Contato','Pedir visita técnica','Conte onde fica a área e o que precisa ser feito. O engenheiro agrônomo agenda a visita e envia a proposta. Respondemos em até 1 dia útil.')}
<section class="sec"><div class="w com-lateral contato-g">
<div class="form-box">{form(pre)}</div>
<aside class="lateral"><div class="lat-box"><h2>Prefere falar agora?</h2><p><a href="tel:+552130403700">{TEL}</a><br><a href="{WA}" target="_blank" rel="noopener">WhatsApp</a><br><a href="mailto:{EMAIL}">{EMAIL}</a></p><p>Segunda a sexta, 8h às 18h.</p></div></aside>
</div></section>''')

# ---------------- obrigado, privacidade, 404
pagina('obrigado.html', 'Pedido recebido: Verde Brasilis', 'Recebemos o seu pedido de visita técnica.', '', lambda pre: f'''
<section class="sec"><div class="w estreita"><h1>Pedido recebido.</h1><p class="lead">Respondemos em até 1 dia útil para agendar a visita técnica. Se for urgente, chame no <a href="{WA}" target="_blank" rel="noopener">WhatsApp</a> ou ligue {TEL}.</p><div class="acoes"><a class="btn" href="index.html">Voltar ao início</a><a class="btn-linha" href="servicos/index.html">Ver os serviços</a></div></div></section>''')
pagina('privacidade.html', 'Política de privacidade: Verde Brasilis', 'Como a Verde Brasilis trata os dados enviados pelo site.', '', lambda pre: f'''
<section class="sec"><div class="w estreita texto"><h1>Política de privacidade</h1>
<p>Esta política explica como a Verde Brasilis Engenharia e Agronomia Ltda. (CNPJ {CNPJ}) trata os dados enviados por este site, conforme a Lei Geral de Proteção de Dados (Lei 13.709/2018).</p>
<h2>Dados que coletamos</h2><p>Nome, cargo, empresa, e-mail, telefone, município e a mensagem enviada pelo formulário. Também usamos o Google Analytics, pelo Google Tag Manager, para medir as visitas de forma agregada.</p>
<h2>Para que usamos</h2><p>Só para responder ao seu pedido, agendar a visita técnica e enviar a proposta. Não vendemos nem cedemos seus dados.</p>
<h2>Seus direitos</h2><p>Você pode pedir acesso, correção ou exclusão dos seus dados pelo e-mail <a href="mailto:{EMAIL}">{EMAIL}</a>.</p></div></section>''')
pagina('404.html', 'Página não encontrada: Verde Brasilis', 'Página não encontrada.', '', lambda pre: f'''
<section class="sec"><div class="w estreita"><h1>Página não encontrada.</h1><p class="lead">O endereço mudou ou não existe mais. O site da Verde Brasilis foi renovado.</p><div class="acoes"><a class="btn" href="/">Ir para o início</a><a class="btn-linha" href="/servicos">Ver os serviços</a></div></div></section>''')

# ---------------- vercel.json, sitemap, robots
urls = ['', 'servicos', *[f'servicos/{s["slug"]}' for s in SERVICOS], 'como-trabalhamos', 'setores', 'trabalhos', 'sobre', 'documentacao', 'codigo-de-etica', 'contato', 'privacidade']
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
