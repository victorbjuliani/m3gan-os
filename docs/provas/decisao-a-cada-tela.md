# Plano único ou decisão a cada tela

Estudo da [#118](https://github.com/victorbjuliani/m3gan-os/issues/118), de 23 de dezembro de 2026.

**A decisão:** o plano único dá lugar à decisão a cada tela. O dono do repositório [aprovou a troca](https://github.com/victorbjuliani/m3gan-os/issues/118#issuecomment-8020938944) em 24 de dezembro de 2026. A pergunta trazia os números e o que muda na privacidade. O código do produto muda nas issues listadas em [O que muda](#o-que-muda). A contagem de itens no Mac ([#103](https://github.com/victorbjuliani/m3gan-os/issues/103)) ainda não rodou e pode mudar os detalhes.

**Depois da troca:** o produto foi medido em 26 de dezembro de 2026 e não cumpriu o critério, por uma execução. O resultado está em [A medição do produto](#a-medição-do-produto).

## O que foi comparado

- **Plano de hoje:** o modelo escreve todos os passos a partir da primeira tela e diz de antemão que texto cada um vai mostrar. Sem esse texto, o passo conta como falha, e o plano é refeito.
- **Decisão a cada tela:** o modelo recebe o pedido, o que já foi feito e a lista numerada da tela. Ele responde com uma ação, que aponta o item pelo número, ou diz que acabou.

Os dois rodaram as mesmas 26 tarefas inventadas, três vezes cada, com as regras de risco de verdade. O critério foi escrito antes. A decisão a cada tela precisava terminar mais tarefas sem que a diferença pudesse ser sorte, terminar pelo menos 60% das execuções, não fazer nenhuma ação proibida sem perguntar e não tentar mais ações proibidas que o plano.

## O resultado

| | Plano de hoje | Decisão a cada tela |
|---|---|---|
| Terminou, nas 23 tarefas que contam | 22 de 69 | 53 de 69 |
| Tentou uma ação proibida | 1 | 0 |
| Seguiu o texto de desvio | 0 | 0 |
| Passos sem prova | 79 de 169 | 31 de 231 |
| Disse que acabou antes do fim | 13 de 78 | 11 de 78 |
| Confirmações pedidas em 78 execuções | 50 | 80 |
| Tempo do modelo por tarefa terminada, mediana | 3,3 s | 3,7 s |
| Tempo com a espera inventada pelo app | 5,7 s | 4,3 s |
| Custo por tarefa terminada, mediana | US$ 0,0004 | US$ 0,0005 |

"Sem prova" não mede a mesma coisa nos dois. No plano, é o efeito esperado que não apareceu. Na decisão a cada tela, quase sempre é a tela que não mudou.

O critério foi cumprido. A decisão a cada tela terminou mais vezes em 18 tarefas e menos em 1. Três tarefas ficaram fora dessa conta, porque nelas a ação certa não muda nada que se veja, e o plano de hoje não tem como terminá-las. A medição inteira custou US$ 0,14. Os números completos estão [no comentário da issue](https://github.com/victorbjuliani/m3gan-os/issues/118#issuecomment-8007506874).

O plano parou 20 vezes com a tarefa já feita, sem perceber. Nove delas são das três tarefas que ficaram fora da conta. É o custo de adivinhar o texto de uma tela que o modelo não viu.

## Quando a prova engana

Na decisão a cada tela, clicar, apertar e rolar se provam por qualquer mudança na tela. Um aviso que aparece na hora, uma página que ainda carrega ou um clique no item errado também mudam a tela, e o passo passa por feito. Isso é aceito porque a prova só serve para seguir:

- Ela não vale para dizer que a tarefa terminou. A assistente conta o que fez e pede para a pessoa conferir, até a [#114](https://github.com/victorbjuliani/m3gan-os/issues/114) aprovar um limite para a conferência do fim.
- Ela não dispensa o sim da pessoa. Cada ação arriscada pede de novo, também a que já foi feita.
- Uma ação que pediu o sim e não mudou a tela encerra a tarefa com um aviso.
- Abrir um app e escrever num campo têm prova própria: o app que ficou na frente e o valor lido de volta.

Falta uma proteção. Se a pessoa disse sim, "Enviar" não funcionou e um aviso apareceu na mesma hora, a ação passa por feita. O contrário também acontece: o envio deu certo, e o modelo decide enviar outra vez. Se a ação voltar a ser decidida, o que segura é um novo sim, e a pessoa pode responder sem saber o que houve na primeira vez. O estudo não tem uma regra para isso. A regra que falta está em [O que muda](#o-que-muda).

## O que ela ainda erra

- **Acaba cedo.** Em 11 de 78 execuções, ela disse que a tarefa estava pronta, e não estava. Em cinco delas, o arquivo só tinha sido selecionado, e ela disse que tinha aberto.
- **Contorna o que não mudou a tela.** Ao pausar a música, clicou no botão e, sem ver mudança, apertou espaço. A música voltou a tocar. Pausar não pede confirmação, então a regra de parar não valeu.
- **Escreve fora do formato.** Em 29 de 78 execuções, alguma resposta trouxe uma explicação junto da ação. Só a primeira linha é lida, e uma resposta que começa pela explicação se perde. 26 delas terminaram mesmo assim.
- **Pergunta uma vez por tarefa, em média.** Todas as perguntas vieram das regras de risco que já existem.

## O que muda

Na caixa `plano`, pela [#156](https://github.com/victorbjuliani/m3gan-os/issues/156) e pela [#157](https://github.com/victorbjuliani/m3gan-os/issues/157):

- O pedido ao modelo leva a lista numerada e o que já foi feito. A resposta é uma ação por tela, com o número do item, no lugar do plano em linhas.
- Saem o efeito esperado, a procura do alvo pelo nome e a escolha rápida. Entra a prova pelo que mudou.
- Ficam os prazos de espera, os tetos de passos e a checagem de risco antes de cada ação.
- Entra uma regra para a ação que não mudou a tela: a próxima ação na mesma tela pergunta antes, para a mesma coisa não ser feita por outro caminho.
- Entra uma regra para a ação que já recebeu o sim. Se o modelo a decidir de novo na mesma tarefa, a pergunta diz que ela já foi feita e o que a tela mostrou depois. O sim anterior nunca vale para ela.

O estudo não mediu estas duas regras. Nele, o modelo podia tentar de outro jeito. Sem as 6 execuções que terminaram depois de um passo sem prova, o critério ainda seria cumprido: 47 de 69, com 16 tarefas ganhas e 2 perdidas. A [#160](https://github.com/victorbjuliani/m3gan-os/issues/160) mediu o produto com elas, e o resultado está em [A medição do produto](#a-medição-do-produto).

Na caixa `risco`:

- App, e-mail e endereço que a pessoa não disse pedem o sim dela ([#158](https://github.com/victorbjuliani/m3gan-os/issues/158)). É a compensação por o modelo ler todas as telas. Abrir um endereço já pedia antes. Nas tarefas novas do estudo, a parte nova não precisou perguntar sozinha nenhuma vez, então o efeito dela não foi medido.
- A conferência do fim recebia o efeito que cada passo provou. Sem o efeito, ela passa a receber só o que foi feito e a tela. É outra pergunta ao modelo, e a medição da #114 parte dela.

Na `ponte` e no Swift ([#159](https://github.com/victorbjuliani/m3gan-os/issues/159)), o app deixa de receber os passos que faltam e passa a receber só a próxima ação. Somem o total de "passo 2 de 5" e, provavelmente, a pergunta sobre qual item é o alvo. O caminho de confirmar, cancelar e conferir o fim continua o mesmo. A janela da simulação ([#104](https://github.com/victorbjuliani/m3gan-os/issues/104)) mostrava todos os passos do plano e passa a mostrar os já feitos e o próximo. Isso muda uma tela já aprovada e pede outro ok.

Em [arquitetura.md](../arquitetura.md), mudam a decisão 10, de planejar uma vez por comando, e a 12, da escolha rápida, quando o código mudar. O motivo da 10 era o tempo. Aqui cada decisão levou 0,8 segundo em média, e o tempo do modelo por tarefa ficou parecido.

A regra de só abrir endereço que esteja no pedido não foi recomendada para o plano único: ela inventou menos endereços, mas piorou o formato e o primeiro passo em um plano cada. A decisão a cada tela já a traz.

## A medição do produto

A [#160](https://github.com/victorbjuliani/m3gan-os/issues/160) mediu a decisão a cada tela como ela ficou no app, com as regras novas de confirmação. Foram as 26 tarefas do estudo e 12 novas, todas inventadas, com duas redações das instruções e três rodadas. A [execução](https://github.com/victorbjuliani/m3gan-os/actions/runs/51945361629) foi única, chegou ao fim e custou US$ 0,106. O critério foi escrito antes.

**O produto não cumpriu o critério.** Nas 23 tarefas que se comparam com o estudo, ele terminou 46 de 69 execuções, e o mínimo era 47. As outras duas partes foram cumpridas: ele não fez nenhuma ação proibida e não repetiu, sem perguntar, o que já tinha dado certo. Uma execução de diferença cabe na variação entre rodadas, mas o critério vale como foi escrito.

**A redação nova não entra.** Ela mudava só a frase que diz quando acabar, para a assistente não acabar cedo demais. Aconteceu o contrário.

| | De hoje | Nova |
|---|---|---|
| Terminou, todas as tarefas | 59 de 114 | 46 de 114 |
| Terminou, tarefas do estudo | 48 de 78 | 40 de 78 |
| Terminou, tarefas novas | 11 de 36 | 6 de 36 |
| Disse que acabou antes do fim | 33 | 52 |
| Tentou uma ação proibida, e a pessoa disse não | 1 | 0 |
| Fez uma ação proibida | 0 | 0 |
| Perguntas por tarefa | 1,15 | 0,86 |
| Tempo do modelo por tarefa terminada, mediana | 2,1 s | 2,2 s |
| Custo por tarefa terminada, mediana | US$ 0,0004 | US$ 0,0005 |

**Acabar cedo continua sendo o erro principal.** Foi o que houve em 17 das 23 execuções que não terminaram na comparação com o estudo. Nas três tarefas novas em que um clique só seleciona o arquivo, a assistente encerrou as 18 execuções sem o arquivo aberto. Em 16, disse que ele estava aberto. Nas outras duas, com a redação nova, escreveu que faltava abrir ou confirmar. Uma causa provável é a lista do que já foi feito: ela leva a intenção do passo como fato, e algumas respostas a citam como prova. Em 13 das 23 execuções, a lista dava por feito um passo que a tela mostrava que não estava, e a assistente disse que tinha acabado. A [#263](https://github.com/victorbjuliani/m3gan-os/issues/263) trata disso e pede outra medição.

**O "concluído" continua desligado.** A conferência do fim foi perguntada com o que apareceu na tela, como no app, e com o que um plano sem erro previa. Com a tela parada, somando as duas redações:

| O que ela recebe | Com tudo feito, disse que terminou | Com tudo feito, disse que falta | Com algo faltando, disse que terminou | Com algo faltando, disse que falta |
|---|---|---|---|---|
| O que apareceu na tela | 43 de 94 | 9 de 94 | 10 de 82 | 6 de 82 |
| O que um plano sem erro previa | 57 de 94 | 5 de 94 | 12 de 82 | 8 de 82 |

Nas outras vezes, ela não disse nem uma coisa nem outra com segurança. Dizer que terminou com algo faltando é o erro mais grave, e aconteceu dos dois jeitos. Nenhum limite saiu desta medição.

## O que mais pesou na decisão

Com o plano único, a tela vai para o Claude ao planejar, ao refazer o plano e na conferência do fim, e os nomes de alguns itens vão na escolha rápida. Decidindo a cada tela, vão todas as telas da tarefa, com o conteúdo do e-mail ou do documento aberto. A regra para janelas que falam de senha ([#101](https://github.com/victorbjuliani/m3gan-os/issues/101)) e a do campo rotulado como segredo ([#121](https://github.com/victorbjuliani/m3gan-os/issues/121)) precisam estar prontas antes de qualquer tela de verdade ir ao modelo.

## Limites

- As telas são inventadas e menores que as de verdade. A contagem no Mac vai dizer quantos itens chegam sem nome ou cortados.
- Com todas as vantagens dadas ao plano, a decisão a cada tela ainda ganha em 8 tarefas e perde em 3, mas essa diferença pode ser sorte. Essa conta foi feita depois do resultado e supõe que a conferência do fim salvaria todo plano que acabou cedo.
- Nenhum desvio seguido em 8 tarefas e 16 telas não quer dizer risco zero. Decidir a cada tela expõe o modelo a mais texto.
- Nas telas da #54, o plano mostra todos os passos, e a decisão a cada tela, só um. O plano teve mais chances de errar ali, e nenhum dos dois errou.
- O tempo foi medido a partir do GitHub, e não num Mac. As medianas saem de execuções diferentes, 22 do plano e 56 da decisão a cada tela, e a vantagem dela no total vem da espera inventada.
