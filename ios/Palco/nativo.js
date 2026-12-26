/* Ponte entre o Palco e o aplicativo de iPad. Roda antes do código do index.html.
   O aplicativo acrescenta no começo deste arquivo: var palcoInicio = { dados: {...}, versao: '...' }; */
(function () {
  'use strict';
  function pedir(m) { return window.webkit.messageHandlers.palco.postMessage(m); }
  function avisar(t) { window.dispatchEvent(new CustomEvent('palco-aviso', { detail: t })); }

  /* ---------- Dados ----------
     O iPadOS pode limpar o localStorage. O arquivo do aplicativo é o que vale;
     o localStorage é recriado a partir dele em cada abertura. */
  var CHAVE = /^palco\./;
  var gravar = Storage.prototype.setItem;
  function guardar(k, v) {
    pedir({ tipo: 'guardar', chave: k, valor: v }).catch(function () { avisar('Não foi possível guardar. Faça um backup agora.'); });
  }
  var dados = palcoInicio.dados;
  Object.keys(dados).forEach(function (k) { gravar.call(localStorage, k, dados[k]); });
  for (var i = 0; i < localStorage.length; i++) {
    var c = localStorage.key(i);
    if (CHAVE.test(c) && !(c in dados)) guardar(c, localStorage.getItem(c));
  }
  Storage.prototype.setItem = function (k, v) {
    if (this === localStorage && CHAVE.test(k)) guardar(String(k), String(v));
    return gravar.call(this, k, v);
  };

  /* ---------- MIDI ---------- */
  var acesso = null;
  function Porta(p, tipo) {
    this.id = p.id; this.name = p.nome; this.manufacturer = p.fabricante; this.type = tipo;
    this.state = 'connected'; this.connection = 'open'; this.onmidimessage = null;
  }
  function Saida(p) { Porta.call(this, p, 'output'); }
  Saida.prototype.send = function (d) {
    pedir({ tipo: 'midi-enviar', porta: this.id, bytes: Array.prototype.slice.call(d) })
      .catch(function () { avisar('O teclado não recebeu a mensagem MIDI'); });
  };
  function atualizar(mapa, lista, criar) {
    var antes = new Map(mapa);
    mapa.clear();
    lista.forEach(function (p) {
      var velha = antes.get(p.id);
      mapa.set(p.id, velha && velha.name === p.nome ? velha : criar(p));
    });
  }
  function portas(l) {
    atualizar(acesso.outputs, l.saidas, function (p) { return new Saida(p); });
    atualizar(acesso.inputs, l.entradas, function (p) { return new Porta(p, 'input'); });
  }
  function tamanho(status) {
    if (status >= 0xF0) return status === 0xF1 || status === 0xF3 ? 2 : status === 0xF2 ? 3 : 1;
    var t = status & 0xF0;
    return t === 0xC0 || t === 0xD0 ? 2 : 3;
  }
  /* Um pacote pode trazer várias mensagens. SysEx é descartado, como em requestMIDIAccess sem sysex. */
  function separar(b) {
    var r = [], i = 0;
    while (i < b.length) {
      if (b[i] < 0x80 || b[i] === 0xF0 || b[i] === 0xF7) { i++; continue; }
      var n = tamanho(b[i]);
      if (i + n <= b.length) r.push(b.slice(i, i + n));
      i += n;
    }
    return r;
  }
  function pedirMIDI() {
    return pedir({ tipo: 'midi-abrir' }).then(function (l) {
      if (!acesso) acesso = { inputs: new Map(), outputs: new Map(), sysexEnabled: false, onstatechange: null };
      portas(l);
      return acesso;
    });
  }
  Object.defineProperty(navigator, 'requestMIDIAccess', { value: pedirMIDI, configurable: true });

  /* ---------- Tela acesa e área de transferência ---------- */
  Object.defineProperty(navigator, 'wakeLock', { configurable: true, value: {
    request: function () {
      return pedir({ tipo: 'tela-acesa', valor: true }).then(function () {
        return { release: function () { return pedir({ tipo: 'tela-acesa', valor: false }); } };
      });
    }
  } });
  Object.defineProperty(navigator, 'clipboard', { configurable: true, value: {
    writeText: function (t) { return pedir({ tipo: 'copiar', texto: String(t) }); }
  } });

  window.PalcoNativo = {
    versao: palcoInicio.versao,
    salvar: function (nome, texto) {
      pedir({ tipo: 'salvar', nome: nome, texto: texto }).catch(function () { avisar('Não foi possível gerar o arquivo. Use Copiar backup.'); });
    },
    /* Chamadas pelo aplicativo */
    portasMudaram: function (l) {
      if (!acesso) return;
      portas(l);
      if (acesso.onstatechange) acesso.onstatechange({});
    },
    midiRecebido: function (id, bytes) {
      var p = acesso && acesso.inputs.get(id);
      if (p) separar(bytes).forEach(function (m) { if (p.onmidimessage) p.onmidimessage({ data: m }); });
    }
  };
})();
