import Simulacao
import SwiftUI

/// A janela inteira: o status em cima, o que está acontecendo no meio e os botões embaixo.
struct Janela: View {
    let modelo: Modelo
    /// Trocado nos testes, para ver o que cada tecla faz.
    var aoFazer: ((Quadro.Acao) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            faixa
            ScrollViewReader { rolagem in
                ScrollView { conteudo(rolagem).padding(20).frame(maxWidth: .infinity, alignment: .leading).id("inicio") }
                    .onChange(of: modelo.quadro, initial: true) {
                        // Com muitos passos feitos, o próximo fica abaixo da janela. O resto começa em cima.
                        let noProximo = modelo.quadro?.passo != nil && modelo.feitos.count > 2
                        rolagem.scrollTo(noProximo ? "proximo" : "inicio", anchor: .top)
                    }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let previa = modelo.quadro?.previa { Text("\(Text(previa.cobertura).fontWeight(.semibold)) \(previa.semPausa)") }
                HStack(spacing: 10) { rodape }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .font(Visual.texto).background(Visual.fundo).frame(minWidth: 560, minHeight: 480)
        .disabled(modelo.abrindo)
        .onAppear { modelo.atualizarApps() }
        // A pessoa pode ter aberto ou fechado um app antes de voltar para cá.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            modelo.atualizarApps()
        }
    }

    private var faixa: some View {
        let sinal = modelo.vendoRelatorio ? .osso : modelo.quadro?.sinal ?? .osso
        let status = modelo.vendoRelatorio ? "Relatório" : modelo.quadro?.status ?? "Pronta para começar"
        return HStack {
            Text(status).font(Visual.voz(24, forte: true)).accessibilityAddTraits([.isHeader, .updatesFrequently])
            Spacer()
            if let lado = modelo.quadro?.lado { Text(lado) }
            Text("Eu não clico em nada").font(Visual.ui(13, .semibold)).padding(.horizontal, 10)
                .padding(.vertical, 4).background(Visual.preto).foregroundStyle(Visual.osso)
        }
        .padding(.horizontal, 20).padding(.vertical, 8).background(sinal.fundo).foregroundStyle(sinal.letra)
    }

    @ViewBuilder private func conteudo(_ rolagem: ScrollViewProxy) -> some View {
        if modelo.vendoRelatorio {
            let relatorio = modelo.relatorio
            VistaDoRelatorio(relatorio: relatorio, envios: modelo.envios(em: relatorio), aviso: modelo.salvamento?.texto)
        } else if let previa = modelo.quadro?.previa {
            VistaDaPrevia(previa: previa) { rolagem.scrollTo($0, anchor: .top) }
        } else if let quadro = modelo.quadro {
            VistaDoQuadro(quadro: quadro, modelo: modelo)
        } else {
            Comeco(modelo: modelo)
        }
    }

    @ViewBuilder private var rodape: some View {
        if modelo.vendoRelatorio {
            let salvo = modelo.salvamento?.certo == true
            let novo = Botao(texto: "Novo comando", principal: salvo) { fazer(.novoComando) }
            let guardar = Botao(texto: salvo ? "Salvar outra cópia…" : "Salvar relatório…", principal: !salvo, acao: salvar)
            Spacer()
            ForEach(salvo ? [guardar, novo] : [novo, guardar], id: \.texto) { $0 }
        } else if let quadro = modelo.quadro {
            if let dica = quadro.dicaDoEsc { Text(dica).foregroundStyle(.secondary) }
            Spacer()
            ForEach(Array(quadro.botoes.enumerated().reversed()), id: \.element) { posicao, botao in
                let principal = posicao == 0 && botao.acao != .parar
                Botao(
                    texto: botao.texto, principal: principal, comReturn: principal && quadro.aceitaReturn,
                    comEsc: quadro.previa != nil && botao.acao == .parar
                ) { fazer(botao.acao) }
                .disabled(modelo.segurandoOEnvio && botao.acao == .aceitarEnvio)
            }
        } else {
            Text(modelo.motivoParaEsperar ?? "").foregroundStyle(.secondary)
            Spacer()
            Botao(texto: "Começar", principal: true, comReturn: true) { fazer(.comecar) }
                .disabled(modelo.motivoParaEsperar != nil)
        }
    }

    private func salvar() {
        let painel = NSSavePanel()
        painel.nameFieldStringValue = "simulacao.json"
        if painel.runModal() == .OK, let lugar = painel.url { modelo.salvarRelatorio(em: lugar) }
    }

    private func fazer(_ acao: Quadro.Acao) {
        if let aoFazer { aoFazer(acao) } else { Task { await modelo.fazer(acao) } }
    }
}

/// O app, a chave e o comando.
private struct Comeco: View {
    @Bindable var modelo: Modelo

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 18) {
            GridRow {
                Text("App").fontWeight(.semibold)
                VStack(alignment: .leading, spacing: 5) {
                    Picker("App", selection: $modelo.app) {
                        ForEach(modelo.apps, id: \.self) { Text($0.nome).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    Text("Leio só a janela da frente deste app, em qualquer monitor.").foregroundStyle(.secondary)
                }
            }
            GridRow {
                Text("Chave do Claude").fontWeight(.semibold)
                VStack(alignment: .leading, spacing: 5) {
                    SecureField("Chave do Claude", text: $modelo.chave, prompt: Text("Cole a chave aqui")).labelsHidden()
                    Text("Fica só na memória e some quando você fecha o app.").foregroundStyle(.secondary)
                }
            }
            GridRow {
                Text("Comando").fontWeight(.semibold)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 16) {
                        // Duas colunas, como no protótipo. As duas escolhem a mesma coisa.
                        ForEach([0..<6, 6..<Modelo.comandos.count], id: \.self) { coluna in
                            Picker("Comando", selection: $modelo.caso) {
                                ForEach(coluna, id: \.self) { Text("\($0 + 1). \(Modelo.comandos[$0])").tag(Optional($0)) }
                                if coluna.lowerBound > 0 { Text("Escrever outro").tag(Int?.none) }
                            }
                            .pickerStyle(.radioGroup).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    TextField(
                        "Texto do comando", text: modelo.caso == nil ? $modelo.escrito : .constant(modelo.pedido), axis: .vertical
                    )
                    .lineLimit(2...4).disabled(modelo.caso != nil)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
    }
}
