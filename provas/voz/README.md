# Prova de transcrição em português

App de medição para responder à [issue 12](https://github.com/victorbjuliani/m3gan-os/issues/12): o reconhecedor de fala do macOS 26 entende português do Brasil bem e rápido o bastante para a assistente?

A pessoa lê dez frases, uma por vez, segurando um botão. A transcrição roda no próprio Mac. O áudio passa pela memória e não é gravado, e o relatório leva só as frases do roteiro e os números.

## Rodar

Precisa de um Mac com chip Apple, macOS 26 e Xcode 26 ou mais novo.

```sh
./provas/voz/montar-app.sh
open provas/voz/.build/ProvaVoz.app
```

Na primeira vez, o macOS pede a permissão do microfone. Se o idioma não estiver instalado, o app oferece instalar. No fim, os botões salvam o relatório em JSON e em tabela.

## Como cada número é medido

| Número | Conta |
|---|---|
| Erro por palavra | Palavras trocadas, omitidas ou ditas a mais, divididas pelas palavras da frase. Maiúscula, pontuação e numeral por extenso de 0 a 100 não contam |
| Muda o comando | Sim quando o erro troca, tira ou acrescenta uma palavra que não é artigo nem preposição curta. "Abra" vale por "abre", e "pro" vale por "para o" |
| Até a primeira palavra | Do aperto do botão até a primeira palavra na tela, ainda provisória. Inclui o tempo que a pessoa leva para começar a falar |
| Até o texto final | De quando a pessoa solta o botão até o último trecho final. Inclui 0,1 segundo de escuta depois de soltar, para não cortar a última palavra |
| Pico de memória | Só do app. O reconhecimento pode rodar num serviço do macOS, que fica fora da conta |
| Tentativas | Quantas vezes a frase foi gravada, com ou sem resultado. Os números são da última que deu certo |

Frase que o reconhecedor não terminou, só com palavras provisórias, conta como falha e pede para repetir.

O app prefere o `SpeechTranscriber` e usa o `DictationTranscriber` quando o primeiro não funciona no Mac ou não aceita `pt-BR`. O relatório diz, em cada frase, qual foi usado.

## Testes

No Linux, na raiz do repositório:

```sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD/provas/voz":/w -w /w swift:6.1-noble swift test
```

A CI (`.github/workflows/prova-voz.yml`) repete os testes no Linux e no Mac, compila o app para arm64 e confere a arquitetura. Ela não transcreve nada.
