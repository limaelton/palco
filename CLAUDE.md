# Palco

App de cifras e setlists para tocar ao vivo, usado num iPad de 5ª geração (iPadOS 16.7) ligado por USB a um Roland Fantom 07. O usuário escreve em português; interface, commits e respostas em português. O repositório é público: não coloque dados pessoais aqui.

## Arquivos
- `index.html`: o app inteiro (CSS e JavaScript ES5 inline, sem dependências nem etapa de build). Não carregar nada da internet, porque no show não há conexão. A única exceção é importar cifra de site.
- `sw.js`: guarda o app para abrir offline. `manifest.json` e `icon-*.png`: instalação na tela de início.
- `testes/palco.test.js`: testes no Chromium com um teclado MIDI simulado.
- `ios/` e `.github/workflows/ipad.yml`: aplicativo nativo de iPad. Estão no PR 4 até ele ser incorporado à `main`.

## Testar
`node --test testes/palco.test.js` (precisa do pacote `playwright` com Chromium; se ele for global, use `NODE_PATH=$(npm root -g)`).
O teste não substitui o iPad com o Fantom: Safari, Web MIDI Browser e o teclado só dá para conferir no aparelho.

## Publicar
- `main` é publicada sozinha pelo GitHub Pages em https://limaelton.github.io/palco/. Trabalhe em outro branch, abra PR e só faça merge com o OK do usuário.
- A cada mudança, suba juntos o número em `CACHE` (`sw.js`) e em "Palco versão N" (fim da aba Ajustes, em `index.html`). Sem isso não dá para saber qual versão está no aparelho.

## Troca de cena: funciona no teclado real, não alterar sem pedido
- `refreshStage()` chama `sendScene()` só quando a música muda (`midi.lastId`). Mudar tom, fonte ou velocidade e girar o iPad não podem reenviar a cena.
- A mensagem é CC0=85, CC32=banco (A=0 a D=3), Program Change, nessa ordem, no canal dos Ajustes (padrão 16). Cenas de A001 a D128.
- No Web MIDI Browser o `id` da porta é número, por isso `midiPick()` compara com `String(x.id)`. Sem isso a cena vai para "Session 1" (rede) em vez de "MIDI IN1" (o Fantom).
- O pad é gravado na cena do próprio Fantom, não pelo Palco (decisão do usuário).

## Dados salvos: não quebrar
- `localStorage`, só no aparelho: `palco.v1` (músicas e setlists) e `palco.prefs.v1` (ajustes). Não renomear as chaves nem gravar por outro caminho: o aplicativo de iPad copia o que passa por `localStorage.setItem`.
- Campos novos precisam ser opcionais, para dados e backups antigos continuarem abrindo. Exemplo: `song.speed` ausente usa `prefs.speed`.
- Cada navegador e o aplicativo têm dados separados. As músicas passam de um para outro pelo backup dos Ajustes.

## Tela Palco
- A linha do topo (título, tom, BPM, posição) fica sempre visível. A barra de botões (`#stbar`) é sobreposta embaixo, some sozinha e volta com um toque, sem mudar o tamanho da cifra.
- Metrônomo: animação CSS só de opacidade, para ser leve no iPad antigo.
- Duas colunas (`cols`): só com o iPad deitado. A cifra vira colunas da altura da tela e a rolagem automática passa uma coluna por vez. `wrapPair()` quebra acordes e letra no mesmo ponto.

## Aplicativo de iPad
- Leva o `index.html` da raiz dentro dele; mudança no site só chega ao iPad com um novo aplicativo. O MIDI passa por `window.PalcoNativo`.
- Não mudar o Bundle ID `io.github.limaelton.palco`, senão as músicas não passam para a atualização.

## Pendente
- Juntar o PR 4 (aplicativo) com a versão 9; os dois mexem no número da versão.
- Gerar o aplicativo e escolher como instalar: Apple ID grátis (expira em 7 dias) ou conta paga de desenvolvedor.
- Conferir no iPad: a versão 9 com o Fantom, e se o Web MIDI Browser abre o Palco em modo avião.
