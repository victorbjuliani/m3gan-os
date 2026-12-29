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

    extension JanelaDoRegistro {
        /// O botão do sim. Na primeira vez, o sim e o não têm o mesmo peso.
        var pesoDoSim: Botao.Peso {
            quadro?.apaga == true ? .apaga : pergunta == .primeiraVez ? .leve : .cheio
        }
    }

    /// O desenho da janela do registro. O que ela diz e faz vem de `JanelaDoRegistro`.
    public struct VistaDoRegistro: View {
        public enum Salvou: Equatable, Sendable { case em(String), falhou, desistiu }

        enum Resposta { case sim, nao }
        enum Foco: Hashable { case faixa, titulo, busca, nao, pede }

        @StateObject private var observada: Observada
        @FocusState private var foco: Foco?
        @AccessibilityFocusState private var lido: Foco?
        @State private var antes: Momento
        /// O botão que respondeu à pergunta. `nil` se ela acabou por outro caminho.
        @State private var resposta: Resposta?
        /// Quando os botões que estão na tela chegaram, ou a conta da pergunta mudou.
        @State private var trocou = -TimeInterval.infinity
        /// Quando o botão da pausa apareceu, trocou de nome ou saiu de baixo do painel de salvar.
        @State private var chegou = -TimeInterval.infinity
        /// O segundo toque de um clique duplo não responde à pergunta que o primeiro abriu, não volta a
        /// guardar nem pausa.
        var cliqueDuplo = NSEvent.doubleClickInterval
        /// Só avança, ao contrário da hora do dia. Nos testes, quem o avança é o teste.
        var relogio: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        /// Por onde os testes veem para onde o VoiceOver vai.
        var voz: @MainActor (Foco?) -> Foco? = { $0 }
        /// Fala com quem usa o VoiceOver, sem mexer no foco.
        private let anuncia: @MainActor (String) -> Void
        /// Pergunta à pessoa onde salvar a cópia e grava. Se ela desistir, nada aparece.
        private let salva: @MainActor (String) async -> Salvou

        public init(
            _ janela: JanelaDoRegistro, anuncia: @escaping @MainActor (String) -> Void = Self.anuncia,
            salva: @escaping @MainActor (String) async -> Salvou
        ) {
            _observada = StateObject(wrappedValue: Observada(janela))
            _antes = State(initialValue: Self.momento(janela))
            (self.anuncia, self.salva) = (anuncia, salva)
        }

        public static func anuncia(_ texto: String) {
            NSAccessibility.post(
                element: NSApplication.shared.mainWindow ?? NSApplication.shared,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: texto, .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
        }

        private var janela: JanelaDoRegistro { observada.janela }

        public var body: some View {
            VStack(spacing: 0) {
                faixa
                // Fora da rolagem, para aparecer mesmo com a lista no fim.
                if let recado = janela.recado { aviso(recado) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let pausa = janela.pausa { Text(pausa).frame(maxWidth: 600, alignment: .leading) }
                        if janela.quadro == nil || janela.buscaVazia { barra }
                        if let quadro = janela.quadro { mostra(quadro) } else { lista }
                        if let quadro = janela.quadro, janela.buscaVazia {
                            Button(quadro.sim) { (janela.busca, foco, lido) = ("", .busca, voz(.busca)) }
                                .buttonStyle(Botao())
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
            .onChange(of: Self.momento(janela)) { segue($0) }
            .onChange(of: janela.registro.pausado) { _ in chegou = agora }
            // O painel some antes de a cópia estar gravada, e deixa os botões embaixo do cursor.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) {
                _ in chegou = agora
            }
            .onChange(of: janela.faixa.titulo) { anuncia($0) }
            .onChange(of: janela.aviso?.texto) { if let texto = $0 { anuncia(texto) } }
            .onChange(of: janela.registro.falhas) { _ in
                if janela.aviso == nil, let recado = janela.recado { anuncia(recado.texto) }
            }
        }

        /// O que decide o que está na tela.
        struct Momento: Equatable {
            let tela: JanelaDoRegistro.Tela
            let pergunta: JanelaDoRegistro.Pergunta?
        }

        private static func momento(_ janela: JanelaDoRegistro) -> Momento {
            Momento(tela: janela.tela, pergunta: janela.pergunta)
        }

        /// Com a pergunta de apagar um, a lista e os botões dela continuam na tela.
        private static func temPausa(_ em: Momento) -> Bool {
            guard em.tela == .aberta else { return false }
            if case .apagar = em.pergunta { return true }
            return em.pergunta == nil
        }

        private func segue(_ novo: Momento) {
            if let novos = Self.focos(de: antes, para: novo, por: resposta) { leva(novos) }
            trocou = agora
            if Self.temPausa(novo), !Self.temPausa(antes) { chegou = agora }
            antes = novo
        }

        /// Só depois de a vista trocar os botões. Sem a navegação por teclado ligada no Mac, botão
        /// não recebe foco, e ele cairia no campo da busca.
        private func leva(_ novos: (teclado: Foco, voz: Foco)) {
            Task { @MainActor in
                if temTeclado { foco = novos.teclado }
                lido = voz(novos.voz)
            }
        }

        /// Para onde vão o teclado e o VoiceOver. `nil` deixa os dois onde estão: a pessoa foi para
        /// outro pedido, para outro botão ou para a busca.
        static func focos(
            de antes: Momento, para agora: Momento, por resposta: Resposta?
        ) -> (Foco, Foco)? {
            if antes.pergunta == agora.pergunta {
                return agora.pergunta == nil ? (.faixa, .faixa) : (.titulo, .titulo)
            }
            return switch (antes.pergunta, agora.pergunta, resposta) {
            case (_, .apagar, _): (.nao, .nao)
            // Aqui o não é gravado, e o teclado não começa em nenhuma das respostas.
            case (_, .primeiraVez, _): (.titulo, .titulo)
            case (_, .some, _): (.nao, .titulo)
            case (.apagar, nil, .nao): (.pede, .pede)
            case (_, nil, .some), (.primeiraVez, nil, _): (.faixa, .faixa)
            default: antes.tela == agora.tela ? nil : (.faixa, .faixa)
            }
        }

        private var temTeclado: Bool { NSApplication.shared.isFullKeyboardAccessEnabled }

        private var faixa: some View {
            let faixa = janela.faixa
            return HStack {
                Text(faixa.titulo).font(.titulo(24, forte: true)).accessibilityAddTraits(.isHeader)
                    .focusable(temTeclado).focused($foco, equals: .faixa)
                    .accessibilityFocused($lido, equals: .faixa)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], 20)
        }

        private func negrito(_ texto: String) -> Text {
            Text((try? AttributedString(markdown: texto)) ?? AttributedString(texto))
        }

        private func mostra(_ quadro: JanelaDoRegistro.Quadro) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                if !quadro.titulo.isEmpty {
                    Text(quadro.titulo).font(.titulo(30)).accessibilityAddTraits(.isHeader)
                        .focusable(temTeclado).focused($foco, equals: .titulo)
                        .accessibilityFocused($lido, equals: .titulo)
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
                    TextField("", text: Binding { janela.busca } set: { (resposta, janela.busca) = (nil, $0) })
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(minHeight: 36)
                        .background(Tom.campo, in: .rect(cornerRadius: 8))
                        .overlay {
                            let (cor, largura) = foco == .busca ? (Tom.foco, 3.0) : (Tom.borda, 1)
                            RoundedRectangle(cornerRadius: 8).stroke(cor, lineWidth: largura)
                        }
                        .focused($foco, equals: .busca).accessibilityFocused($lido, equals: .busca)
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
                if dias != janela.registro.prazo { larga { await janela.pede(.prazo(dias)) } }
            }
        }

        private var lista: some View {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(janela.dias, id: \.titulo) { dia in
                    VStack(alignment: .leading, spacing: 0) {
                        secao(dia.titulo)
                        Tom.tinta.frame(height: 2).padding(.top, 6)
                        ForEach(dia.linhas, id: \.chave) { linha in
                            item(linha.pedido)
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
                Button {
                    resposta = nil
                    janela.abre(pedido.id)
                } label: {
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
                        Button("Apagar") { confirma() }.buttonStyle(Botao(peso: .apaga))
                        nao("Não apagar")
                    }
                } else {
                    Button("Apagar este pedido…") {
                        age {
                            await janela.pede(.apagar(pedido.id))
                            // Ele já não estava no arquivo, e o botão some junto.
                            if janela.aviso != nil { leva((.faixa, .faixa)) }
                        }
                    }
                        .buttonStyle(Botao())
                        .focused($foco, equals: .pede).accessibilityFocused($lido, equals: .pede)
                }
            }
        }

        private var totais: some View {
            VStack(alignment: .leading, spacing: 8) {
                secao("Depois do prazo")
                Text(janela.explicacaoDosTotais).foregroundStyle(Tom.apoio)
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    linha("Mês", Self.colunas).foregroundStyle(Tom.apoio)
                    ForEach(janela.meses, id: \.nome) { mes in
                        risco
                        linha(mes.nome, [mes.pedidos, mes.passos, mes.tempo, mes.custo])
                    }
                    risco
                }
                .monospacedDigit()
            }
        }

        private static let colunas = ["Pedidos", "Passos", "Tempo", "Custo"]

        private func linha(_ nome: String, _ valores: [String]) -> some View {
            GridRow {
                Text(nome).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(zip(Self.colunas, valores)), id: \.0) { coluna, valor in
                    Text(valor).multilineTextAlignment(.trailing)
                        .frame(minWidth: 84, alignment: .trailing)
                        .accessibilityLabel(valor == coluna ? coluna : "\(coluna): \(valor)")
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
                        if !quadro.apagarTudo.isEmpty {
                            Button(quadro.apagarTudo) { age { await janela.pede(.apagarTudo) } }
                        }
                        Button(quadro.sim) { sim() }.buttonStyle(Botao(peso: janela.pesoDoSim))
                            // "Tentar de novo" é outro botão, para o foco dele não ficar num sim.
                            .id(quadro.nao.isEmpty)
                    } else if lista {
                        doRegistro
                    }
                }
                .buttonStyle(Botao())
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }

        @ViewBuilder private var doRegistro: some View {
            if janela.temOQueApagar {
                Button("Apagar tudo…") { larga { await janela.pede(.apagarTudo) } }
            }
            if !janela.vazia {
                Button("Exportar…") { larga { await janela.pede(.exportar) } }
            }
            // Um botão só, que troca de nome, para o foco ficar nele.
            let pausado = janela.registro.pausado
            Button(pausado ? "Voltar a guardar" : "Pausar o registro") {
                // O toque repetido não desfaz o que a pessoa acabou de escolher, e recomeça a espera.
                if agora - chegou < cliqueDuplo { return chegou = agora }
                larga { pausado ? await janela.voltaAGuardar() : await janela.pausa() }
            }
        }

        /// Esc é o não, menos na primeira vez, em que o não é uma resposta gravada. Return não
        /// responde nada: nenhum botão é o padrão.
        private func nao(_ texto: String) -> some View {
            Button(texto) {
                // Na primeira vez, o não também é gravado.
                if janela.pergunta == .primeiraVez, cedo { return }
                resposta = .nao
                Task { await janela.desiste() }
            }
                .buttonStyle(Botao())
                .keyboardShortcut(janela.pergunta == .primeiraVez ? nil : .cancelAction)
                .focused($foco, equals: .nao).accessibilityFocused($lido, equals: .nao)
        }

        private var agora: TimeInterval { relogio() }
        private var cedo: Bool { agora - trocou < cliqueDuplo }

        private func sim() {
            if janela.esperaResposta { return confirma() }
            age {
                await janela.atualiza()
                if janela.tela != .aberta { anuncia(janela.faixa.titulo) }
            }
        }

        private func confirma() {
            if cedo { return }
            age(respondendo: .sim) {
                if let copia = await janela.confirma() {
                    switch await salva(copia) {
                    case .em(let arquivo): janela.salvou(arquivo)
                    case .falhou: janela.salvou(nil)
                    case .desistiu: break
                    }
                } else if janela.aviso == nil, janela.pergunta != nil, let quadro = janela.quadro {
                    // A conta mudou, e a pergunta voltou. Ninguém fica num sim.
                    trocou = agora
                    anuncia(quadro.paragrafos[0])
                    leva((.nao, .titulo))
                }
            }
        }

        /// Com a pergunta de apagar um aberta, os outros botões valem como não e seguem.
        private func larga(_ acao: @escaping @MainActor () async -> Void) {
            age {
                if case .apagar = janela.pergunta { await janela.desiste() }
                await acao()
            }
        }

        /// Nenhum botão se desliga enquanto o disco responde, porque ele pode perder o foco. O que
        /// chega nessa hora é ignorado, menos o não, a busca e a lista.
        private func age(
            respondendo nova: Resposta? = nil, _ acao: @escaping @MainActor () async -> Void
        ) {
            Task {
                // Quem escolheu no menu do prazo o vê voltar ao que era.
                if janela.ocupada { return observada.objectWillChange.send() }
                resposta = nova
                await acao()
            }
        }
    }
#endif
