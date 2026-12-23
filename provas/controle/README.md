# Prova de controle

App de medição da [issue 24](https://github.com/victorbjuliani/m3gan-os/issues/24): lê a janela de um app, planeja um comando e mostra onde a assistente clicaria. Ele não clica, não digita e não abre nada.

- `Sources/Leitura`: os tipos da leitura.
- `Sources/Percurso`: percorre a janela na ordem da tela, dá a cada campo o rótulo dele e faz as contagens. Não usa framework da Apple.
- `Sources/LeituraNoMac`: lê a janela da frente de um app pela API de Acessibilidade.
- `Sources/ContarJanela`: o programa que lê uma janela e grava só números.

A simulação do plano é a [issue 102](https://github.com/victorbjuliani/m3gan-os/issues/102).

O conteúdo de um campo de senha não tem lugar nesses tipos: o item diz só que o campo existe e onde está.

## Contar uma janela no Mac

Num Mac com macOS 26 e as ferramentas de linha de comando da Apple, com o app aberto:

```sh
swift run --package-path provas/controle -c release ContarJanela com.apple.Safari
```

Na primeira vez, ele diz como dar a permissão de Acessibilidade ao Terminal. Ela vale para tudo o que o Terminal rodar, então desligue ao terminar.

O programa lê a janela da frente dez vezes, mostra as contagens e as grava em `~/Library/Application Support/M3gan OS Contagem`. São só números: não há texto, título, nome do app nem captura, e nada sai do Mac. Ctrl+C para na hora e não grava. Em apps feitos com Electron e em navegadores Chromium, ele liga um ajuste de acessibilidade para a janela poder ser lida e o desfaz ao sair. Se o programa cair, a próxima abertura desfaz.

Para remover tudo, apague essa pasta e desligue a permissão do Terminal.

## Testes

Na raiz do repositório, no Linux:

```sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/w -w /w/provas/controle swift:6.1-noble swift test
```

No Mac, `swift test --package-path provas/controle` roda também a leitura de uma janela de teste, e precisa da permissão de Acessibilidade. As janelas e os monitores dos testes são inventados.
