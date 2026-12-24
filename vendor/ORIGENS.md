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

## Trechos adaptados fora de `vendor/`

Arquivos nossos que partem de um trecho de outro projeto. Cada um leva no comentário o aviso de copyright da origem e o caminho da licença.

| Arquivo nosso | Origem | Commit | Licença | O que mudou |
|---|---|---|---|---|
| `mac/Sources/M3ganVisual/JanelaTransparente.swift` | Freefall: `OverlayPanel`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift), e a leitura da marca de `InjectedInput.isOurs`, em [`InjectedInput.swift`](freefall/app/Sources/FreefallClient/InjectedInput.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A janela nunca vira a da frente. O que aparece no compartilhamento de tela fica no padrão do macOS. A marca é a nossa e vale para qualquer tipo de evento. Saíram o `becomesKeyOnlyIfNeeded`, o identificador do monitor e o registro das janelas próprias. |
| `mac/Sources/M3ganVisual/Janelas.swift` | Freefall: `OverlayController`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A lista de monitores vem de fora, para o teste trocá-la. O relógio só roda enquanto há controle na tela, e esconder desliga o aviso de mudança de monitor. A conta de quem recebe o clique fica em `M3ganPresenca`, e o conteúdo da janela é um retângulo de teste, que só aparece com `--teste`. |
| `mac/Sources/M3ganPresenca/EntradaNaJanela.swift` | Freefall: a regra de aceitar o mouse só com o ponteiro em cima do controle e a folga de 2 pontos, de `OverlayController`, em [`Overlay.swift`](freefall/app/Sources/FreefallClient/UI/Overlay.swift) | `67d375713405aab12cea4bc5eadab121d822af71` | MIT, com o aviso em [`freefall/LICENSE`](freefall/LICENSE) | A regra vale para uma lista de controles, conta as quatro bordas e ignora controle sem tamanho. A marca é a nossa. |
