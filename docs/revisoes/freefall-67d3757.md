# Revisão de segurança do Freefall no commit 67d3757

- Projeto: [walidboulanouar/freefall](https://github.com/walidboulanouar/freefall), licença MIT.
- Commit revisado: `67d375713405aab12cea4bc5eadab121d822af71`, de 18 de dezembro de 2026.
- Data da revisão: 22 de dezembro de 2026.
- Método: leitura do código. Nada foi executado, instalado ou testado num Mac.
- Alcance: o que roda no Mac, em `src/freefall/` e `app/Sources/`, mais os scripts que montam o app. Ficaram de fora `clients/` (Windows e Linux), `benchmarks/`, o site em `docs/` e o código das dependências.

No texto, "cérebro" é o processo Python e "app" é o programa em Swift que o inicia.

## Conclusão

O Freefall **pode ser usado como base e pode rodar com condições**.

1. O modo de simulação pode rodar num Mac pessoal depois de cumpridas as condições 1 a 9 abaixo.
2. Os modos que agem (Background e Drive) e o Live continuam bloqueados até as condições 10 a 14.

A simulação não clica nem digita, mas captura a tela e manda quadros ao provedor do modelo como nos outros modos. As condições 2 a 5 existem por causa disso.

O código não tem telemetria para os autores, guarda as chaves no Keychain e instrui o modelo a tratar texto da tela como dado. As lacunas estão nos padrões de fábrica, na trava de confirmação com a tela inteira e no que fica gravado em disco.

### Condições para a simulação

| Nº | Condição | Resolve |
|---|---|---|
| 1 | Gravar o modo `dry-run` nas preferências antes da primeira abertura e conferir o modo na tela antes de cada sessão. | A1 |
| 2 | Usar o Private mode com um único app de teste. Nunca a tela inteira. | A2, A3 |
| 3 | Fechar gerenciador de senha, banco, e-mail e conversas durante a sessão. | A2, A10 |
| 4 | Salvar no app só a chave da Anthropic. Sem chave da OpenAI, a voz e a checagem de risco não vão para uma segunda empresa. | A4 |
| 5 | Não ter `~/.config/freefall/config.toml` nem variável `FREEFALL_*` além das que o nosso pacote define. | A11 |
| 6 | Desligar a memória em Settings > Privacy. | A7 |
| 7 | Apagar `history.json` e os `brain*.log` ao fim da sessão. | A6 |
| 8 | Não registrar o MCP em nenhum cliente e encerrar o app ao fim da sessão. | A5 |
| 9 | Usar o pacote com Python embutido, assinado sempre com a mesma identidade, e não `make app`. | A12 |

### Condições para agir no Mac

| Nº | Condição | Resolve |
|---|---|---|
| 10 | Checar o risco também do nosso lado, com o nome do elemento lido no Mac e vocabulário em português. Sem nome conhecido, perguntar. | A3, A4 |
| 11 | Fechar o canal de controle local ou exigir segredo nele. | A5 |
| 12 | Recusar os modos que agem quando a escuta do Esc duplo não instalou, e definir um segundo atalho de parada. | A8 |
| 13 | Manter Drive e Live desligados e as confirmações ligadas, conferindo os três valores a cada início. | A9 |
| 14 | Pedir confirmação para abrir endereço que o usuário não citou. | A9 |

Dois pontos não estão descritos aqui porque não achamos registro público deles no projeto original. Eles foram levados ao dono deste repositório, e as condições acima já os consideram.

## Destinos de rede

Com só a chave da Anthropic salva e as condições acima, o app em uso fala com a internet num único endereço: `api.anthropic.com`.

### Modelo que planeja

O provedor recebe o último quadro em JPEG, o pedido, as últimas ações com o texto digitado, a memória, as notas do app e, com um app alvo, a lista de elementos da tela. É um envio por rodada de planejamento, e nenhum com o app parado.

| Destino | Onde | Quando |
|---|---|---|
| `api.anthropic.com` | [`config.py:48`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L48), [`anthropic.py:59`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/anthropic.py#L59) | Provedor Anthropic |
| `openrouter.ai` | [`config.py:50`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L50), [`openai_compatible.py:98`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/openai_compatible.py#L98) | Provedor OpenRouter, o padrão do cérebro ([`config.py:188`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L188)) |
| `api.openai.com` | [`config.py:47`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L47), [`openai_responses.py:57`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/openai_responses.py#L57), [`openai_realtime.py:39`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/openai_realtime.py#L39) | Provedor OpenAI |
| `generativelanguage.googleapis.com` | [`config.py:49`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L49), [`gemini.py:113`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/gemini.py#L113), [`gemini_computer_use.py:464`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/gemini_computer_use.py#L464), [`gemini_live.py:255`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/gemini_live.py#L255) | Provedor Gemini |
| `api.deepseek.com` | [`config.py:51`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L51) | Provedor DeepSeek |
| `ai-gateway.vercel.sh` | [`config.py:52`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L52), [`vercel.py:26`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/vercel.py#L26) | Provedor Vercel, só por configuração |
| Servidor local (11434, 1234, 8000) | [`config.py:53`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L53), [`config.py:54`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L54), [`config.py:55`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L55), [`config.py:56`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L56) | Ollama, LM Studio, vLLM ou compatível |
| OpenAI, pela CLI do Codex | [`chatgpt.py:393`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/chatgpt.py#L393) | Opção "ChatGPT plan". O Codex roda com ambiente reduzido e sem as chaves ([`chatgpt.py:294`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/chatgpt.py#L294)) |

### Checagem de risco e de conclusão

Recebe a ação proposta, o pedido, as últimas ações e o quadro atual. A simulação também faz essa chamada.

| Destino | Onde | Quando |
|---|---|---|
| `api.openai.com/v1/decisions` | [`config.py:189`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L189), [`openai_decisions.py:47`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/openai_decisions.py#L47) | Padrão, se houver chave da OpenAI |
| Nenhum (`local`) | [`cli.py:1702`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1702), [`cli.py:1704`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1704) | Sem essa chave, a troca é automática |
| `generativelanguage.googleapis.com` | [`gemini_decisions.py:165`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/gemini_decisions.py#L165) | Só por configuração |
| `api.typesafe.ai` ou `openrouter.ai` | [`jev.py:94`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/jev.py#L94), [`jev.py:114`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/jev.py#L114), [`jev.py:108`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/jev.py#L108) | Só por configuração |
| Servidor Nemotron próprio | [`nemotron.py:49`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/nemotron.py#L49) | Só por configuração, sem imagem |
| Qualquer provedor da tabela anterior | [`structured.py:129`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/structured.py#L129) | Com `structured:<provedor>` |

### Voz

O microfone abre só com o atalho pressionado ou com o Live ligado.

| Destino | Onde | Quando |
|---|---|---|
| `api.openai.com`, transcrição | [`config.py:255`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L255), [`stt.py:151`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/stt.py#L151) | Padrão com chave da OpenAI. Sem chave, vira `off` ([`cli.py:1722`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1722)) |
| `api.deepseek.com`, transcrição | [`stt.py:372`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/stt.py#L372) | DeepSeek planeja e não há chave da OpenAI ([`cli.py:1713`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1713)) |
| `generativelanguage.googleapis.com`, transcrição | [`stt.py:202`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/stt.py#L202) | Só por configuração |
| Endereço de `groq` ou `openai-compatible` | [`stt.py:428`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/stt.py#L428) | Só por configuração |
| `127.0.0.1:8178`, Whisper | [`config.py:59`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L59), [`stt.py:223`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/stt.py#L223) | "Voice stays on this Mac". O código recusa endereço de fora |
| Nenhum: fala da Apple no Mac | [`OnDeviceSpeech.swift:87`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/OnDeviceSpeech.swift#L87) | Último recurso, com processamento local obrigatório |
| `api.openai.com/v1/audio/speech` | [`Speech.swift:111`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Speech.swift#L111) | Texto das respostas, só com a voz "OpenAI (cloud)" escolhida |

### Live e ponteiro auxiliar

O Live vem desligado. Ligado, manda o microfone sem parar e cerca de um quadro por segundo.

| Destino | Onde | Quando |
|---|---|---|
| `generativelanguage.googleapis.com` | [`config.py:267`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L267), [`interactions.py:178`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/live/interactions.py#L178) | Live padrão |
| `api.openai.com/v1/realtime` | [`openai.py:87`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/live/openai.py#L87) | Live da OpenAI |
| `dashscope-intl.aliyuncs.com` | [`qwen.py:30`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/live/qwen.py#L30) | Só por configuração. O app não oferece ([`Protocol.swift:144`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Protocol.swift#L144)) |
| `generativelanguage.googleapis.com` | [`config.py:268`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L268), [`resolve.py:234`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/live/resolve.py#L234) | Quadro para localizar um alvo no Live |
| Servidor Dexter configurado | [`dexter.py:226`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/point/dexter.py#L226), [`config.py:242`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L242) | Desligado de fábrica, só no Private mode |

### Outros destinos

| Destino | Onde | O que vai |
|---|---|---|
| API do provedor escolhido | [`KeyCheck.swift:103`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/KeyCheck.swift#L103) | A chave colada, para validar, na abertura guiada |
| `api.github.com` e `github.com` | [`update.py:89`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/update.py#L89), [`update.py:90`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/update.py#L90) | Nada identificável. Hoje não acontece: veja o atualizador |
| `huggingface.co` e o servidor para onde ele redireciona | [`local_speech.py:293`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/local_speech.py#L293), [`local_speech.py:257`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/local_speech.py#L257) | Pedido do modelo de fala, com SHA-256 conferido. Só quando o usuário baixa |
| Catálogo em `openrouter.ai` ou `ai-gateway.vercel.sh` | [`catalog.py:154`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/catalog.py#L154), [`openrouter.py:81`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/openrouter.py#L81) | Pedido sem chave, pela linha de comando |
| Provedores configurados | [`cli.py:298`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L298) | Mensagem de teste do `freefall doctor --ping` |
| `127.0.0.1:11434` | [`AppState+FirstModel.swift:64`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState+FirstModel.swift#L64) | Lista de modelos do Ollama, sem proxy |
| `127.0.0.1:8765` | [`Protocol.swift:711`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Protocol.swift#L711), [`BrainProcess.swift:208`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/BrainProcess.swift#L208) | Conversa entre app e cérebro |

Quatro saídas são indiretas:

- O modelo pode escrever `open "https://…"`, e o navegador padrão abre a página ([`Executor.swift:725`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Executor.swift#L725)). O app aceita só `http`, `https` e `mailto`, até 200 caracteres ([`OpenTarget.swift:26`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/OpenTarget.swift#L26), [`OpenTarget.swift:27`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/OpenTarget.swift#L27)).
- O app executa `codex`, `claude` e `agy` para saber se há conta conectada, na abertura guiada e no menu ([`AgentAccounts.swift:29`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/AgentAccounts.swift#L29), [`AgentAccounts.swift:30`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/AgentAccounts.swift#L30)). O que essas ferramentas mandam fica fora desta revisão.
- Fora do `127.0.0.1`, as conexões seguem o proxy do sistema ([`_http.py:57`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/_http.py#L57), [`config.py:151`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L151)).
- Variável ou arquivo de configuração troca o endereço de qualquer provedor ([`config.py:335`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L335), [`config.py:74`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L74)). O código exige HTTPS fora do Mac ([`config.py:172`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L172)).

Na montagem do pacote, os scripts baixam o Python embutido do GitHub e as dependências do PyPI, ambos com hash fixo ([`dmg_brain.py:51`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/scripts/dmg_brain.py#L51), [`dmg_brain.py:60`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/scripts/dmg_brain.py#L60), [`dmg_brain.py:436`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/scripts/dmg_brain.py#L436)).

## O que fica gravado no disco

"Não definida" quer dizer que o código não pede um modo e vale o padrão do macOS.

| Caminho | Conteúdo | Permissão no código |
|---|---|---|
| `~/Library/Application Support/Freefall/history.json` | Até 200 tarefas: pedido, notas e cada ação, com o texto digitado ([`AppState.swift:35`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L35), [`AppState.swift:82`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L82), [`AppState.swift:1566`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L1566)) | Não definida |
| `~/.freefall/memory.json` | 12 tarefas e 12 preferências, em texto ([`Memory.swift:27`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L27), [`Memory.swift:28`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L28)) | 0600, pasta 0700 ([`Memory.swift:90`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L90)) |
| `~/.freefall/app-notes.json` e `.lock` | Notas por app escritas pelo usuário | 0600 ([`app_notes.py:188`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/app_notes.py#L188), [`app_notes.py:211`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/app_notes.py#L211)) |
| `~/.freefall/control-<porta>.sock` | Canal de controle | Pasta 0700 ([`server/__init__.py:35`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L35)) |
| `~/.freefall/acting.lock` | Vazio, trava de execução | 0600 ([`acting.py:88`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/acting.py#L88)) |
| `~/.freefall/chatgpt-workdir/` | Pasta vazia para o Codex | 0700 ([`chatgpt.py:779`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/chatgpt.py#L779)) |
| `~/.freefall/catalog/*.json` | Lista pública de modelos, pela linha de comando | Arquivo temporário renomeado, pasta não definida ([`catalog.py:209`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/catalog.py#L209)) |
| `~/.freefall/tasks.sqlite` | Pedidos e notas do `freefall run` ([`cli.py:986`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L986)) | Pasta 0700, arquivo não definida |
| `runs/*.jsonl` | Contexto enviado, resposta do modelo e texto digitado. Sempre no `freefall run` ([`cli.py:917`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L917)). No app, só com `log_sessions` ([`config.py:290`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L290)) | 0600 ([`telemetry.py:35`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/telemetry.py#L35)) |
| `~/Library/Logs/Freefall/brain.log` e três anteriores | Saída do cérebro: erros, estado das tarefas, motivo da falha na fala | 0600 ([`BrainLogs.swift:37`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/BrainLogs.swift#L37)) |
| `~/Library/Application Support/Freefall/readiness.json` | Permissões, provedor e se há chave salva | 0600 ([`InputReadiness.swift:191`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/InputReadiness.swift#L191)) |
| `…/Freefall/manual-accessibility.json` | Processos com acessibilidade ligada pelo app | Não definida ([`SecureFieldMask.swift:940`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L940)) |
| `…/Freefall/brain.json` | Caminho do Python, gravado pelo `install.sh` ([`install.sh:88`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/scripts/install.sh#L88)) | Não definida |
| `…/Freefall/Updates/`, `Freefall-previous.app`, `update-state.json` | Atualização baixada, versão anterior e estado | 0700 na pasta, 0600 no estado ([`UpdateInstall.swift:215`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/UpdateInstall.swift#L215), [`UpdateInstall.swift:344`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/UpdateInstall.swift#L344)) |
| `…/Freefall/models/` | Modelos de fala baixados ([`local_speech.py:182`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/audio/local_speech.py#L182)) | Pasta não definida |
| Preferências do app (UserDefaults) | Modo, provedor, modelo, atalhos, empresas aceitas | Padrão do macOS |
| Keychain de login | Chaves de API | Controle do Keychain |
| Log do sistema | Conexão, falha de captura, app que bloqueou um clique ([`AppState.swift:1026`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L1026)) | Padrão do macOS |

Quadros e áudio não vão para o disco no uso normal. O cérebro guarda os últimos 8 quadros em memória ([`config.py:198`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L198)), e o app guarda o último áudio até o próximo uso do atalho ([`ClientSession.swift:522`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/ClientSession.swift#L522)).

As pastas `~/.freefall` e `Application Support/Freefall` estão fixas no código ([`Memory.swift:37`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L37), [`AppState.swift:1556`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L1556), [`server/__init__.py:31`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L31)). Mudar só o identificador do app não as separa de um Freefall já instalado.

## Chave de API

1. O usuário cola a chave no app, que a grava no Keychain de login, no serviço `ai.freefall.app` ([`KeychainWrite.swift:17`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/KeychainWrite.swift#L17), [`KeychainWrite.swift:20`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/KeychainWrite.swift#L20)). A variável `FREEFALL_KEYCHAIN_SERVICE` troca o nome do serviço.
2. Ao iniciar o cérebro, o app lê só as chaves do provedor escolhido, do Live e da OpenAI ([`BrainLaunch.swift:70`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/BrainLaunch.swift#L70)).
3. A entrega é por variável de ambiente do processo filho. O app retira antes toda variável `*_API_KEY` herdada ([`BrainLaunch.swift:101`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/BrainLaunch.swift#L101), [`BrainProcess.swift:246`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/BrainProcess.swift#L246)). A chave não vai em argumento, arquivo nem WebSocket.
4. O cérebro lê a variável na hora do uso e a manda no cabeçalho da chamada ([`config.py:311`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L311), [`anthropic.py:56`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/providers/anthropic.py#L56)).
5. Mensagens de erro passam por um filtro que apaga chaves conhecidas ([`redact.py:155`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/redact.py#L155)).
6. O cérebro encerra quando o app fecha, mesmo numa queda ([`cli.py:1786`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1786)).

A chave fica no ambiente do processo enquanto ele vive. Esse é um limite do desenho, e um limite de gasto na conta do provedor reduz o dano de um vazamento.

## Servidor local e MCP

| Porta de entrada | Quem alcança | Autenticação |
|---|---|---|
| WebSocket `127.0.0.1:8765`, cérebro iniciado pelo app | Processos do Mac | HMAC com segredo de 32 bytes criado a cada início. Sem a prova, a sessão é recusada ([`server/__init__.py:121`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L121), [`server/__init__.py:148`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L148)). O app também exige a prova do cérebro ([`ClientSession.swift:377`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/ClientSession.swift#L377)) |
| WebSocket com cérebro iniciado à mão | Processos do Mac | Nenhuma. O cliente só pode deixar as regras mais rígidas ([`session.py:484`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L484), [`session.py:1444`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L1444)) |
| Página web no navegador | Ninguém | Conexão com cabeçalho `Origin` é recusada ([`server/__init__.py:291`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L291)) |
| Canal de controle, socket Unix | Processos do mesmo usuário | Só a pasta 0700. No Windows o canal pede segredo, no Mac não ([`server/__init__.py:194`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L194), [`server/__init__.py:295`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L295)) |
| MCP por stdio | O programa que o iniciou | Nenhuma. Usa o canal de controle ([`mcp/__init__.py:87`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/mcp/__init__.py#L87)) |
| MCP por HTTP, porta 8766 | Processos do Mac com o segredo | `Bearer` de 32 caracteres ou mais, só em `127.0.0.1` ([`mcp/__init__.py:27`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/mcp/__init__.py#L27), [`mcp/__init__.py:213`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/mcp/__init__.py#L213)) |

O app não inicia o MCP. Sem app conectado, o MCP captura a tela por conta própria com a permissão do terminal e fica preso à simulação ([`mcp/__init__.py:110`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/mcp/__init__.py#L110)).

Se a porta 8765 estiver ocupada por outro programa, o app usa uma das dez seguintes ([`BrainProcess.swift:38`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/BrainProcess.swift#L38)). O `freefall serve` aceita outro `--host` sem aviso ([`cli.py:1549`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1549)). O nosso pacote não deve expor essa opção.

## Atualizador e memória

O atualizador procura versões no GitHub, confere uma assinatura Ed25519 e o SHA-256, verifica a assinatura do app e troca o programa depois de duas confirmações ([`update.py:279`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/update.py#L279), [`UpdateInstall.swift:88`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/UpdateInstall.swift#L88), [`UpdateController.swift:222`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/UpdateController.swift#L222)). Neste commit ele está inerte: a lista de chaves públicas vem vazia, e sem chave ele nem consulta o GitHub ([`update_keys.json:3`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/update_keys.json#L3), [`update.py:419`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/update.py#L419)).

Para manter desligado: "Check for updates once a day" desmarcado, que é o padrão ([`AppState.swift:512`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L512)), e `update_keys.json` vazio na nossa cópia. O item de menu continua visível e só informa que não há chave.

A memória guarda os pedidos feitos pelo usuário e frases como "always…" ou "I prefer…", e manda até 1.500 caracteres ao modelo em cada pedido ([`Memory.swift:30`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L30), [`Memory.swift:105`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L105)). Vem ligada ([`Companion.swift:17`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Companion.swift#L17)). O texto entra no prompt marcado como dado não confiável ([`session.py:76`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L76)).

Para desligar: Settings > Privacy > "Remember my recent tasks and preferences". Isso também apaga o contexto das tarefas anteriores no cérebro ([`session.py:858`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L858)), mas não apaga o arquivo, que sai com "Clear memory". As notas por app são outra função, desligada com `app_notes = false` ([`config.py:295`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L295)).

## Como a captura trata dados sensíveis

- Campo de senha em foco: coberto de preto antes da compressão. Se o app não consegue saber se o foco é uma senha, ou está sem a permissão de Acessibilidade, nenhum quadro sai ([`SecureFieldMask.swift:97`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L97), [`SecureFieldMask.swift:107`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L107), [`Capture.swift:633`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Capture.swift#L633)).
- Outros campos de senha: melhor esforço, com varredura a cada 0,5 segundo e limite de 1.500 elementos ([`SecureFieldMask.swift:82`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L82), [`SecureFieldMask.swift:754`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L754)). O projeto declara que o caminho do Chrome ainda não foi conferido num Mac de verdade ([`SECURITY.md:14`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/SECURITY.md#L14)).
- Valor do campo de senha: não é lido nem listado ([`AX.swift:178`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/AX.swift#L178), [`LiveSupport.swift:81`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/LiveSupport.swift#L81)).
- Gerenciador de senha: sem tratamento próprio. Senha revelada, código de acesso e anotação aparecem como texto comum. A lista de apps excluídos só vale na captura da linha de comando ([`session.py:1724`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L1724)).
- App fora do alvo: no Private mode, o quadro mostra só as janelas do processo escolhido, e para se ele fechar ([`Capture.swift:233`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Capture.swift#L233), [`Capture.swift:625`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Capture.swift#L625), [`Capture.swift:646`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Capture.swift#L646)). Com a tela inteira, todas as janelas do monitor entram, menos as do Freefall ([`Capture.swift:426`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Capture.swift#L426)).
- Teclas: a escuta só observa e guarda o código da tecla, sem gravar ([`InputTap.swift:90`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/InputTap.swift#L90), [`InputTap.swift:44`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/InputTap.swift#L44)).

## Quando texto da tela pode virar ação sem confirmação

O prompt diz que texto da tela é dado e nunca ordem ([`prompt.py:75`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/brain/prompt.py#L75)), mas isso depende de o modelo obedecer. As travas em código são estas:

- Só pedem confirmação envio, exclusão, pagamento, credencial e fechar app ou janela. Abrir página, digitar em campo comum, editar, salvar, arrastar, copiar e colar contam como risco baixo na própria pergunta feita ao verificador ([`base.py:122`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/base.py#L122), [`base.py:125`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/base.py#L125)).
- Botão com nome de risco sempre pergunta, mas o nome só é conhecido com um app alvo ([`gate.py:22`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L22), [`session.py:1008`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L1008)). Com a tela inteira, vale só a nota do verificador (A3).
- Return pergunta quando o foco é desconhecido ou o campo pode enviar ([`gate.py:2200`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L2200), [`gate.py:2213`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L2213)).
- Comando de terminal perigoso é negado por lista ([`gate.py:192`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L192)).
- Confirmação sem resposta conta como não ([`BuddyModel.swift:389`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/UI/BuddyModel.swift#L389)). O app ignora aprovação nos primeiros 0,5 segundo ou vinda de entrada dele mesmo ([`BuddyModel.swift:171`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/UI/BuddyModel.swift#L171), [`BuddyModel.swift:203`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/UI/BuddyModel.swift#L203)).

Na simulação nada disso chega ao Mac: o executor registra os eventos sem enviar ([`Executor.swift:214`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Executor.swift#L214), [`Executor.swift:799`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Executor.swift#L799), [`Executor.swift:923`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/Executor.swift#L923)), e a sessão não aceita trocar para um modo que age ([`Protocol.swift:128`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Protocol.swift#L128), [`session.py:439`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/session.py#L439)).

## Achados

Toda correção abaixo fica no nosso lado, sem editar o Freefall.

| Nº | Gravidade | Achado | Evidência | Correção proposta |
|---|---|---|---|---|
| A1 | Média | O app abre em Background, que age, e não em simulação. | [`AppState.swift:465`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L465) | Gravar `mode = dry-run` nas preferências do pacote e conferir no início. |
| A2 | Alta | A captura padrão é a tela inteira, e o app não tem lista de apps proibidos. Pedido aberto no projeto: [#150](https://github.com/walidboulanouar/freefall/issues/150). | [`CapturePlan.swift:11`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/CapturePlan.swift#L11) | Private mode com um app. Nosso lado recusa sessão de tela inteira. |
| A3 | Alta | Com a tela inteira, clique por coordenada não tem a trava pelo nome do botão, e a confirmação mostra só a coordenada. | [`gate.py:22`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L22), [`commands.py:192`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/commands.py#L192) | Ler no Mac o elemento sob o ponto e aplicar a nossa trava antes do clique. |
| A4 | Alta | Sem chave da OpenAI, o verificador vira uma lista de palavras. Em português ela cobre poucos verbos, e o clique por coordenada é julgado pelo texto do pedido. Caso relacionado: [#1573](https://github.com/walidboulanouar/freefall/issues/1573). | [`cli.py:1704`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/cli.py#L1704), [`local.py:72`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/decide/local.py#L72), [`gate.py:2154`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L2154) | `FREEFALL_DECIDER=structured:anthropic:<modelo>` e vocabulário próprio em português, com teste. Passados 2,5 segundos sem resposta, o Freefall volta à lista de palavras ([`config.py:215`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L215)), então meça o tempo. |
| A5 | Alta | O canal de controle aceita qualquer processo do mesmo usuário e opera a sessão aberta do app, com as mesmas travas. O projeto publica um script de exemplo. | [`server/__init__.py:203`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/server/__init__.py#L203), [`brain_ctl.py:7`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/scripts/brain_ctl.py#L7) | Iniciar o cérebro por um módulo nosso que não abra o canal ou exija segredo. |
| A6 | Média | O histórico grava o texto digitado e não pode ser desligado nas opções. | [`AppState.swift:1554`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L1554), [`AppState.swift:1529`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L1529) | Apagar ao fim da sessão e criar a pasta com 0700 antes do primeiro uso. |
| A7 | Média | A memória vem ligada, e o filtro de segredos só conhece palavras em inglês. Uma frase com "senha" pode ser guardada e reenviada. | [`Memory.swift:122`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Memory.swift#L122) | Desligar. O nosso registro local usa filtro em português. |
| A8 | Média | Se a escuta de teclas não instala, o Esc duplo deixa de funcionar e a sessão continua, exceto em Drive. Só o log avisa. | [`ClientSession.swift:302`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/ClientSession.swift#L302) | Conferir a escuta no início, recusar agir sem ela e definir o atalho extra ([`Companion.swift:10`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Companion.swift#L10)). |
| A9 | Média | Uma opção desliga as confirmações de envio, exclusão, pagamento e senha. Drive e Live também se ligam nas opções. Abrir endereço não pergunta. | [`gate.py:2264`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/safety/gate.py#L2264), [`AppState.swift:179`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallApp/AppState.swift#L179) | Conferir os valores a cada início e confirmar endereço novo do nosso lado. |
| A10 | Média | A máscara cobre campo de senha, e não segredo em texto comum. | [`SecureFieldMask.swift:24`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L24) | Sessão de teste com dados sintéticos e um só app. |
| A11 | Baixa | Configuração externa troca o endereço do provedor, e o aviso ao usuário continua com o nome da empresa. | [`config.py:335`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/src/freefall/config.py#L335), [`Disclosure.swift:114`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/Disclosure.swift#L114) | Ambiente limpo no pacote e recusa de iniciar se houver configuração não prevista. |
| A12 | Baixa | Sem Python embutido, o app executa o Python indicado em `brain.json`. Assinatura ad-hoc desliga a validação de bibliotecas do cérebro. | [`BrainLaunch.swift:434`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/BrainLaunch.swift#L434), [`BrainLaunch.swift:439`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallCore/BrainLaunch.swift#L439), [`dmg_brain.py:647`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/scripts/dmg_brain.py#L647) | Pacote com Python embutido e identidade fixa. |
| A13 | Baixa | Durante a captura, inclusive na simulação, o app liga `AXManualAccessibility` em navegadores Chromium e apps Electron, e desfaz ao sair. | [`SecureFieldMask.swift:901`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L901), [`SecureFieldMask.swift:915`](https://github.com/walidboulanouar/freefall/blob/67d375713405aab12cea4bc5eadab121d822af71/app/Sources/FreefallClient/SecureFieldMask.swift#L915) | Aceitar e avisar no roteiro da sessão. |

## O que falta provar no Mac

Esta revisão não confirma comportamento em execução. Na primeira sessão, com dados sintéticos, registre:

- a máscara de senha no Safari e no Chrome;
- os destinos de rede vistos por um monitor de conexões, contra a lista acima;
- o Esc duplo e o atalho extra em cada modo;
- a permissão real de `history.json`;
- a simulação sem nenhum clique ou tecla enviados.

Outra versão do Freefall pede nova revisão do que mudou.
