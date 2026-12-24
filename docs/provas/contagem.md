# Rodar o app de contagem no seu Mac

O app lê a janela da frente de outro app e grava só números: quantos botões, campos e textos ela tem, e quanto tempo a leitura levou. Eles mostram se a assistente consegue ler os seus apps com rapidez.

Você precisa de um Mac com chip Apple e macOS 26. O download tem cerca de 100 KB e o app ocupa menos de 1 MB. O Xcode não é necessário.

O app não usa a rede, não clica, não digita e não guarda texto, título nem imagem da tela. Nada sai do Mac até você mandar o arquivo de números.

## 1. Baixar

1. Entre na sua conta do GitHub e abra a [lista de pacotes](https://github.com/victorbjuliani/m3gan-os/actions/workflows/pacote.yml?query=event%3Aworkflow_dispatch+branch%3Amain+is%3Asuccess).
2. Clique na execução mais recente. No fim da página, em **Artifacts**, baixe `prova-contagem.zip`. O arquivo fica disponível por 90 dias.
3. Se o navegador não abrir o zip sozinho, clique duas vezes nele. Arraste o `ContarJanela` para a pasta Aplicativos. O comando do passo 4 procura o app nela.

## 2. Liberar a abertura

A assinatura do app é um certificado próprio do projeto, que a Apple não conhece. Por isso o macOS bloqueia a primeira abertura.

1. Clique duas vezes no `ContarJanela` e feche o aviso, sem mover o app para o Lixo.
2. Abra o menu Apple > Ajustes do Sistema > Privacidade e Segurança e role até Segurança.
3. Clique em **Abrir Mesmo Assim** e confirme com a senha do Mac. O botão aparece por cerca de uma hora depois da tentativa de abrir. O app abre e fecha sem mostrar nada, porque ainda não sabe que janela ler.

Libere só o arquivo baixado da página do passo 1. A Apple explica essa liberação em [Abrir apps com segurança no Mac](https://support.apple.com/pt-br/102445).

## 3. Dar a permissão

1. Em Ajustes do Sistema > Privacidade e Segurança, abra **Acessibilidade**.
2. Clique em **+**, escolha o `ContarJanela` em Aplicativos e deixe a chave dele ligada.

Não ligue o Terminal, mesmo que o app cite o nome dele num aviso. A permissão do Terminal valeria para tudo o que rodasse nele.

## 4. Contar

1. Abra o Terminal e cole isto uma vez em cada janela dele:

   ```sh
   contar() {
     trap 'for i in {1..6}; do pkill -INT -x ContarJanela; sleep 0.5; done' INT
     open -W -n --stdout "$(tty)" --stderr "$(tty)" /Applications/ContarJanela.app --args "$1"
     trap - INT
   }
   ```

2. Deixe aberta a janela que você quer medir e rode, com o nome do app:

   ```sh
   contar Safari
   contar "Microsoft Outlook"
   ```

3. Repita com cada app que você usa no dia a dia. Anote a ordem, porque o arquivo não diz de qual app são os números.

Cada contagem leva uns 5 segundos, ou até 20 se a janela ainda estiver mudando. Ctrl+C no Terminal para a leitura em até 3 segundos, e nada é gravado.

Se aparecer "Este app não está aberto" com ele aberto, use a identidade do app no lugar do nome. Este comando a mostra: `osascript -e 'id of app "Microsoft Outlook"'`.

Em apps como o Claude, feitos com Electron, o programa liga um ajuste de acessibilidade para conseguir ler a janela e o desliga no fim. Se ele cair no meio, rode `contar` outra vez: a abertura seguinte desliga o ajuste. O Chrome e esses apps também ligam sozinhos um modo básico de acessibilidade quando alguém lê a janela, e ficam assim até você os fechar.

Se o app avisar que a contagem pode estar incompleta, mande o arquivo assim mesmo e conte que o aviso apareceu.

## 5. Mandar os números

Rode `open ~/Library/"Application Support/M3gan OS Contagem"` e anexe os arquivos `contagem-1.json`, `contagem-2.json` e os seguintes na conversa do projeto, com a ordem dos apps. Se algo travar, conte em que passo parou e o que apareceu na tela.

## 6. Remover

Rode `contar` uma última vez, com qualquer app aberto, para desligar um ajuste que tenha sobrado. Depois de mandar os arquivos, cole no Terminal, antes de apagar o app à mão:

```sh
tccutil reset All io.github.victorbjuliani.m3gan-os.prova-contagem
rm -rf ~/Library/"Application Support/M3gan OS Contagem"
rm -rf /Applications/ContarJanela.app
```

A primeira linha tira a permissão, a segunda apaga os números e a terceira apaga o app. Falta só mover o `prova-contagem.zip` para o Lixo.

## O que já foi conferido

| Item | Situação |
|---|---|
| Sem a permissão, o app avisa e não lê nada | PASS em Intel |
| Aberto como neste passo a passo, ele lê uma janela de teste e grava só os números | PASS em Intel |
| Ctrl+C no meio da leitura para o app, desliga o ajuste e não grava | PASS em Intel |
| Ctrl+C logo depois do comando, ou com o outro app travado, também para | PASS em Intel |
| Outro programa não consegue pôr código dentro do app para usar a permissão dele | PASS em Intel |
| Os comandos do passo 6 tiram a permissão, os números e o app | PASS em Intel |
| A permissão continua valendo numa versão nova do app | PASS em Intel, num ensaio anterior |
| Os mesmos itens num Mac com chip Apple, e a liberação do passo 2 | NOT_RUN |
