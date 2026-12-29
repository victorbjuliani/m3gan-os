import Foundation

/// O que cada parte da janela diz, tirado do que está guardado.
extension JanelaDoRegistro {
    public enum Sinal: Sendable { case osso, amarelo, vermelho, pausa }

    public struct Faixa: Equatable, Sendable {
        public let sinal: Sinal
        public let titulo: String
        public let resumo: String
    }

    public struct Dia: Equatable, Sendable {
        public let titulo: String
        public let pedidos: [Pedido]

        /// Num arquivo danificado, dois pedidos podem ter o mesmo número. Com a vez dele na chave, cada
        /// um tem a sua linha.
        public var linhas: [(chave: String, pedido: Pedido)] {
            var vezes: [Int64: Int] = [:]
            return pedidos.map { pedido in
                vezes[pedido.id, default: 0] += 1
                return ("\(pedido.id) \(vezes[pedido.id]!)", pedido)
            }
        }
    }

    public struct Linha: Equatable, Sendable {
        public let nome: String
        public let valor: String
    }

    public struct Mes: Equatable, Sendable {
        public let nome, pedidos, passos, tempo, custo: String
    }

    /// Um título, os parágrafos e, embaixo deles, os pontos em lista. O que sai em negrito vem
    /// entre `**` nos parágrafos e nos pontos, que nunca levam texto da pessoa.
    public struct Quadro: Equatable, Sendable {
        public var titulo: String
        public var paragrafos: [String]
        public var pontos: [String] = []
        /// Sem `nao`, o `sim` é só uma saída, como "Tentar de novo". Vazio, não há botão.
        public var nao = ""
        public var sim = ""
        /// Abre a pergunta de apagar tudo, ao lado de "Tentar de novo". Vazio, não há botão.
        public var apagarTudo = ""
        public var apaga = false
    }

    public static let soNesteMac = "O registro fica só neste Mac."
    public static let marca = "[oculto]"
    static let oQueFica = [
        "**O que fica guardado:** o texto do pedido, a hora, os apps usados, o número de passos, o resultado, o tempo e o custo.",
        "**O que não fica:** áudio, imagem, o que estava na tela, o que eu escrevi por você, nem e-mail ou documento.",
        "**Senha, código e número de cartão:** quando reconheço um deles no pedido, guardo só uma marca no lugar.",
    ]

    public var vazia: Bool { registro.pedidos.isEmpty && registro.totais.isEmpty }
    /// O que não se lê também sai com "Apagar tudo".
    public var temOQueApagar: Bool { !vazia || !registro.ilegiveis.isEmpty }

    public var faixa: Faixa {
        switch tela {
        case .abrindo: return Faixa(sinal: .amarelo, titulo: "Abrindo o registro", resumo: "")
        case .danificado where esperaResposta: break
        case .semAcesso, .versaoMaisNova, .danificado:
            return Faixa(sinal: .vermelho, titulo: "Registro fora do ar", resumo: "")
        case .aberta: break
        }
        // A pergunta de apagar um fica dentro do pedido, com a lista à vista.
        if let pergunta, quadro(da: pergunta) != nil {
            return Faixa(sinal: .vermelho, titulo: "Esperando a sua resposta", resumo: "")
        }
        let quantos = registro.pedidos.count
        return Faixa(
            sinal: registro.pausado ? .pausa : .osso,
            titulo: registro.pausado ? "Registro pausado" : "Registro ligado",
            resumo: quantos == 0
                ? (registro.ilegiveis.isEmpty ? "Nenhum pedido guardado" : "")
                : Textos.conta(quantos, "pedido guardado", "pedidos guardados"))
    }

    /// O que a janela mostra no lugar da lista. `nil` quando há lista.
    public var quadro: Quadro? {
        switch tela {
        case .abrindo: return Quadro(titulo: "", paragrafos: ["Lendo o arquivo neste Mac."])
        case .semAcesso:
            return Quadro(
                titulo: "Não consegui abrir o registro",
                paragrafos: [
                    "O arquivo pode estar aberto em outra cópia do app. Feche a outra cópia e tente de novo.",
                    "Eu continuo funcionando, mas nada do que você pedir agora é guardado.",
                ], sim: "Tentar de novo")
        case .versaoMaisNova:
            return Quadro(
                titulo: "Este registro é de uma versão mais nova",
                paragrafos: [
                    "Atualize o app para ver os seus pedidos. Não mexi no arquivo.",
                    "Eu continuo funcionando, mas nada do que você pedir agora é guardado.",
                ], sim: "Tentar de novo")
        case .danificado where !esperaResposta:
            return Quadro(
                titulo: "Não consegui ler o registro",
                paragrafos: [
                    "O arquivo do registro está danificado. Eu continuo funcionando, mas nada do que você pedir agora é guardado.",
                    "Se tentar de novo não resolver, você pode apagar tudo e começar com o registro vazio.",
                ], sim: "Tentar de novo", apagarTudo: "Apagar tudo…")
        case .danificado, .aberta: break
        }
        if let quadro = pergunta.flatMap(quadro(da:)) { return quadro }
        if vazia {
            let soIlegiveis = !registro.ilegiveis.isEmpty
            return registro.pausado
                ? Quadro(
                    titulo: "Não estou guardando nada",
                    paragrafos: [
                        (soIlegiveis
                            ? "O registro está pausado, e só sobraram itens que não consegui ler. "
                            : "O registro está vazio e pausado. ")
                            + (registro.pausaSoAteFechar
                                ? Self.pausaQueAcaba
                                : "Ele continua pausado até você voltar a guardar, mesmo depois de reabrir o app.")
                    ], pontos: Self.oQueFica)
                : Quadro(
                    titulo: soIlegiveis ? "Nenhum pedido para mostrar" : "Ainda não há pedidos aqui",
                    paragrafos: [
                        (soIlegiveis ? "Só sobraram itens que não consegui ler. " : "")
                            + "O próximo pedido que você fizer aparece nesta lista quando a tarefa acabar."
                    ], pontos: Self.oQueFica)
        }
        if buscaVazia {
            return Quadro(
                titulo: "Nenhum pedido com “\(procurado)”",
                paragrafos: ["A busca olha o texto do pedido e o nome do app."],
                sim: "Limpar a busca")
        }
        return nil
    }

    private static let pausaQueAcaba =
        "Não consegui gravar a pausa, e ela vale só até você fechar o app."

    /// A busca que não achou nada. O campo dela continua à vista, e a saída é limpar.
    public var buscaVazia: Bool {
        tela == .aberta && pergunta == nil && !vazia && !procurado.isEmpty && achados.isEmpty
    }

    private var procurado: String { busca.trimmingCharacters(in: .whitespacesAndNewlines) }

    func quadro(da pergunta: Pergunta) -> Quadro? {
        let pedidos = Textos.conta(somem, "pedido", "pedidos")
        let temTotais = dano?.temTotais ?? !registro.totais.isEmpty
        switch pergunta {
        case .apagar: return nil
        case .primeiraVez:
            return Quadro(
                titulo: "Posso guardar o que você me pede?",
                paragrafos: [
                    "Serve para você rever o que pediu, quanto demorou e quanto custou. O registro fica só neste Mac, e cada pedido é apagado depois de \(Textos.prazo(registro.prazo)). Você pode ver, apagar, exportar ou pausar quando quiser. Até você responder, não guardo nada."
                ], pontos: Self.oQueFica, nao: "Não guardar", sim: "Guardar meus pedidos")
        case .apagarTudo:
            let copias = "As cópias que você exportou e os backups deste Mac não são apagados."
            if let dano, dano.pedidos == nil {
                return Quadro(
                    titulo: "Apagar o registro sem ver a lista?",
                    paragrafos: [
                        "Não sei dizer quantos pedidos estão no arquivo. Todos saem\(temTotais ? ", com os totais dos meses antigos" : ""). Não dá para desfazer."
                    ], pontos: [oQueContinua, copias], nao: "Não apagar", sim: "Apagar tudo",
                    apaga: true)
            }
            let some =
                somem == 0
                ? temTotais
                    ? "Saem do arquivo os totais dos meses antigos."
                    : "O arquivo do registro começa de novo, vazio."
                : "\(somem == 1 ? "Sai" : "Saem") do arquivo \(pedidos)\(temTotais ? " e os totais dos meses antigos" : "")."
            return Quadro(
                titulo: "Apagar o registro inteiro?",
                paragrafos: ["\(some) Não dá para desfazer."],
                pontos: [oQueContinua, copias], nao: "Não apagar", sim: "Apagar tudo", apaga: true)
        case .exportar:
            let texto = somem == 0 ? "" : "o texto de \(pedidos)\(temTotais ? ", " : " e ")"
            let totais = temTotais ? "os totais dos meses antigos e " : ""
            let aviso =
                somem == 0 ? "" : "**Quem abrir esse arquivo consegue ler os seus pedidos.** "
            return Quadro(
                titulo: "Exportar uma cópia do registro?",
                paragrafos: [
                    "A cópia leva \(texto)\(totais)os seus ajustes, num arquivo JSON.",
                    "\(aviso)Apagar o registro aqui não apaga a cópia.",
                ], nao: "Cancelar", sim: "Escolher onde salvar…")
        case .prazo(let dias):
            let titulo = "Guardar por \(Textos.prazo(dias))?"
            let ficar = "Manter o prazo de hoje"
            if somem == 0 {
                return Quadro(
                    titulo: titulo,
                    paragrafos: [
                        "Os itens que não consegui ler há mais tempo que isso são apagados agora, e não dá para desfazer."
                    ], nao: ficar, sim: "Mudar o prazo", apaga: true)
            }
            let ilegiveis =
                contados.ilegiveis == 0
                ? "" : " Os itens que não consegui ler há mais tempo que isso também são apagados."
            return Quadro(
                titulo: titulo,
                paragrafos: [
                    "\(pedidos) \(somem == 1 ? "é mais antigo que isso e é apagado" : "são mais antigos que isso e são apagados") agora. Ficam só os totais do mês, e não dá para desfazer.\(ilegiveis)"
                ], nao: ficar, sim: "Mudar e apagar \(pedidos)", apaga: true)
        }
    }

    /// O que apagar tudo não muda.
    private var oQueContinua: String {
        if let dano, !dano.respondeu {
            return "Falta a sua resposta sobre guardar os seus pedidos, e nada é guardado até lá. O prazo fica em \(Textos.prazo(dano.prazo ?? 90))."
        }
        let estado = (dano?.pausado ?? registro.pausado) ? "pausado" : "ligado"
        return dano != nil && dano?.prazo == nil
            ? "O registro continua \(estado). Não consegui ler o prazo que você escolheu, e ele volta para \(Textos.prazo(90))."
            : "O registro continua \(estado), e o prazo não muda."
    }

    /// O aviso do alto. O que acabou de acontecer vem antes da falha de gravação.
    public var recado: Aviso? {
        if let aviso { return aviso }
        guard tela == .aberta else { return nil }
        if registro.falhas == 0, !registro.ilegiveis.isEmpty {
            return Aviso(texto: Textos.ilegiveis(registro.ilegiveis.count), falhou: true)
        }
        guard registro.falhas > 0 else { return nil }
        let vezes = Textos.conta(registro.falhas, "vez", "vezes")
        return Aviso(
            texto: "Não consegui gravar no registro \(vezes) desde que o app abriu. Algum pedido pode ter ficado de fora, ou continuar aqui depois do prazo. Veja se há espaço livre neste Mac.",
            falhou: true)
    }

    /// Com a lista à vista e o registro pausado, o que a pausa quer dizer.
    public var pausa: String? {
        guard quadro == nil, registro.pausado else { return nil }
        let quando =
            registro.pausaSoAteFechar
            ? Self.pausaQueAcaba
            : "Nada do que você pedir agora entra aqui, nem depois de reabrir o app."
        return "\(quando) O que já estava guardado continua."
    }

    var achados: [Pedido] {
        let busca = comparavel(procurado)
        guard !busca.isEmpty else { return registro.pedidos }
        return registro.pedidos.filter { pedido in
            ([pedido.texto] + pedido.apps).contains { comparavel($0).contains(busca) }
        }
    }

    private func comparavel(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Do mais novo para o mais antigo. No mesmo instante, o que entrou por último vem antes.
    public var dias: [Dia] {
        let pedidos = achados.sorted { ($0.quando, $0.id) > ($1.quando, $1.id) }
        var dias: [Dia] = []
        for pedido in pedidos {
            if let ultimo = dias.last,
                calendario.isDate(ultimo.pedidos[0].quando, inSameDayAs: pedido.quando)
            {
                dias[dias.count - 1] = Dia(titulo: ultimo.titulo, pedidos: ultimo.pedidos + [pedido])
            } else {
                dias.append(Dia(titulo: titulo(doDia: pedido.quando), pedidos: [pedido]))
            }
        }
        return dias
    }

    private func titulo(doDia data: Date) -> String {
        let hoje = agora()
        let mesmoAno = calendario.isDate(data, equalTo: hoje, toGranularity: .year)
        let dia = escreve(data, mesmoAno ? "EEEE, d 'de' MMMM" : "EEEE, d 'de' MMMM 'de' y")
        if calendario.isDate(data, inSameDayAs: hoje) { return "Hoje, \(dia)" }
        let ontem = calendario.date(byAdding: .day, value: -1, to: hoje)
        if let ontem, calendario.isDate(data, inSameDayAs: ontem) { return "Ontem, \(dia)" }
        return dia.prefix(1).uppercased() + dia.dropFirst()
    }

    public func hora(_ pedido: Pedido) -> String { escreve(pedido.quando, "HH:mm") }

    private func escreve(_ data: Date, _ formato: String) -> String {
        let escritor = DateFormatter()
        escritor.locale = Locale(identifier: "pt_BR")
        escritor.calendar = calendario
        escritor.timeZone = calendario.timeZone
        escritor.dateFormat = formato
        return escritor.string(from: data)
    }

    /// Embaixo do texto do pedido, na lista.
    public func resumo(_ pedido: Pedido) -> String {
        let apps = pedido.apps.isEmpty ? "" : pedido.apps.joined(separator: ", ") + ". "
        return apps + Textos.resultado(pedido.resultado).nome + "."
    }

    public func detalhes(_ pedido: Pedido) -> [Linha] {
        let (nome, explicacao) = Textos.resultado(pedido.resultado)
        let chegou =
            switch pedido.origem {
            case .voz: "Você falou"
            case .texto: "Você escreveu"
            case .outroPrograma: "Outro programa do Mac pediu"
            }
        let lido =
            pedido.leuDeFora
            ? "Para fazer isto, mandei o texto de uma ou mais janelas ao modelo de IA. Ele não foi guardado aqui."
            : "Nenhum texto de janela foi ao modelo de IA."
        var linhas = [
            Linha(nome: "Como chegou", valor: chegou),
            Linha(nome: "Resultado", valor: "\(nome). \(explicacao)"),
            Linha(nome: "Passos", valor: "\(pedido.passos)"),
            Linha(nome: "Tempo", valor: Textos.tempo(pedido.duracao)),
            Linha(nome: "Custo", valor: Textos.custo(pedido.custo)),
            Linha(nome: "Conteúdo lido", valor: lido),
        ]
        if let nota = pedido.nota {
            linhas.append(Linha(nome: "Sua avaliação", valor: nota == .boa ? "Boa" : "Ruim"))
        }
        if let trabalho = pedido.trabalho { linhas.append(Linha(nome: "Trabalho", valor: trabalho)) }
        if let corrigido = registro.pedidos.first(where: { $0.id == pedido.corrige }) {
            linhas.append(Linha(nome: "Corrige", valor: "“\(corrigido.texto)”"))
        }
        return linhas
    }

    /// Só quando o pedido tem a marca.
    public func explicacaoDaMarca(_ pedido: Pedido) -> String? {
        pedido.texto.contains(Self.marca)
            ? "Este pedido parecia ter uma senha, um código ou um número de cartão, e guardei esta marca no lugar. Às vezes ela cobre o pedido inteiro."
            : nil
    }

    public static let perguntaDeApagarUm =
        "**Apagar este pedido?** Ele sai do arquivo, e não dá para desfazer."

    /// Os prazos que a pessoa pode escolher, com o de hoje, mesmo que não esteja na lista.
    public var prazos: [(dias: Int, nome: String)] {
        Set([7, 30, 90, 180, 365, registro.prazo]).sorted().map { ($0, Textos.prazo($0)) }
    }

    public var explicacaoDosTotais: String {
        "Passado o prazo de \(Textos.prazo(registro.prazo)), o pedido é apagado e ficam só estes totais."
    }

    /// Uma linha por mês, do mais novo para o mais antigo. Durante a busca, nenhuma.
    public var meses: [Mes] {
        guard procurado.isEmpty else { return [] }
        return Dictionary(grouping: registro.totais, by: \.mes).sorted { $0.key > $1.key }.map {
            mes, totais in
            let custos = totais.compactMap(\.custo)
            let custo = Textos.custo(custos.isEmpty ? nil : custos.reduce(0, +))
            let faltaCusto = !custos.isEmpty && totais.contains { $0.semCusto != 0 }
            return Mes(
                nome: Textos.mes(mes), pedidos: "\(totais.map(\.pedidos).reduce(0, +))",
                passos: "\(totais.map(\.passos).reduce(0, +))",
                tempo: Textos.tempo(totais.map(\.duracao).reduce(0, +)),
                custo: faltaCusto ? "\(custo) ou mais" : custo)
        }
    }
}
