/* Formulário de orçamento dos sites do Grupo BVEK.
   Envia para a função "site-orcamento" do Supabase, que grava o pedido no CRM
   e manda o e-mail para o comercial da marca. Se a função não responder,
   abre o e-mail do visitante já preenchido (plano B), para nenhum pedido se perder. */
(function () {
  var ENDPOINT = 'https://smusenaszgkqkjjwblyi.supabase.co/functions/v1/site-orcamento';
  var EMAIL_OK = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

  function utm() {
    var p = new URLSearchParams(location.search), o = {};
    ['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content', 'gclid'].forEach(function (k) {
      var v = p.get(k) || sessionStorageGet(k);
      if (v) { o[k] = v; sessionStorageSet(k, v); }
    });
    return o;
  }
  function sessionStorageGet(k) { try { return sessionStorage.getItem('bvek_' + k); } catch (e) { return null; } }
  function sessionStorageSet(k, v) { try { sessionStorage.setItem('bvek_' + k, v); } catch (e) {} }
  utm(); // guarda a origem do anúncio já na primeira página visitada

  document.querySelectorAll('form[data-orcamento]').forEach(function (f) {
    var sel = f.querySelector('select[name=servico]');
    var q = new URLSearchParams(location.search).get('servico');
    if (sel && q) {
      var o = [].find.call(sel.options, function (x) { return x.value.indexOf(q) === 0; });
      if (o) o.selected = true;
    }

    // campo escondido contra robôs: pessoas não preenchem
    if (!f.querySelector('[name=site_url]')) {
      var h = document.createElement('input');
      h.type = 'text'; h.name = 'site_url'; h.tabIndex = -1; h.autocomplete = 'off';
      h.setAttribute('aria-hidden', 'true');
      h.style.cssText = 'position:absolute;left:-5000px;width:1px;height:1px;opacity:0';
      f.appendChild(h);
    }

    f.addEventListener('submit', function (e) {
      e.preventDefault();
      var falta = [].filter.call(f.querySelectorAll('[required]'), function (i) { return !i.value.trim(); });
      var em = f.querySelector('[name=email]');
      if (em && em.value && !EMAIL_OK.test(em.value.trim())) falta.push(em);
      f.querySelectorAll('input,textarea,select').forEach(function (i) { i.style.outline = ''; });
      if (falta.length) {
        falta.forEach(function (i) { i.style.outline = '3px solid #FFB020'; });
        falta[0].focus();
        return;
      }
      if (f.site_url && f.site_url.value) return; // robô

      var campos = {};
      [].forEach.call(f.elements, function (i) {
        if (!i.name || i.name === 'site_url' || i.type === 'submit') return;
        campos[i.name] = (i.value || '').trim();
      });
      var btn = f.querySelector('[type=submit]'), txt = btn ? btn.textContent : '';
      if (btn) { btn.disabled = true; btn.textContent = 'Enviando…'; }

      var ok = f.getAttribute('data-ok') || 'obrigado.html';
      var marca = f.getAttribute('data-marca') || '';
      function conversao() {
        window.dataLayer = window.dataLayer || [];
        window.dataLayer.push({ event: 'orcamento_enviado', marca: marca, servico: campos.servico || '' });
      }

      fetch(ENDPOINT, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ marca: marca, campos: campos, pagina: location.pathname, origem: document.referrer || '', utm: utm() })
      }).then(function (r) {
        return r.json().catch(function () { return {}; }).then(function (d) {
          if (!r.ok || !d.ok) throw new Error(d.erro || 'falha');
          conversao();
          location.href = ok;
        });
      }).catch(function () {
        if (btn) { btn.disabled = false; btn.textContent = txt; }
        conversao();
        var t = Object.keys(campos).map(function (k) { return k + ': ' + campos[k]; }).join('\n');
        location.href = 'mailto:' + f.getAttribute('data-to') + '?subject=' +
          encodeURIComponent('Pedido de orçamento pelo site — ' + (campos.empresa || '')) + '&body=' + encodeURIComponent(t);
        setTimeout(function () { location.href = ok; }, 900);
      });
    });
  });
})();
