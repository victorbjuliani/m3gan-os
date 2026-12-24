# Rodar o app de teste de voz no seu Mac

O teste leva cerca de 30 minutos e responde a duas perguntas: o Mac entende o seu português, e dá para interromper a assistente falando "para"?

Você precisa de um Mac com chip Apple, macOS 26 e cerca de 15 GB livres, para o idioma e a folga de memória. O Xcode não é necessário.

O áudio é transcrito no próprio Mac e não é gravado. O arquivo que você salva no fim traz as frases do roteiro e os números.

## 1. Baixar

1. Entre na sua conta do GitHub e abra a [lista de pacotes](https://github.com/victorbjuliani/m3gan-os/actions/workflows/pacote.yml?query=event%3Aworkflow_dispatch+branch%3Amain+is%3Asuccess).
2. Clique na execução mais recente. No fim da página, em **Artifacts**, baixe `prova-voz.zip`. O arquivo fica disponível por 90 dias.
3. Se o navegador não abrir o zip sozinho, clique duas vezes nele. Arraste o `ProvaVoz` para a pasta Aplicativos.

## 2. Liberar a abertura

A assinatura do app é um certificado próprio do projeto, que a Apple não conhece. Por isso o macOS bloqueia a primeira abertura.

1. Clique duas vezes no `ProvaVoz` e feche o aviso, sem mover o app para o Lixo.
2. Abra o menu Apple > Ajustes do Sistema > Privacidade e Segurança e role até Segurança.
3. Clique em **Abrir Mesmo Assim** e confirme com a senha do Mac. O botão aparece por cerca de uma hora depois da tentativa de abrir.

Libere só o arquivo baixado da página do passo 1. Os pacotes das execuções [51426736294](https://github.com/victorbjuliani/m3gan-os/actions/runs/51426736294) e [51543677417](https://github.com/victorbjuliani/m3gan-os/actions/runs/51543677417) não protegiam o microfone de outros programas e foram apagados. Se você baixou um deles, não use. A Apple explica essa liberação em [Abrir apps com segurança no Mac](https://support.apple.com/pt-br/102445).

## 3. Fazer o teste

1. Quando o macOS pedir o microfone, permita. Se ele pedir também o reconhecimento de fala, permita. O app não usa nenhuma outra permissão.
2. Se aparecer **Instalar o português**, clique e espere. O macOS baixa o idioma da Apple.
3. Na aba **Transcrição**, leia as dez frases. Segure o botão, leia em voz alta e solte no fim. Depois da última, clique em **Salvar JSON**.
4. Na aba **Interrupção**, escolha **alto-falante do Mac** e deixe o volume que você usa no dia a dia. Clique em **Medir a ordem** e diga "para" quando a tela pedir. Depois clique em **Medir em silêncio** e fique em silêncio até o fim. Salve o JSON de cada rodada antes de começar a outra, com nomes diferentes.
5. Se tiver um fone, repita o passo 4 com ele.

Esc duas vezes interrompe a fala a qualquer momento. A rodada interrompida não conta.

## 4. Mandar os números

Anexe os arquivos `.json` na conversa do projeto. Se algo travar, conte em que passo parou e o que apareceu na tela.

## 5. Remover

Feche o app e cole no Terminal:

```sh
app=io.github.victorbjuliani.m3gan-os.prova-voz
tccutil reset All "$app"
defaults delete "$app"
rm -rf ~/Library/Saved\ Application\ State/"$app".savedState ~/Library/Caches/"$app"
rm -rf /Applications/ProvaVoz.app
```

A segunda linha tira todas as permissões do app. As seguintes apagam as preferências, os arquivos temporários e o app. Se o `defaults` disser que o domínio não existe, não havia nada para apagar. Falta só mover o `prova-voz.zip` para o Lixo.

O português baixado pelo macOS fica no sistema, porque outros apps também o usam.

## O que já foi conferido

| Item | Situação |
|---|---|
| O app compila, e o mesmo código abre num Mac Intel da CI | PASS em Intel |
| O pacote é só para chip Apple e tem a assinatura do projeto | PASS na CI, a cada pacote |
| Outro programa não consegue pôr código dentro do app para usar o microfone dele | PASS em Intel |
| Os comandos do passo 5 tiram as permissões, as preferências e o app | PASS em Intel |
| O pacote abre num Mac com chip Apple, depois da liberação | NOT_RUN |
| Microfone, instalação do idioma e transcrição | NOT_RUN |
| A permissão do microfone continua valendo numa versão nova do app | NOT_RUN |
