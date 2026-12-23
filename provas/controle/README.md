# Prova de controle

App de medição da [issue 24](https://github.com/victorbjuliani/m3gan-os/issues/24): lê a janela de um app, planeja um comando e mostra onde a assistente clicaria. Ele não clica, não digita e não abre nada.

Por enquanto há só os tipos da leitura, em `Sources/Leitura`. Quem lê uma janela de verdade é a [issue 103](https://github.com/victorbjuliani/m3gan-os/issues/103), e a simulação do plano, a [issue 102](https://github.com/victorbjuliani/m3gan-os/issues/102).

O conteúdo de um campo de senha não tem lugar nesses tipos: o item diz só que o campo existe e onde está.

## Testes

Na raiz do repositório, no Linux:

```sh
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/w -w /w/provas/controle swift:6.1-noble swift test
```

As janelas e os monitores dos testes são inventados.
