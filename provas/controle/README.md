# Prova de controle

App de medição da [issue 24](https://github.com/victorbjuliani/m3gan-os/issues/24): lê a janela de um app, planeja um comando e mostra onde a assistente clicaria. Ele não clica, não digita e não abre nada.

- `Sources/Leitura`: os tipos da leitura.
- `Sources/Percurso`: percorre a janela na ordem da tela, dá a cada campo o rótulo dele e faz as contagens. Não usa framework da Apple.
- `Sources/LeituraNoMac`: lê a janela da frente de um app pela API de Acessibilidade.
- `Sources/ContarJanela`: o programa que lê uma janela e grava só números.
- `Simulacao/`: um pacote à parte, com a simulação do plano. Ela mostra o que seria feito, e quem faz os passos é a pessoa.

Em `Simulacao/`, `SimulacaoNoMac` liga a leitura ao simulador: escuta o Esc, lê o teclado em uso e diz que app o macOS abriria. `JanelaDaSimulacao` é o app: mostra os passos já feitos, o próximo e o que ela perguntaria. Antes do primeiro envio de cada app, ela para e mostra o que sai do Mac: o pedido, o app, a janela, os textos e os itens, com a marca "oculto" no lugar do que a máscara escondeu. Nada vai ao modelo sem o sim. O sim vale para as janelas daquele app até fechar a simulação, e a leitura que vai é conferida com a que a pessoa viu. O relatório mostra quantas vezes a janela de cada app foi ao Claude, e o arquivo salvo não traz o nome dos apps.

O uso com um app de verdade ainda não está liberado. Antes, entram a [#299](https://github.com/victorbjuliani/m3gan-os/issues/299), a [#301](https://github.com/victorbjuliani/m3gan-os/issues/301), a [#317](https://github.com/victorbjuliani/m3gan-os/issues/317), a [#332](https://github.com/victorbjuliani/m3gan-os/issues/332) e a [#336](https://github.com/victorbjuliani/m3gan-os/issues/336), e o dono do repositório dá um ok próprio, registrado na [#17](https://github.com/victorbjuliani/m3gan-os/issues/17).

O conteúdo de um campo de senha não tem lugar nesses tipos: o item diz só que o campo existe e onde está.

## Contar uma janela no Mac

O programa lê a janela da frente de um app e grava só números. Não usa a internet, não clica e não digita. Precisa de um Mac com macOS 26 e das ferramentas de linha de comando da Apple (`xcode-select --install`).

1. No Terminal, baixe o repositório e entre nele. A primeira compilação leva alguns minutos.

   ```sh
   git clone https://github.com/victorbjuliani/m3gan-os.git
   cd m3gan-os
   swift build --package-path provas/controle -c release --product ContarJanela
   ```

2. Abra o app que vai ser contado e deixe a janela dele aberta. Diga o nome que aparece no Dock, com aspas:

   ```sh
   provas/controle/.build/release/ContarJanela "Microsoft Outlook"
   ```

   Se ele disser que o app não está aberto, use a identidade no lugar do nome, copiada como este comando mostra, porque as maiúsculas contam: `osascript -e 'id of app "Microsoft Outlook"'`.

3. Na primeira vez, ele pede a permissão de Acessibilidade para o Terminal, em Ajustes do Sistema, Privacidade e Segurança, Acessibilidade. Se o Terminal não estiver na lista, use o botão "+" e escolha-o na pasta Utilitários. Depois, rode de novo.
4. Cada contagem leva uns 5 segundos e termina com o nome do arquivo, como `contagem-1.json`. Anote de qual app ele é: o arquivo não diz, de propósito.

Os arquivos ficam em `~/Library/Application Support/M3gan OS Contagem`. Neles não há texto, título, nome do app nem captura, e nada sai do Mac.

| Campo | O que quer dizer |
| --- | --- |
| `itensPorPapel` | Quantos botões, campos, links, textos e outros itens a janela tem |
| `camposSemRotulo`, `itensSemNome` | Itens que só a posição identifica |
| `itensDeNomeRepetido` | Itens com o mesmo tipo e o mesmo nome de outro |
| `controlesAlemDoCorte` | Quantos ficariam fora de uma lista de 150 |
| `itensForaDosMonitores`, `monitores` | Itens que não aparecem em nenhum monitor, e quantos monitores há |
| `segundos`, `picoDeMemoriaMB` | O tempo de dez leituras seguidas e a memória usada |
| `parada` | Só aparece se a leitura parou antes do fim: por `tempo`, 3 segundos, ou por quantidade de `itens` ou `nos` |
| `semResposta` | Pedaços da janela que o app não respondeu a tempo |
| `parouDeMudar` | `false` se a janela ainda mudava depois de 15 segundos |
| `ajuste` | `semResposta` quer dizer que o ajuste de acessibilidade não foi confirmado, e a contagem pode sair quase vazia |

Ctrl+C para na hora e não grava. Apps feitos com Electron só mostram a janela com um ajuste de acessibilidade. O programa o liga, anota em `ajustes.json` e o desfaz ao sair. Se ele cair, a próxima vez que rodar desfaz. O Chrome e os apps feitos com Electron também ligam um modo básico de acessibilidade quando alguém pergunta o que é a janela, e ficam assim até ser fechados.

### Roteiro de uma sessão

Para contar de 10 a 12 apps, separe uns 40 minutos. O tempo por app é estimativa: só foi medido com a janela de teste.

| Parte | O que fazer | Tempo |
| --- | --- | --- |
| Preparar | Compilar, dar a permissão de Acessibilidade e fazer uma contagem de teste | 5 min, uma vez só |
| Contar | Para cada app: abrir a janela que você mais usa nele, rodar a contagem e anotar o número do arquivo ao lado do nome do app | 2 min por app |
| Repetir | Rodar de novo o app que disser que a contagem pode estar incompleta. Se repetir, anote e siga | 1 min cada |
| Encerrar | Conferir que `ajustes.json` não está na pasta e desligar a permissão | 5 min |

Não é preciso fechar conversa nem documento: o programa não guarda texto. Durante a contagem, não mexa no app, para a janela não mudar no meio.

Para remover tudo, rode o programa mais uma vez e confira que `ajustes.json` não está na pasta:

```sh
ls ~/Library/"Application Support/M3gan OS Contagem"
```

Depois, apague a pasta e desligue a permissão do Terminal, que vale para tudo o que ele rodar.

## Testes

Na raiz do repositório, no Linux:

```sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/w -w /w/provas/controle swift:6.1-noble swift test
```

A simulação usa a parte comum, então o `ponte.sh` roda antes:

```sh
mac/ponte.sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/w -w /w/provas/controle/Simulacao swift:6.1-noble swift test
```

No Mac, `swift test --package-path provas/controle` roda também a leitura de uma janela de teste, e precisa da permissão de Acessibilidade. Os da simulação, depois dele:

```sh
mac/ponte.sh
swift build --package-path provas/controle --product JanelaDeTeste
swift test --package-path provas/controle/Simulacao --skip JanelaDaSimulacaoTests
swift test --package-path provas/controle/Simulacao --filter JanelaDaSimulacaoTests
```

**Estes mandam Esc e outras teclas para o app da frente.** Rode sem nada aberto que você não queira tocar, e não use o Mac até acabarem.

As janelas, os apps, os teclados e os monitores dos testes são inventados, e nenhum teste usa a rede. Os da janela rodam à parte, porque ocupam a linha principal, que os outros também esperam. Com `CAPTURAS=<pasta>` na frente do comando deles, a janela da simulação é salva em cada estado. A CI guarda essas imagens por sete dias.
