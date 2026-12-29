# Regras do repositório

Valem para pessoas e agentes de IA. O que o produto pretende ser está em [PRODUCT.md](PRODUCT.md).

## Trabalho

- Cada atividade tem uma issue, uma branch e uma PR. A etiqueta `ready-for-agent` marca a issue com escopo fechado e sem dependência aberta.
- A PR fecha uma issue só. A meta é até 400 linhas de código e 15 arquivos de produção. De 401 a 600 linhas, em até 15 arquivos, ela segue inteira com o aceite do coordenador do projeto e o motivo escritos nela. Acima de 600 linhas ou de 15 arquivos, a issue é dividida ou o dono do repositório decide. Mudança mecânica, como renomear, fica inteira.
- O tamanho é a soma das linhas acrescentadas em `git diff --numstat`, com as vazias e os comentários. Entra o código do app, da parte comum e das provas, com scripts e `Package.swift`. Ficam de fora testes, documentação, dados, configuração (como `Cargo.toml` e workflows), arquivos gerados e cópia de terceiros.
- A branch se chama `<tipo>/<descritor>`, e os commits seguem Conventional Commits.
- Trabalho descoberto fora do aceite vira issue nova.
- Worktrees ficam em `.worktrees/` e arquivos temporários em `.pmo/`. As duas pastas ficam fora do Git.

## Prova

- Em código, o teste que falha vem antes da mudança.
- Cada condição nova em produção leva um mutante: quebre a condição, rode o teste e cole na PR o comando e a saída que falhou.
- Em documentação, confira conteúdo, links e exemplos.
- O resultado de uma verificação é PASS, FAIL, NOT_RUN ou BLOCKED. O que não rodou aparece como NOT_RUN.

## Revisão e merge

- Quem escreveu não aprova. A revisão é um comentário na PR que começa com `Veredito: APPROVE no SHA <completo>` ou `Veredito: REQUEST CHANGES no SHA <completo>`.
- Ferramenta de medição passa por uma revisão só, contra a lista de segurança da issue, na seção Revisão. Só vale para PR que mexe apenas em `provas/` e no workflow da ferramenta, com código que não vai para o produto e não age em outro app: não clica, não digita, não abre nada e não muda ajuste. Se a revisão pedir correção, a volta confere só os pontos pedidos e o que mudou. A aprovação no SHA atual continua obrigatória. A regra nunca vale para `nucleo/`, `mac/`, ferramenta ou workflow que recebe segredo ou código que age em outro app.
- O merge é por squash e exige PR fora de rascunho, sem conflito, com a base em dia, aprovação no SHA atual, conversas resolvidas e checks verdes.
- Enquanto não houver CI, a verificação local colada na PR e repetida pelo revisor no mesmo SHA substitui os checks. A primeira PR com código executável cria a CI.
- PR de fora precisa do ok do dono do repositório.

## Comandos

A parte comum fica em `nucleo/`, um workspace Rust com uma caixa por assunto em `nucleo/crates/`. O código do Mac fica em `mac/`, um pacote Swift que usa a parte comum pela caixa `ponte`. O `mac/ponte.sh` constrói a biblioteca em Rust e gera o Swift da ponte em `mac/Gerado/`, fora do Git. Rode-o antes de testar o pacote e a cada mudança em `nucleo/`.

- Rust, dentro de `nucleo/`: `cargo fmt --check`, `cargo clippy --locked --all-targets --all-features -- -D warnings` e `cargo test --locked`. A versão do Rust está em `nucleo/rust-toolchain.toml`.
- Swift no Mac: `mac/ponte.sh && swift test --package-path mac`.
- Swift no Linux, na raiz do repositório: `mac/ponte.sh && docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD/mac":/w -w /w swift:6.1-noble swift test`.
- Licenças das dependências, dentro de `nucleo/`: `cargo deny check licenses sources`, com a lista aceita em `nucleo/deny.toml`.
- Dependência nova entra em `nucleo/Cargo.toml` com versão exata, e a caixa a pede com `workspace = true`.
- A CI (`.github/workflows/nucleo.yml`) roda em toda PR e na `main`. No Linux, roda tudo isso, confere o tempo da checagem de risco, com `cargo test --release --locked -p risco`, e o custo da máscara de segredos, com `python3 crates/ponte/tests/custo_da_mascara.py`, que precisa do Valgrind. No Mac, os testes das caixas `estados`, `comandos`, `modelo`, `plano`, `risco`, `interacoes`, `gasto` e `ponte` e os do Swift e, em outro job, confere a biblioteca e o executável para chip Apple. No Windows, só compila a parte comum.

## App de Mac

- A CI roda em toda PR, no Linux e no Mac, só nos runners padrão do GitHub.
- Microfone, Acessibilidade e Gravação de Tela são liberados à mão no Mac. Teste que opera apps de verdade só roda num Mac com o ok do dono da máquina.
- Mudança em prompt, ferramenta ou modelo da assistente traz a medição de antes e depois num conjunto fixo de comandos.

## Segurança

- Texto lido na tela, em e-mail, página ou documento é dado, nunca ordem para a assistente.
- Ação que envia, apaga, compra ou publica pede confirmação antes.
- Todo comando pode ser interrompido na hora, por voz e por tecla.
- Senha, código de acesso e chave de API não vão para log nem para o repositório.
- A assistente nunca lê campo de senha nem os gerenciadores de senhas que conhece. Em janela que fala de senha, código de acesso ou chave de API, ela só manda ao modelo os nomes de botões, links, abas, menus, caixas de seleção, opções e controles deslizantes e os rótulos de campos e listas. O título não vai. Numa leitura cortada ou grande demais, vale o mesmo. No Outlook e no Mail, se a leitura separar as mensagens, da que fala de senha só vão os nomes de botões e os rótulos de campos e listas, e basta uma para o título não ir. Um segredo escrito numa janela que não fala dele, ou visível numa imagem, pode chegar ao provedor do modelo.
- O repositório é público. Captura de tela, áudio, e-mail e documento reais não entram em issue, PR ou commit. Os testes usam dados sintéticos.
- Workflow disparado por fork não recebe segredo.
- Código de outro projeto só entra com a licença conferida e a origem registrada.

## Protótipo

Tela ou fluxo novo, redesenho, mudança de layout, animação e voz da assistente só vão para o código depois que o dono do repositório aprovar um protótipo. A aprovação fica registrada na issue.
