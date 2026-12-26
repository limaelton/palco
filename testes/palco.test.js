/* Testes do Palco no navegador, com um teclado MIDI simulado.
   Rodar: node --test testes/palco.test.js   (precisa do pacote playwright com Chromium) */
const test = require('node:test');
const assert = require('node:assert');
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const RAIZ = path.join(__dirname, '..');
const TIPOS = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.png': 'image/png' };
const LONGA = Array.from({ length: 12 }, (_, i) =>
  `{comment: Parte ${i + 1}}\nAm                F                 C              G7\nEsta é a linha de letra bem comprida número ${i + 1} da música`).join('\n\n');
const DADOS = {
  seeded: true,
  songs: [
    { id: 'a', title: 'Primeira', artist: 'X', key: 'Am', bpm: 120, dur: 200, notes: '', chart: LONGA, shift: 0, scene: 'A011' },
    { id: 'b', title: 'Segunda', artist: '', key: 'C', bpm: 0, dur: 0, notes: 'nota', chart: '[C]Curta [G]mesmo', shift: 2, scene: 'B002' },
    { id: 'c', title: 'Terceira', artist: '', key: 'G', bpm: 90, dur: 0, notes: '', chart: 'G | D | Em | C', shift: 0, scene: 'D128' }
  ],
  sets: [{ id: 's', name: 'Show', info: '', items: [
    { type: 'song', songId: 'a' }, { type: 'break', label: 'Intervalo' }, { type: 'song', songId: 'b' }, { type: 'song', songId: 'c' }] }]
};
const CENA = { A011: [[191, 0, 85], [191, 32, 0], [207, 10]], B002: [[191, 0, 85], [191, 32, 1], [207, 1]], D128: [[191, 0, 85], [191, 32, 3], [207, 127]] };

let navegador, servidor, url;
test.before(async () => {
  servidor = http.createServer((q, r) => {
    const f = path.join(RAIZ, q.url === '/' ? 'index.html' : decodeURIComponent(q.url.split('?')[0]));
    if (!fs.existsSync(f)) { r.writeHead(404); r.end(); return; }
    r.writeHead(200, { 'Content-Type': TIPOS[path.extname(f)] || 'text/plain' }); r.end(fs.readFileSync(f));
  });
  await new Promise(ok => servidor.listen(0, ok));
  url = `http://localhost:${servidor.address().port}/`;
  navegador = await chromium.launch();
});
test.after(async () => { await navegador.close(); servidor.close(); });

async function abrir(viewport, prefs) {
  const ctx = await navegador.newContext({ viewport: viewport || { width: 1024, height: 768 }, hasTouch: true });
  await ctx.addInitScript(([d, p]) => {
    if (!localStorage.getItem('palco.v1')) {
      localStorage.setItem('palco.v1', JSON.stringify(d));
      localStorage.setItem('palco.prefs.v1', JSON.stringify(Object.assign({ fs: 26, speed: 3, midiOn: true, midiOut: '2', midiCh: 16 }, p)));
    }
    window.enviados = [];
    const porta = (id, name) => ({ id, name, state: 'connected', send: m => window.enviados.push([name, ...m]) });
    navigator.requestMIDIAccess = () => Promise.resolve({ inputs: new Map(), outputs: new Map([[1, porta(1, 'Session 1')], [2, porta(2, 'MIDI IN1')]]) });
  }, [DADOS, prefs || {}]);
  const pg = await ctx.newPage();
  pg.erros = [];
  pg.on('pageerror', e => pg.erros.push(String(e)));
  await pg.goto(url);
  return pg;
}
async function tocar(pg) {
  await pg.click('[data-a=tab][data-id=sets]');
  await pg.click('[data-a=open-set]');
  await pg.click('[data-a=play-set]');
}
const enviados = pg => pg.evaluate(() => window.enviados.splice(0));
const cena = c => CENA[c].map(m => ['MIDI IN1', ...m]);
const salvo = pg => pg.evaluate(() => JSON.parse(localStorage.getItem('palco.v1')));
const oculta = pg => pg.evaluate(() => document.querySelector('#stbar').classList.contains('off'));

test('troca de cena: uma vez por música, por todos os caminhos', async () => {
  const pg = await abrir();
  await tocar(pg);
  assert.deepEqual(await enviados(pg), cena('A011'));
  await pg.click('#stbar [data-a=sp][data-i="1"]');
  await pg.click('#stbar [data-a=metro]');
  await pg.click('#stbar [data-a=cols]');
  await pg.setViewportSize({ width: 768, height: 1024 });
  await pg.waitForTimeout(250);
  assert.deepEqual(await enviados(pg), [], 'ajustes e girar o iPad não reenviam a cena');
  await pg.click('#stbar [data-a=nav][data-i="1"]');
  assert.deepEqual(await enviados(pg), cena('B002'));
  await pg.click('#sttxt [data-a=list]');
  await pg.click('.stlist [data-a=jump][data-i="2"]');
  assert.deepEqual(await enviados(pg), cena('D128'));
  await pg.keyboard.press('ArrowLeft');
  assert.deepEqual(await enviados(pg), cena('B002'));
  await pg.click('#stbody');
  await pg.click('#stbar [data-a=scene-send]');
  assert.deepEqual(await enviados(pg), cena('B002'));
  assert.deepEqual(pg.erros, []);
});

test('barra some sozinha, volta com um toque e não para a rolagem', async () => {
  const pg = await abrir({ width: 768, height: 1024 });
  await tocar(pg);
  assert.equal(await oculta(pg), false);
  await pg.click('#stbar [data-a=scroll]');
  await pg.waitForTimeout(3000);
  assert.equal(await oculta(pg), true);
  await pg.tap('#stbody');
  assert.equal(await oculta(pg), false);
  const y = await pg.evaluate(() => document.querySelector('#stbody').scrollTop);
  await pg.waitForTimeout(700);
  assert.ok(await pg.evaluate(() => document.querySelector('#stbody').scrollTop) > y, 'continua rolando');
  await pg.tap('#stbody');
  assert.equal(await oculta(pg), true);
});

test('velocidade fica guardada em cada música', async () => {
  const pg = await abrir();
  await tocar(pg);
  for (let i = 0; i < 3; i++) await pg.click('#stbar [data-a=sp][data-i="1"]');
  await pg.click('#stbar [data-a=nav][data-i="1"]');
  assert.match(await pg.textContent('#stbar'), /Rolagem 3/);
  await pg.click('#stbar [data-a=sp][data-i="-1"]');
  await pg.reload();
  const d = await salvo(pg);
  assert.deepEqual(d.songs.map(s => s.speed), [6, 2, undefined]);
  d.songs.forEach(s => delete s.speed);
  assert.deepEqual(d, DADOS, 'o resto dos dados não muda');
});

test('metrônomo segue o BPM', async () => {
  const pg = await abrir();
  await tocar(pg);
  const dur = () => pg.evaluate(() => { const c = getComputedStyle(document.querySelector('.beat')); return c.display === 'none' ? null : c.animationDuration; });
  assert.equal(await dur(), '0.5s');
  await pg.keyboard.press('ArrowRight');
  assert.equal(await dur(), null, 'sem BPM não pisca');
  await pg.keyboard.press('ArrowRight');
  assert.match(await dur(), /^0\.66/);
});

test('duas colunas: nada cortado, vira a tela e volta a uma coluna em pé', async () => {
  const pg = await abrir();
  await tocar(pg);
  assert.match(await pg.textContent('#stcols'), /Colunas 1–2 de/);
  const cortadas = () => pg.evaluate(() => [...document.querySelectorAll('#stchart .ln.mono')].filter(l => l.scrollWidth > l.clientWidth + 1).length);
  assert.equal(await cortadas(), 0);
  const letra = await pg.evaluate(() => [...document.querySelectorAll('#stchart .ln:not(.chl)')].map(l => l.textContent).join(' ').replace(/\s+/g, ' '));
  assert.ok(letra.includes('Esta é a linha de letra bem comprida número 12 da música'));
  let telas = 1;
  while (telas < 20) {
    await pg.keyboard.press('PageDown');
    if (!(await pg.textContent('#sttxt')).includes('Primeira')) break;
    telas++;
    await pg.waitForTimeout(300);
    const fim = await pg.evaluate(() => { const r = document.querySelector('.nextup').getBoundingClientRect(); return r.right <= innerWidth && r.left >= 0 && r.bottom <= innerHeight; });
    const [, ate, total] = (await pg.textContent('#stcols')).match(/–(\d+) de (\d+)/);
    assert.equal(fim, ate === total, 'o fim da música aparece só na última tela');
  }
  assert.ok(telas > 1 && telas < 20);
  await pg.setViewportSize({ width: 768, height: 1024 });
  await pg.waitForTimeout(250);
  assert.equal(await pg.evaluate(() => getComputedStyle(document.querySelector('#stchart')).columnCount), 'auto');
});

test('abre sem internet com as músicas e troca a cena', async () => {
  const pg = await abrir();
  await pg.evaluate(() => navigator.serviceWorker.ready);
  await pg.reload();
  await pg.close({ runBeforeUnload: false });
  const ctx = navegador.contexts().at(-1);
  await ctx.setOffline(true);
  const p2 = await ctx.newPage();
  await p2.goto(url);
  assert.equal(await p2.evaluate(() => fetch('/nao-existe').then(r => r.status, () => 'sem rede')), 'sem rede');
  await tocar(p2);
  assert.match(await p2.textContent('#sttxt'), /Primeira/);
  assert.deepEqual(await enviados(p2), cena('A011'));
});
