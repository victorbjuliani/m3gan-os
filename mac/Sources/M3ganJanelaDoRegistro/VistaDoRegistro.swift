#if canImport(AppKit)
    import AppKit
    import M3ganRegistro
    import SwiftUI

    /// Avisa o SwiftUI quando a janela do registro muda.
    @MainActor
    final class Observada: ObservableObject {
        let janela: JanelaDoRegistro

        init(_ janela: JanelaDoRegistro) {
            self.janela = janela
            janela.aoMudar = { [weak self] in self?.objectWillChange.send() }
        }
    }

    /// O desenho da janela do registro. O que ela diz e faz vem de `JanelaDoRegistro`.
    public struct VistaDoRegistro: View {
        public enum Salvou: Sendable { case em(String), falhou, desistiu }

        @StateObject private var observada: Observada
        /// Pergunta à pessoa onde salvar a cópia e grava. Se ela desistir, nada aparece.
        private let salva: @MainActor (String) -> Salvou

        public init(_ janela: JanelaDoRegistro, salva: @escaping @MainActor (String) -> Salvou) {
            _observada = StateObject(wrappedValue: Observada(janela))
            self.salva = salva
        }

        private var janela: JanelaDoRegistro { observada.janela }

        public var body: some View {
            VStack(spacing: 0) {
                faixa
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let recado = janela.recado { aviso(recado) }
                        if let pausa = janela.pausa { Text(pausa).frame(maxWidth: 600, alignment: .leading) }
                        if janela.quadro == nil || janela.buscaVazia { barra }
                        if let quadro = janela.quadro { mostra(quadro) } else { lista }
                        if let quadro = janela.quadro, janela.buscaVazia {
                            Button(quadro.sim) { janela.busca = "" }.buttonStyle(Botao())
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                rodape
            }
            .font(.system(size: 14))
            .foregroundStyle(Tom.tinta)
            .background(Tom.janela)
            .disabled(janela.ocupada)
        }

        private var faixa: some View {
            let faixa = janela.faixa
            return HStack {
                Text(faixa.titulo).font(.titulo(24, forte: true)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(faixa.resumo).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .foregroundStyle(Tom.letra(faixa.sinal))
            .background(Tom.fundo(faixa.sinal))
        }

        private func aviso(_ aviso: JanelaDoRegistro.Aviso) -> some View {
            Text(aviso.texto)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: 608, alignment: .leading)
                .background(Tom.campo)
                .border(aviso.falhou ? Tom.fundo(.vermelho) : Tom.borda, width: aviso.falhou ? 2 : 1)
        }

        private func negrito(_ texto: String) -> Text {
            Text((try? AttributedString(markdown: texto)) ?? AttributedString(texto))
        }

        private func mostra(_ quadro: JanelaDoRegistro.Quadro) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                if !quadro.titulo.isEmpty {
                    Text(quadro.titulo).font(.titulo(30)).accessibilityAddTraits(.isHeader)
                }
                ForEach(quadro.paragrafos, id: \.self) { negrito($0) }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(quadro.pontos, id: \.self) { ponto in
                        risco
                        negrito(ponto).padding(.vertical, 9)
                    }
                    if !quadro.pontos.isEmpty { risco }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 608, alignment: .leading)
        }

        private var risco: some View { Tom.linha.frame(height: 1) }

        private var barra: some View {
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Buscar nos pedidos").fontWeight(.semibold).accessibilityHidden(true)
                    TextField("", text: Binding { janela.busca } set: { janela.busca = $0 })
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(minHeight: 36)
                        .background(Tom.campo, in: .rect(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Tom.borda))
                        .accessibilityLabel("Buscar nos pedidos")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Guardar cada pedido por").fontWeight(.semibold).accessibilityHidden(true)
                    Picker("Guardar cada pedido por", selection: prazo) {
                        ForEach(janela.prazos, id: \.dias) { Text($0.nome).tag($0.dias) }
                    }
                    .labelsHidden().frame(width: 170, height: 36, alignment: .leading)
                }
            }
        }

        private var prazo: Binding<Int> {
            Binding { janela.registro.prazo } set: { dias in
                if dias != janela.registro.prazo { faz { await janela.pede(.prazo(dias)) } }
            }
        }

        private var lista: some View {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(janela.dias, id: \.titulo) { dia in
                    VStack(alignment: .leading, spacing: 0) {
                        secao(dia.titulo)
                        Tom.tinta.frame(height: 2).padding(.top, 6)
                        ForEach(dia.pedidos) { pedido in
                            item(pedido)
                            risco
                        }
                    }
                }
                if !janela.meses.isEmpty { totais }
            }
        }

        private func secao(_ titulo: String) -> some View {
            Text(titulo).font(.titulo(22)).accessibilityAddTraits(.isHeader)
        }

        private func item(_ pedido: Pedido) -> some View {
            let aberto = janela.aberto == pedido.id
            return VStack(alignment: .leading, spacing: 0) {
                Button { janela.abre(pedido.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(janela.hora(pedido)).monospacedDigit().foregroundStyle(Tom.apoio)
                            .frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            marcado(pedido.texto).fontWeight(.semibold)
                            Text(janela.resumo(pedido)).foregroundStyle(Tom.apoio)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: aberto ? "chevron.down" : "chevron.right")
                            .foregroundStyle(Tom.apoio).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 11).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(aberto ? "Aberto" : "Fechado")
                if aberto { detalhes(pedido).padding(.leading, 64).padding([.trailing, .bottom], 16) }
            }
            .background(aberto ? Tom.campo : .clear)
            .border(aberto ? borda(pedido) : .clear, width: 3)
            .padding(.vertical, aberto ? 10 : 0)
        }

        private func borda(_ pedido: Pedido) -> Color {
            janela.pergunta == .apagar(pedido.id) ? Tom.fundo(.vermelho) : Tom.tinta
        }

        /// O texto com a marca do que foi escondido em destaque, em fundo escuro.
        private func marcado(_ texto: String) -> Text {
            var inteiro = AttributedString(texto)
            while let lugar = inteiro.range(of: JanelaDoRegistro.marca) {
                var marca = AttributedString(" oculto ")
                marca.backgroundColor = Tom.tinta
                marca.foregroundColor = Tom.janela
                inteiro.replaceSubrange(lugar, with: marca)
            }
            return Text(inteiro)
        }

        private func detalhes(_ pedido: Pedido) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    ForEach(janela.detalhes(pedido), id: \.nome) { linha in
                        risco
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(linha.nome).foregroundStyle(Tom.apoio)
                                .frame(width: 120, alignment: .leading)
                            Text(linha.valor).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 6).accessibilityElement(children: .combine)
                    }
                }
                if let marca = janela.explicacaoDaMarca(pedido) {
                    Text(marca).foregroundStyle(Tom.apoio)
                }
                if janela.pergunta == .apagar(pedido.id) {
                    negrito(JanelaDoRegistro.perguntaDeApagarUm)
                    HStack(spacing: 10) {
                        Button("Apagar") { confirma() }.buttonStyle(Botao(apaga: true))
                        nao("Não apagar")
                    }
                } else {
                    Button("Apagar este pedido…") { faz { await janela.pede(.apagar(pedido.id)) } }
                        .buttonStyle(Botao())
                }
            }
        }

        private var totais: some View {
            VStack(alignment: .leading, spacing: 8) {
                secao("Depois do prazo")
                Text(janela.explicacaoDosTotais).foregroundStyle(Tom.apoio)
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    linha("Mês", ["Pedidos", "Passos", "Tempo", "Custo"]).foregroundStyle(Tom.apoio)
                    ForEach(janela.meses, id: \.nome) { mes in
                        risco
                        linha(mes.nome, [mes.pedidos, mes.passos, mes.tempo, mes.custo])
                    }
                    risco
                }
                .monospacedDigit()
            }
        }

        private func linha(_ nome: String, _ valores: [String]) -> some View {
            GridRow {
                Text(nome).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(valores.enumerated()), id: \.offset) {
                    Text($0.element).multilineTextAlignment(.trailing)
                        .frame(minWidth: 84, alignment: .trailing)
                }
            }
        }

        /// Os botões de baixo: os da pergunta ou, com a lista à vista, os do registro.
        @ViewBuilder private var rodape: some View {
            let quadro = janela.buscaVazia ? nil : janela.quadro
            let lista = quadro?.sim.isEmpty != false && janela.tela == .aberta
            if lista || quadro?.sim.isEmpty == false {
                risco
                HStack(spacing: 10) {
                    if lista { Text(JanelaDoRegistro.soNesteMac).foregroundStyle(Tom.apoio) }
                    Spacer()
                    if let quadro, !quadro.sim.isEmpty {
                        if !quadro.nao.isEmpty { nao(quadro.nao) }
                        Button(quadro.sim) { sim() }.buttonStyle(Botao(apaga: quadro.apaga))
                    } else if lista {
                        if !janela.vazia {
                            Button("Apagar tudo…") { faz { await janela.pede(.apagarTudo) } }
                            Button("Exportar…") { faz { await janela.pede(.exportar) } }
                        }
                        if janela.registro.pausado {
                            Button("Voltar a guardar") { faz { await janela.voltaAGuardar() } }
                        } else {
                            Button("Pausar o registro") { faz { await janela.pausa() } }
                        }
                    }
                }
                .buttonStyle(Botao())
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }

        /// Esc é sempre o não. Return não responde nada: nenhum botão é o padrão.
        private func nao(_ texto: String) -> some View {
            Button(texto) { faz { await janela.desiste() } }
                .buttonStyle(Botao()).keyboardShortcut(.cancelAction)
        }

        private func sim() {
            if janela.tela == .aberta { confirma() } else { faz { await janela.atualiza() } }
        }

        private func confirma() {
            faz {
                guard let copia = await janela.confirma() else { return }
                switch salva(copia) {
                case .em(let arquivo): janela.salvou(arquivo)
                case .falhou: janela.salvou(nil)
                case .desistiu: break
                }
            }
        }

        private func faz(_ acao: @escaping @MainActor () async -> Void) { Task { await acao() } }
    }
#endif
