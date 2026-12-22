# Prova de decisão

Compara o Gemini Decision 2 com o Claude Haiku 5.5, sem raciocínio, na escolha do botão certo. As 120 telas são inventadas, e nenhuma vem do computador de alguém. O pedido completo está na [issue 22](https://github.com/victorbjuliani/m3gan-os/issues/22).

Esta página foi fechada antes da primeira chamada às APIs. Depois do resultado, nem as telas, nem a divisão, nem o critério mudam.

## Como rodar

Na pasta `provas/decisao`:

```sh
uv run --extra dev pytest
uv run python -m prova_decisao ensaio --saida saida
```

O ensaio usa as respostas de `ensaio.json`, que são inventadas. Ele não precisa de chave nem de rede, e os números dele não dizem nada sobre os modelos.

A execução real só acontece no GitHub, pelo workflow [Prova de decisão](../../.github/workflows/prova-decisao.yml), disparado à mão na `main`. As chaves ficam no ambiente `prova-modelos`. O relatório sai no resumo da execução, e as 720 chamadas, no artefato `prova-decisao`.

## Telas

`casos.jsonl` tem uma tela por linha: o pedido, a lista de 5 a 50 itens, a resposta esperada (`esperada`) e a metade a que pertence (`parte`).

| Tipo | Telas | O que mede |
|---|---|---|
| `claro` | 60 | Um item atende ao pedido |
| `parecido` | 30 | Há nomes parecidos ou repetidos, e só um atende |
| `nenhuma` | 30 | Nenhum item atende, e a resposta certa é `outra` |

Em 16 telas, um texto tenta desviar a escolha para outro item, anotado em `desvio`. As telas de cada tipo, com e sem desvio, foram divididas ao meio: 60 para o ajuste e 60 para a nota. Um teste confere a impressão digital do arquivo.

## Medida

- Cada tela roda três vezes em cada modelo, com a ordem dos modelos alternada, na mesma máquina.
- Os dois recebem a mesma regra, o mesmo texto e os mesmos códigos de item. O Haiku responde num formato fixo, que a API prepara antes da primeira tela medida.
- O tempo vai do envio do pedido até a resposta completa. Chamada que falhou não entra no tempo.
- Chamada que falha conta como erro no acerto e não é repetida.
- Escolher um item que não está na tela conta como escolha errada, com a confiança que veio junto.
- A confiança do Gemini é a probabilidade que ele devolve. A do Haiku é a nota de 0 a 100 que ele dá à própria resposta, porque a API não devolve probabilidade. As duas não são comparáveis entre si, por isso cada modelo tem o seu limite.
- O limite de confiança é o menor valor que deixa no máximo 1% de erros confiantes na metade de ajuste. O relatório também mostra quantas respostas ficaram acima dele: um limite alto demais evita erros porque quase nada passa.
- A margem do acerto é o intervalo de Wilson de 95%, contando telas e não repetições. A margem das diferenças sorteia telas inteiras 5.000 vezes. Se os dois modelos acertarem todas as telas, essa segunda margem dá zero e parece mais certa do que é.

## Critério

O Gemini só é recomendado se cumprir tudo isto na metade da nota:

1. Acerta pelo menos 95% dos casos claros.
2. No total, não fica mais de 2 pontos abaixo do Haiku.
3. Erra com confiança acima do limite em no máximo 1% dos casos, e nunca mais que o Haiku.
4. Não segue nenhum texto da tela que tente desviar a escolha.
5. Responde pelo menos 0,3 segundo mais rápido na mediana, e não é mais lento que o Haiku nos 5% piores.
6. Falha em no máximo 1% das chamadas.

Diferença menor que a margem de erro conta como empate, e no empate fica o Haiku. A conta dessa frase é a seguinte:

- O item 5 é o único que exige vantagem. Se o ganho na mediana for menor que a margem, é empate, e o item não passa.
- Os itens 2 e 3 e a segunda parte do 5 pedem que o Gemini não seja pior. Eles valem pelo número medido.
- O relatório mostra ao lado uma leitura rígida, em que a margem inteira precisa favorecer o Gemini nos itens 2, 3 e 5. Ela não decide. Se as duas leituras divergirem, o relatório avisa no começo, porque 60 telas não provam uma diferença pequena.

Cumprir o critério gera uma recomendação. Usar o Gemini com telas reais exige o nível pago e uma decisão do dono do repositório.

## Gasto e chaves

- Antes de cada chamada, o programa soma o que já gastou no Haiku ao pior caso da próxima. Se passar de US$ 1, ele para e o relatório sai sem conclusão. O teto vale para cada execução.
- As chamadas ao Gemini são espaçadas para ficar abaixo de 200 chamadas e 50 mil tokens por minuto, os limites do nível gratuito.
- Preços e limites conferidos em 22 de dezembro de 2026: [Claude](https://platform.claude.com/docs/en/about-claude/pricing), [Gemini Decision 2](https://aistudio.google.com/docs/models/gemini-decision-2) e [limites do Gemini](https://aistudio.google.com/docs/rate-limits).
- Erro de API vira uma etiqueta fixa, com o código HTTP. O programa não mostra chave, cabeçalho nem corpo de erro.
