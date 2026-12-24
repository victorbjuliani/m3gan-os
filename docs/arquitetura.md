# Arquitetura e regras de funcionamento

Este desenho foi escolhido em 22 de dezembro de 2026 e orienta as próximas atividades. O app ainda não existe, e o andamento está na [issue 4](https://github.com/victorbjuliani/m3gan-os/issues/4).

O que o produto pretende ser está em [PRODUCT.md](../PRODUCT.md). As regras de segurança e de contribuição estão em [AGENTS.md](../AGENTS.md).

## Partes

| Parte | Feita em | Cuida de | Recebe | Entrega |
|---|---|---|---|---|
| Parte do Mac | Swift, SwiftUI e Metal | Janela, tela, cliques e voz | Da pessoa, a fala e as teclas. Da parte comum, o estado e a próxima ação | À parte comum, o pedido transcrito e o que está na tela. À pessoa, o visual e a voz |
| Parte comum | Rust | Estados, plano, risco, comandos, interações, gasto e ligação com os modelos | Da parte do Mac, o pedido e a tela. Do modelo, o plano ou a escolha | À parte do Mac, o estado e a próxima ação. Ao modelo, o que cada chamada precisa |
| Bibliotecas do Freefall | Swift e Rust | Ler e operar o Mac, regras de segurança e gramática de comandos | Chamadas das duas partes | Lista de botões e campos, imagem da tela, resultado de cada ação e avaliação das regras |
| Modelo de IA | Serviço na nuvem | Escrever o plano e escolher entre opções | O que está em [O que vai para a nuvem](#o-que-vai-para-a-nuvem) | O plano ou a opção escolhida |

## O que vai para a nuvem

O destino é o provedor de IA configurado para cada papel, pela conta da própria pessoa. Um comando simples não envia nada. Quando o comando precisa do modelo, podem sair do Mac:

- o pedido já transcrito e as instruções da assistente;
- a lista de botões, campos e textos da tela, que inclui conteúdo de e-mail, página ou documento aberto;
- a imagem da tela, quando a lista não basta;
- a tela depois da última ação, para conferir se a tarefa terminou;
- a chave de API, só para autenticar a chamada e nunca no texto enviado ao modelo.

O plano e a conferência do fim vão para o Claude. As escolhas rápidas podem ir para o Gemini, do Google, que recebe só o pedido e os textos da tela, sem imagem. Para isso, a chave precisa ser do nível pago. Nele, o Google [não usa os dados para melhorar os produtos dele](https://aistudio.google.com/docs/terms), mas [os guarda por 55 dias](https://aistudio.google.com/docs/usage-policies) para detectar abuso, e funcionários autorizados podem ler o que for sinalizado. Os dados podem passar por qualquer país em que o Google opera. No nível gratuito, o Google usa os dados nos produtos dele, e pessoas podem ler o conteúdo. Por isso, ele só serve para telas inventadas.

O áudio e o registro de interações não são enviados. Campo de senha e os gerenciadores de senhas conhecidos nunca são lidos. Numa janela que fala de senha, código de acesso ou chave de API, só vão o título e os nomes de botões, links, menus e campos. No Outlook e no Mail, isso vale para cada mensagem, se a leitura as separar. A regra e o que ela não alcança estão no [AGENTS.md](../AGENTS.md#segurança).

Dois envios dependem de decisão e estão em [Em aberto](#em-aberto): trechos do que ela aprendeu sobre a pessoa e o texto falado, se a voz de resposta vier da nuvem.

## Onde ficam os dados

| Dado | Lugar |
|---|---|
| Chave de API | Keychain do Mac. Em uso, só na memória do app |
| Interações | Banco SQLite na pasta de dados do M3gan OS, um por usuário do macOS |
| O que ela aprendeu sobre a pessoa | Só no Mac, em formato ainda por definir |
| Gasto do dia e do mês | Só no Mac |
| Áudio e imagem da tela | Não são guardados |

O registro de interações não guarda áudio, imagem, texto lido na tela, texto digitado pela assistente, senha nem chave. A [issue 14](https://github.com/victorbjuliani/m3gan-os/issues/14) traz os campos, o prazo e as formas de apagar.

## Decisões

### Base técnica

1. O app tem uma parte comum, em Rust, e uma parte de cada sistema, que no Mac é em Swift. Motivo: o Swift fala direto com o macOS, e o Rust é leve e também roda no Windows.
2. As duas partes rodam no mesmo processo, sem servidor local. Motivo: não há porta aberta nem cópia da tela de um programa para outro.
3. A base para enxergar e operar o Mac é o [Freefall](https://github.com/walidboulanouar/freefall), de licença MIT, no commit `67d375713405aab12cea4bc5eadab121d822af71`. Motivo: ele já separa essa parte em bibliotecas, e a [revisão de segurança](revisoes/freefall-67d3757.md) concluiu que serve como base, com condições.
4. Do Freefall entram as bibliotecas em Swift que leem e operam o Mac e as partes em Rust das regras de segurança e da gramática de comandos. O cérebro dele, em Python, fica de fora. Motivo: o Python aumentaria o pacote e deixaria um segundo programa rodando.
5. O Freefall fica em `vendor/freefall/` sem edição, e mudança inevitável dentro dele entra numa lista curta e registrada. Motivo: assim dá para receber as atualizações do projeto original.
6. A nossa parte fica separada e tem pasta de dados própria. Motivo: as pastas do Freefall são fixas no código dele, e os dados se misturariam com os de um Freefall já instalado.
7. O Mac vem primeiro. O Windows vem depois e reaproveita a parte comum, sem atrasar o Mac. Motivo: a assistente precisa funcionar bem num sistema antes de ir para outro.

### Modelo de IA

8. O modelo pode ser trocado, cada pessoa usa a própria conta e nenhum recurso supõe que ela tenha o app do Claude ou conheça IA. Motivo: o projeto é para outras pessoas também, e cada uma tem uma conta e uma experiência diferentes.
9. O plano é escrito pelo Claude, pela API: Haiku 5.5 nos pedidos comuns e Sonnet 5.6 nos difíceis. Motivo: o Haiku custa menos e começa a responder antes, e o Sonnet fica para o que ele não resolver.
10. O modelo planeja uma vez por comando. Cada escolha simples, como qual botão apertar, é resolvida pelo nome na lista da tela ou por uma pergunta rápida, sem plano novo. Motivo: replanejar a cada clique deixaria a assistente lenta.
11. O plano começa sem raciocínio do modelo. O raciocínio e o Sonnet entram só quando o primeiro plano falha ou o texto a escrever é difícil, nunca a cada clique. Motivo: o raciocínio pode atrasar em segundos o começo da resposta.
12. A escolha rápida de onde clicar usa o Gemini Decision 2, um modelo de decisão, que recebe opções e devolve uma delas com a confiança. O Haiku 5.5 é a reserva quando não há chave do nível pago, a chamada falha ou o ganho não se confirma no Mac. Motivo: na [issue 22](https://github.com/victorbjuliani/m3gan-os/issues/22), o Gemini respondeu em 0,13 segundo na mediana, contra 0,65 do Haiku. Os dois acertaram todas as telas da nota, que eram fáceis demais para mostrar diferença de acerto. O tempo foi medido a partir do GitHub, com telas inventadas, e ainda não no Mac. O app não depende dele.
13. Modelo de decisão nunca decide risco. Motivo: o risco segue regras no Mac, para que uma resposta errada do modelo não libere uma ação perigosa.

### Comandos e voz

14. Comandos simples, como abrir um app ou rolar a página, rodam no Mac, sem modelo. Motivo: sem a chamada à nuvem, a resposta não depende da rede nem gera custo.
15. Se o nome do app não for reconhecido, a assistente pergunta. Motivo: um palpite poderia agir no app errado.
16. A fala é reconhecida no próprio Mac. Motivo: a voz da pessoa fica com ela, e escutar não gera custo.
17. "Para" funciona por voz também enquanto ela fala ou trabalha, com cancelamento de eco. Motivo: é nessas horas que a pessoa precisa interromper, e sem o cancelamento a voz da assistente atrapalharia a escuta.
18. Apertar Esc duas vezes continua valendo como parada. Motivo: a parada não pode depender só do microfone.

### Status e presença na tela

19. O visual é o aprovado na [issue 3](https://github.com/victorbjuliani/m3gan-os/issues/3). Motivo: tela só vai para o código depois de um protótipo aprovado.
20. O status fica sempre visível: esperando, ouvindo, pensando, trabalhando (com o passo), pedindo confirmação, conferindo na tela, concluído, sem confirmação e travou. Motivo: a pessoa precisa saber o que está acontecendo com o computador dela.
21. Em voz alta, ela avisa só quando começa, precisa da pessoa, termina ou trava. Motivo: narrar cada passo cansaria, e o resto já está no status.
22. "Concluído" só aparece depois de reler a tela. Sem prova, o estado é "sem confirmação". Motivo: ter executado uma ação não garante que ela deu certo.
23. Os cliques passam pela figura dela e chegam ao app de baixo. Motivo: a presença na tela não pode atrapalhar o trabalho.
24. Parada, ela quase não anima. Motivo: a bateria e a placa de vídeo ficam para os apps da pessoa.

### Aprendizado

25. O que ela aprende sobre a pessoa fica guardado só no Mac. Motivo: são dados pessoais, e assim a pessoa mantém o controle sobre eles.
26. O aprendizado nasce do que a pessoa diz ou faz com a assistente e das pastas de trabalho que ela liberar. Motivo: a pessoa sabe de onde vem cada informação e escolhe o que mostrar.
27. Aprender não atrasa a resposta. Motivo: o pedido vem antes, e o registro pode ser gravado depois.
28. Nada do que ela aprende dispensa uma confirmação. Motivo: um hábito não autoriza enviar, apagar, comprar ou publicar.

### Público e leveza

29. O público inclui quem não é da área técnica, como um consultor que monta propostas para clientes. Configuração e falas usam palavras comuns. Motivo: a pessoa não deve precisar aprender termos de IA para usar o app.
30. Leveza e rapidez têm meta, medida num Mac de referência com M1 e 8 GB. Motivo: a assistente divide a memória e o processador com os apps que ela opera.

| Medida | Meta |
|---|---|
| Download | Até 40 MB |
| Abertura | Até 1 segundo |
| Memória na espera | Até 150 MB |
| Memória trabalhando | Até 300 MB |
| Processador na espera | Menos de 1% |
| Comando sem modelo, depois da transcrição | Até 0,1 segundo |

Nenhuma dessas metas foi medida ainda.

## Em aberto

- Licença do projeto.
- O que aparece quando a pessoa compartilha a tela.
- Nome para distribuição.
- Gemini no app distribuído a outras pessoas. Os [termos do Google](https://aistudio.google.com/docs/terms) reservam a API a desenvolvedores, para uso profissional ou de negócios, e a maiores de 18 anos.
- Envio de trechos do que ela aprendeu ao provedor de IA, junto do pedido. Até essa decisão, nada do aprendizado sai do Mac.
- Voz de resposta. A prevista é a do macOS, que não envia o texto falado. Uma voz de nuvem enviaria.
