# Código de outros projetos

## Freefall

| Campo | Valor |
|---|---|
| Projeto | Freefall, de "Freefall contributors" |
| Endereço | https://github.com/walidboulanouar/freefall |
| Commit | `67d375713405aab12cea4bc5eadab121d822af71`, de 18 de dezembro de 2026 |
| Copiado em | 22 de dezembro de 2026 |
| Licença | MIT, com o aviso original em [`freefall/LICENSE`](freefall/LICENSE) |
| Revisão de segurança | [`freefall-67d3757.md`](../docs/revisoes/freefall-67d3757.md) cobre `app/Sources/`. [`freefall-67d3757-resto.md`](../docs/revisoes/freefall-67d3757-resto.md) cobre `clients/protocol`, `app/Tests/`, `app/Package.swift` e `app/scripts/test.sh`. O `src/` de `brain/gate`, `brain/lines` e `brain/pycompat`, em `clients/`, foi lido por inteiro na [PR 64](https://github.com/victorbjuliani/m3gan-os/pull/64), que registra o que foi conferido e a conclusão. Os testes dessas três partes não foram revisados. O código das dependências não foi revisado, nem os dados em `protocol/` e `model_picks.json` |

`freefall/` é igual à origem, arquivo a arquivo, e não recebe edição. `freefall.lista` guarda a saída do `git ls-tree` no commit de origem, e `python3 ferramentas/conferir_vendor.py` acusa arquivo alterado, a menos ou sem registro. Ele não acessa a origem: PR que muda a lista precisa ser comparada com o commit original.

### O que entrou

- As bibliotecas do Mac em `app/`. O `Package.swift` declara também o app, o cliente de linha de comando e um app de teste. O SwiftPM não abre o pacote sem eles, então os fontes deles vieram junto.
- As quatro partes em Rust de `clients/` (`protocol`, `brain/pycompat`, `brain/gate` e `brain/lines`), com o `Cargo.toml` e o `Cargo.lock` do workspace.
- O `.gitignore` de `app/` e o de `clients/`.
- `protocol/`, `LICENSE`, `README.md` e `SECURITY.md`. As imagens e os links internos do README apontam para arquivos que ficaram fora.
- `src/freefall/model_picks.json`, o único arquivo de `src/`. É um JSON que os testes em Swift leem.

### O que ficou fora

- O cérebro em Python (`src/`, menos o JSON acima, e `tests/`).
- Os clientes de Windows e Linux e a base deles (`clients/windows`, `clients/linux` e `clients/core`), com `clients/scripts/`, `README.md`, `MONOREPO.md`, `deny.toml` e `rustfmt.toml` de `clients/`.
- O empacotamento do app: `app/Resources/` e os scripts de `app/scripts/`, menos o `test.sh`.
- `assets/`, `benchmarks/`, `docs/`, `packaging/`, `scripts/`, `.github/` e os outros arquivos da raiz.

O `Cargo.toml` original ainda cita `core`, `windows` e `linux`, e por isso `cargo test` não abre em `freefall/clients`. A CI roda os testes numa cópia temporária, com a lista de membros reduzida às quatro partes.

### Como atualizar

Um commit novo passa antes por revisão de segurança. Depois, na raiz deste repositório, em bash:

```sh
commit=67d375713405aab12cea4bc5eadab121d822af71 # troque pelo commit novo
origem=$(mktemp -d)
caminhos=(
  LICENSE README.md SECURITY.md protocol
  app/.gitignore app/Package.swift app/Sources app/Tests app/scripts/test.sh
  clients/.gitignore clients/Cargo.toml clients/Cargo.lock clients/protocol clients/brain
  src/freefall/model_picks.json
)

git init -q "$origem"
git -C "$origem" fetch --depth 1 https://github.com/walidboulanouar/freefall "$commit"
git -C "$origem" ls-tree -r FETCH_HEAD -- "${caminhos[@]}" > vendor/freefall.lista
git -C "$origem" archive -o "$origem/copia.tar" FETCH_HEAD -- "${caminhos[@]}"
rm -r vendor/freefall && mkdir vendor/freefall
tar -xf "$origem/copia.tar" -C vendor/freefall
rm -rf "$origem"
python3 ferramentas/conferir_vendor.py
```

Com o mesmo commit, `git status` não mostra mudança. Com outro, atualize também a tabela acima.

## Artigos de Inigo Quilez

| Campo | Valor |
|---|---|
| Projeto | Os artigos de computação gráfica de Inigo Quilez |
| Endereço | https://iquilezles.org/articles/ |
| Lido em | 24 e 25 de dezembro de 2026 |
| Licença | MIT para os trechos técnicos de código. O índice dos artigos diz: "all technical code snippets you'll find are under the MIT license so you can easily reuse them, but the mathematical/shader art is protected and requires a license for use". A frase aponta para https://opensource.org/licenses/MIT |

Dos artigos entram só trechos técnicos. No nosso código, a maioria ocupa de uma a cinco linhas. Os dois maiores são o laço da sombra, com dez linhas, e o do craquelado, com dezoito. Nenhuma cena, desenho ou shader pronto do autor entra no repositório. As páginas não trazem ano nem um aviso de copyright próprio. O aviso abaixo junta o nome do autor ao texto da licença para a qual o índice aponta.

```text
Copyright (c) Inigo Quilez

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Curva de tons de Krzysztof Narkowicz

| Campo | Valor |
|---|---|
| Projeto | "ACES Filmic Tone Mapping Curve", artigo de Krzysztof Narkowicz |
| Endereço | https://knarkowicz.wordpress.com/2016/01/06/aces-filmic-tone-mapping-curve/ |
| Lido em | 25 de dezembro de 2026 |
| Licença | Domínio público (CC0) ou MIT, à escolha de quem usa. O artigo diz, sobre a curva: "Fitted curve's HLSL source code (free to use under public domain CC0 or MIT license)" |

Do artigo entra só a curva, uma linha de conta. Ela entra sob a CC0, que não pede aviso. O crédito ao autor fica no comentário do arquivo.

## Fórmula da oclusão

| Campo | Valor |
|---|---|
| Projeto | "Rendering Worlds with Two Triangles", apresentação de Inigo Quilez na NVScene 2008 |
| Endereço | https://iquilezles.org/articles/nvscene2008/rwwtt.pdf |
| Lido em | 26 de dezembro de 2026 |
| Licença | A apresentação não traz licença escrita. Dela entra só a fórmula, nenhum código |

A página 53 da apresentação mostra a fórmula da oclusão para desenho por campo de distância. A página 48 credita a técnica a Alex Evans, em "Fast Approximations for Global Illumination on Dynamic Scenes", do curso "Advanced Real-Time Rendering in 3D Graphics and Games" do SIGGRAPH 2006. A fórmula dá cinco passos ao longo da normal, soma quanto a distância até a superfície fica abaixo de cada passo, com o peso caindo pela metade a cada um, e tira de 1 essa soma multiplicada por um fator.

`oclusao`, em `mac/Sources/M3ganVisual/ShaderDoRosto.swift`, foi escrita do zero a partir dessa fórmula, sem copiar código da apresentação nem de outro lugar. O passo de 0,035, o fator 9 e o corte do resultado entre 0 e 1 são escolhas nossas. O crédito aos dois autores fica no comentário do arquivo. O dono do repositório aprovou esse caminho em 28 de dezembro de 2026.

## Trechos adaptados fora de `vendor/`

Arquivos nossos que partem de um trecho de outro projeto. Cada um leva no comentário o aviso de copyright da origem e o caminho da licença.

| Arquivo nosso | Origem | Commit | Licença | O que mudou |
|---|---|---|---|---|
| `mac/Sources/M3ganVisual/JanelaTransparente.swift` | Freefall: `OverlayPanel`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift), e a leitura da marca de `InjectedInput.isOurs`, em [`InjectedInput.swift`](freefall/app/Sources/FreefallClient/InjectedInput.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A janela nunca vira a da frente. O que aparece no compartilhamento de tela fica no padrão do macOS. A marca é a nossa e vale para qualquer tipo de evento. Saíram o `becomesKeyOnlyIfNeeded`, o identificador do monitor e o registro das janelas próprias. |
| `mac/Sources/M3ganVisual/Janelas.swift` | Freefall: `OverlayController`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A lista de monitores vem de fora, para o teste trocá-la. O relógio só roda enquanto há controle na tela, e esconder desliga o aviso de mudança de monitor. A conta de quem recebe o clique fica em `M3ganPresenca`, e o conteúdo da janela é um retângulo de teste, que só aparece com `--teste`. |
| `mac/Sources/M3ganPresenca/EntradaNaJanela.swift` | Freefall: a regra de aceitar o mouse só com o ponteiro em cima do controle e a folga de 2 pontos, de `OverlayController`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A regra vale para uma lista de controles, conta as quatro bordas e ignora controle sem tamanho. A marca é a nossa. |
| `mac/Sources/M3ganVisual/ShaderDoRosto.swift` | Artigos de Inigo Quilez: o `smin` quadrático, em [smin](https://iquilezles.org/articles/smin/); `sdEllipsoid`, `sdCapsule` e `sdRoundedCylinder`, em [distfunctions](https://iquilezles.org/articles/distfunctions/); o `calcNormal` de quatro amostras, em [normalsSDF](https://iquilezles.org/articles/normalsSDF/); `sphIntersect`, em [intersectors](https://iquilezles.org/articles/intersectors/); o fator de penumbra e o laço de `softshadow`, em [rmshadows](https://iquilezles.org/articles/rmshadows/); e o `voronoi` das duas menores distâncias, em [voronoilines](https://iquilezles.org/articles/voronoilines/) | Não há. As páginas foram lidas em 24 e 25 de dezembro de 2026 | MIT, com o aviso em [Artigos de Inigo Quilez](#artigos-de-inigo-quilez) | Tudo foi escrito na linguagem do Metal, com nomes em português. `elipsoide` só muda de nome. `junta` usa `k` sem multiplicar por 4. `capsula` tem um raio em cada ponta. O cilindro da orelha fica deitado no eixo x, com as medidas escritas na conta. `normalEm` leva o passo dentro do vetor. `esfera` devolve um par distante quando o raio não toca a esfera. A folga do contorno usa a conta da penumbra com o inverso do tamanho do pixel no lugar de `k`. `trecho` é a conta do segmento de `capsula` em duas dimensões, sem raio. `sombra` dá 12 passos, com `k` em 7 e o passo entre 0,03 e 0,16, e para quando a sombra fecha ou a distância passa de 1,3. `craquelado` guarda as duas menores distâncias, como o `voronoi` do artigo, devolve a diferença entre elas e sorteia o ponto de cada célula com uma conta inteira nossa, no lugar de `random2f`. |
| `mac/Sources/M3ganVisual/ShaderDoRosto.swift` | Artigo de Krzysztof Narkowicz: `ACESFilm`, em [ACES Filmic Tone Mapping Curve](https://knarkowicz.wordpress.com/2016/01/06/aces-filmic-tone-mapping-curve/) | Não há. A página foi lida em 25 de dezembro de 2026 | CC0, como diz [Curva de tons de Krzysztof Narkowicz](#curva-de-tons-de-krzysztof-narkowicz) | `filme` leva as constantes do artigo escritas na conta, e a cor entra multiplicada por 0,92. |
