# Prova de voz em português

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

## Interrupção por voz

A aba Interrupção responde à [issue 13](https://github.com/victorbjuliani/m3gan-os/issues/13): dá para interromper a assistente por voz enquanto ela fala pelo alto-falante do Mac? A voz é a do macOS em português e serve só para medir.

Cada rodada tem dez falas de 20 segundos, com o microfone aberto o tempo todo e o cancelamento de eco do macOS ligado. Antes de começar, escolha na tela se o som sai pelo alto-falante ou pelo fone, e deixe o volume que você usa no dia a dia. Para a medição completa, faça as duas rodadas com cada saída, cerca de 15 minutos no total.

- **Medir a ordem:** em cada fala, num momento sorteado entre 3 e 15 segundos, a tela pede para dizer "para".
- **Medir em silêncio:** ninguém fala. Toda parada é a voz ouvindo a si mesma. O texto falado tem "para", "chega" e "cancela" em frases comuns, de propósito.

Esc duas vezes, em até meio segundo, interrompe a fala em qualquer momento e descarta a rodada. A janela precisa estar na frente. Trocar o microfone ou a saída de som no meio também descarta a rodada.

| Número | Conta |
|---|---|
| Ordens ouvidas | Falas que pararam depois do aviso, sobre as falas em que o aviso apareceu |
| Parou sozinha | Falas que pararam sem aviso na tela, sobre o total |
| Tempo até parar | Do aviso na tela até o app calar a voz. Inclui o tempo que a pessoa leva para começar a falar |

As ordens aceitas são "para", "pare", "parar", "chega" e "cancela". A fala para quando a frase ouvida tem só palavras dessa lista. "Vai para o slide catorze" não interrompe. Uma frase nova começa quando o texto ouvido passa mais de 1 segundo sem mudar. Se o macOS corrige as palavras anteriores logo antes da ordem, ela conta como parte da frase e não interrompe.

A decisão sai com o texto provisório, para não atrasar a parada, e isso tem um custo. "Para" como preposição também interrompe quando é a primeira palavra da frase e o macOS a entrega antes das outras, ou quando vem depois de uma hesitação de mais de 1 segundo ("vai", pausa, "para o slide"). Se o macOS corrigir o texto muito depois da ordem, a fala seguinte pode contar como "parou sozinha".

Se a ordem não for ouvida, a linha "Ouvi:" mostra o que o reconhecedor entendeu. Esse texto não vai para o relatório.

## Testes

No Linux, na raiz do repositório:

```sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD/provas/voz":/w -w /w swift:6.1-noble swift test
```

A CI (`.github/workflows/prova-voz.yml`) repete os testes no Linux e no Mac, compila o app para arm64 e confere a arquitetura. Ela não transcreve nada.
