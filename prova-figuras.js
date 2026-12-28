/* =====================================================================
   Grupo BVEK — FIGURAS DAS PROVAS TEÓRICAS (v144)
   Usado pela página do candidato (prova.html) e pelo CRM (index.html).
   Só os desenhos: as questões ficam no banco (provas_modelos) e o
   gabarito nunca entra neste repositório, que é público.
   ===================================================================== */
(function (raiz) {
  const S = (vb, corpo) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${vb}" role="img" aria-label="Figura da questão" font-family="Arial,sans-serif" fill="none" stroke-linejoin="round" stroke-linecap="round">${corpo}</svg>`;
  const ACO = 'fill="#b4bcc3" stroke="#3d4850" stroke-width="2"', MAD = 'fill="#b98a4e" stroke="#5f4423" stroke-width="2"', ESC = 'stroke="#3d4850" stroke-width="6"';
  const T = 'fill="#1f2a33" font-size="14" text-anchor="middle"', LIN = 'stroke="#1f2a33" stroke-width="1.5"';
  const tijolos = (x, y, w, h, a, l) => {
    let s = `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="#f1e6da" stroke="#8c6f56" stroke-width="1.5"/>`, p = '';
    for (let i = 0; i * a < h; i++) {
      if (i) p += `M${x} ${y + i * a}H${x + w}`;
      for (let v = x + (i % 2 ? l / 2 : l); v < x + w; v += l) p += `M${v} ${y + i * a}V${Math.min(y + h, y + (i + 1) * a)}`;
    }
    return s + `<path d="${p}" stroke="#c3a78e" stroke-width="1"/>`;
  };
  const seta = (x1, y1, x2, y2) => `<path d="M${x1} ${y1}L${x2} ${y2}" ${LIN}/>` + (y1 === y2
    ? `<path d="M${x1} ${y1 - 6}V${y1 + 6}M${x2} ${y2 - 6}V${y2 + 6}" ${LIN}/>` : `<path d="M${x1 - 6} ${y1}H${x1 + 6}M${x2 - 6} ${y2}H${x2 + 6}" ${LIN}/>`);
  raiz.BVEK_PROVA_FIGURAS = {
    f01: S('260 120', `<path d="M12 92L118 34L150 58L146 104Z" ${ACO}/><path d="M126 62V38L160 26" ${ESC}/><rect x="158" y="14" width="84" height="24" rx="11" ${MAD}/>`),
    f02: S('260 170', `<path d="M130 4V58" stroke="#3d4850" stroke-width="2.5"/><rect x="98" y="20" width="64" height="16" rx="3" ${MAD}/><rect x="120" y="58" width="20" height="14" fill="#3d4850"/><path d="M106 72H154V112L130 160L106 112Z" ${ACO}/><path d="M106 112H154" stroke="#3d4850" stroke-width="1.5"/>`),
    f03: S('260 120', `<path d="M14 98L70 58H246L190 98Z" ${ACO}/><path d="M14 98V103H190V98M190 103L246 63V58" stroke="#3d4850" stroke-width="2"/><path d="M98 78L104 44M168 78L174 44" ${ESC}/><rect x="86" y="24" width="106" height="22" rx="10" ${MAD}/>`),
    f04: S('280 80', `<rect x="8" y="20" width="264" height="42" rx="3" fill="#e2b23c" stroke="#6b5312" stroke-width="2"/><rect x="112" y="29" width="56" height="20" rx="8" fill="#a8e08a" stroke="#3d4850" stroke-width="2"/><path d="M130 29V49M150 29V49" stroke="#3d4850" stroke-width="1.5"/><ellipse cx="140" cy="37" rx="8" ry="5" fill="#fff" stroke="#3d4850"/><circle cx="42" cy="41" r="12" fill="#a8e08a" stroke="#3d4850" stroke-width="2"/><path d="M38 30V52M46 30V52" stroke="#3d4850" stroke-width="1.5"/><circle cx="238" cy="41" r="12" fill="#a8e08a" stroke="#3d4850" stroke-width="2"/><path d="M229 34L247 48" stroke="#3d4850" stroke-width="1.5"/>`),
    f05: S('260 150', `<path d="M66 112H236V136H66Z" ${ACO}/><path d="${Array.from({ length: 16 }, (_, i) => `M${76 + i * 10} 112V${i % 5 ? 118 : 123}`).join('')}" stroke="#3d4850" stroke-width="1.3"/><rect x="40" y="12" width="28" height="124" rx="2" ${MAD}/>`),
    f06: S('300 200', `<path d="M50 20V165H245Z" fill="#eef3f7" stroke="#1f2a33" stroke-width="2.5"/><path d="M50 147H68V165" ${LIN}/><text x="26" y="98" ${T}>3 m</text><text x="147" y="188" ${T}>4 m</text><text x="170" y="82" ${T} font-weight="700" transform="rotate(36 170 82)">? m</text>`),
    f07: S('300 190', tijolos(6, 6, 288, 178, 18, 40) + `<rect x="88" y="52" width="124" height="86" fill="#a9cfe0" stroke="#3d4850" stroke-width="2"/><path d="M150 52V138M88 95H212" stroke="#3d4850" stroke-width="2"/><rect x="58" y="34" width="184" height="18" fill="#8fa0b6" stroke="#3d4850" stroke-width="1.5"/><rect x="58" y="138" width="184" height="18" fill="#8fa0b6" stroke="#3d4850" stroke-width="1.5"/><text x="150" y="48" ${T} font-size="12" font-weight="700">VERGA</text><text x="150" y="152" ${T} font-size="12" font-weight="700">CONTRAVERGA</text>`),
    f08: S('360 150', `<path d="M30 34L300 78V104H30Z" fill="#e4e9ee" stroke="#1f2a33" stroke-width="2"/><path d="M30 34H300V78" stroke="#1f2a33" stroke-width="1.5" stroke-dasharray="6 5"/><rect x="282" y="78" width="18" height="10" fill="#51617a"/><text x="262" y="96" ${T} font-size="12">Ralo</text><path d="M96 38L196 54M196 54L186 47M196 54L185 58" stroke="#1c6fae" stroke-width="2.5"/><text x="165" y="22" ${T}>Caimento de 1,5%</text><text x="322" y="62" ${T} font-size="18" font-weight="700">?</text>` + seta(30, 122, 300, 122) + `<text x="165" y="142" ${T}>4,00 m</text>`),
    f09: S('380 210', seta(20, 26, 320, 26) + `<text x="170" y="18" ${T}>8,00 m</text>` + tijolos(20, 40, 300, 112, 14, 30) + seta(340, 40, 340, 152) + `<text x="362" y="100" ${T} transform="rotate(-90 362 100)" dy="4">3,00 m</text><rect x="62" y="74" width="34" height="78" fill="#8fa0b6" stroke="#3d4850" stroke-width="1.5"/><rect x="200" y="68" width="56" height="44" fill="#a9cfe0" stroke="#3d4850" stroke-width="1.5"/><path d="M228 68V112M200 90H256" stroke="#3d4850"/><path d="M79 154V168M228 114V168" ${LIN} stroke-dasharray="3 3"/><text x="79" y="182" ${T} font-size="12" font-weight="700">Porta</text><text x="79" y="198" ${T} font-size="12">0,90 × 2,10 m</text><text x="228" y="182" ${T} font-size="12" font-weight="700">Janela</text><text x="228" y="198" ${T} font-size="12">1,50 × 1,20 m</text>`)
  };
})(typeof window !== 'undefined' ? window : globalThis);
