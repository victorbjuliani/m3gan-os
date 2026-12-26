import Simulacao
import SwiftUI

/// O que sairia do Mac, para a pessoa ver antes do primeiro envio de cada app.
struct VistaDaPrevia: View {
    let previa: QuadroDaPrevia
    /// Leva a janela até uma parte.
    let irPara: (String) -> Void
    @State private var comTexto = false
    @State private var comItens = false
    @State private var filtro = QuadroDaPrevia.Filtro.todos
    @State private var busca = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(previa.titulo).font(Visual.voz(30))
            Text(previa.explicacao)
            if !previa.mudancas.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("O que mudou").font(Visual.voz(20))
                    ForEach(previa.mudancas, id: \.self) { mudanca in
                        Divider()
                        HStack(alignment: .top, spacing: 16) {
                            Text(mudanca.nome).fontWeight(.semibold).frame(width: 64, alignment: .leading)
                            Text(mudanca.valor)
                        }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).border(Visual.acao, width: 2)
            }
            if let aviso = previa.aviso {
                Text(aviso).font(Visual.ui(17, .semibold)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .border(Visual.acao, width: 2)
            }
            ficha
            if !previa.feitos.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(QuadroDaPrevia.tituloDosFeitos).foregroundStyle(.secondary)
                    ForEach(Array(previa.feitos.enumerated()), id: \.offset) { Text("✓  \($1)") }
                }
            }
            medida
            if let escondidos = previa.escondidos {
                HStack(spacing: 24) {
                    Text(comecoForte: escondidos).frame(maxWidth: .infinity, alignment: .leading)
                    Botao(texto: "Ver onde", acao: verOnde)
                }
            }
            if previa.temTexto { texto }
            itens
            Text(QuadroDaPrevia.rodape).foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
        // Outra janela começa fechada.
        .onChange(of: previa) { (comTexto, comItens, filtro, busca) = (false, false, .todos, "") }
    }

    /// Num cartão da mesma cor nos dois temas.
    private var ficha: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 10) {
            linha("Pedido", Text(previa.pedido, noCartao: true))
            Divider().overlay(Visual.linhaDoCartao)
            linha("App", Text("\(Text(previa.app).fontWeight(.semibold))  \(Text(previa.identidade).foregroundStyle(Visual.letraFracaDoCartao))"))
            if !previa.janela.isEmpty {
                Divider().overlay(Visual.linhaDoCartao)
                linha("Janela", Text(previa.janela, noCartao: true))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Visual.osso).foregroundStyle(Visual.preto)
    }

    private func linha(_ nome: String, _ valor: Text) -> some View {
        GridRow {
            Text(nome).foregroundStyle(Visual.letraFracaDoCartao)
            valor.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// O tamanho do envio, em número e em desenho.
    private var medida: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text(numeroForte: previa.quantosItens)
                Marcas(itens: previa.itens)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(numeroForte: previa.quantasPalavras)
                if previa.temTexto { Barras(linhas: previa.linhasDoTexto) } else { Rectangle().fill(Visual.acao).frame(width: 64, height: 10) }
            }
        }
    }

    private var texto: some View {
        Parte(titulo: "Texto da janela", botao: comTexto ? "Recolher" : "Ler o texto inteiro", acao: { comTexto.toggle() }) {
            Text(previa.texto).lineLimit(comTexto ? nil : 4)
        }
        .id("texto")
    }

    private var itens: some View {
        Parte(
            titulo: "Itens da janela", resumo: previa.tipos, botao: comItens ? "Recolher" : previa.itens.count == 1 ? "Ver o item" : "Ver os \(previa.quantosItens)",
            acao: { comItens.toggle() }
        ) {
            if comItens {
                if previa.itens.count > 40 {
                    TextField("Procurar nos itens", text: $busca, prompt: Text("Procurar nos itens")).textFieldStyle(.roundedBorder)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading, spacing: 8) {
                    ForEach(previa.filtros, id: \.filtro) { opcao in
                        Botao(texto: opcao.texto, principal: opcao.filtro == filtro) { filtro = opcao.filtro }
                            .accessibilityAddTraits(opcao.filtro == filtro ? .isSelected : [])
                    }
                }
                let achados = previa.itens(filtro, com: busca)
                if achados.isEmpty { Text(QuadroDaPrevia.semItem).foregroundStyle(.secondary) }
                LazyVStack(alignment: .leading, spacing: 8) { ForEach(achados, id: \.numero, content: Linha.init) }
            }
        }
        .id("itens")
    }

    private func verOnde() {
        (comTexto, comItens, busca) = (true, true, "")
        filtro = previa.itens.contains(where: \.oculto) ? .ocultos : .todos
        irPara(previa.temTexto ? "texto" : "itens")
    }
}

/// Uma seção que abre e fecha.
private struct Parte<Conteudo: View>: View {
    let titulo: String
    var resumo: String?
    let botao: String
    let acao: () -> Void
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(Visual.acao).frame(height: 2)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(titulo).font(Visual.voz(20))
                    if let resumo { Text(resumo).foregroundStyle(.secondary) }
                }
                Spacer()
                Botao(texto: botao, acao: acao)
            }
            conteudo
        }
    }
}

private struct Linha: View {
    let item: QuadroDaPrevia.Item

    var body: some View {
        Divider()
        HStack(alignment: .top, spacing: 12) {
            Text("\(item.numero)").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            Text("\(item.papelOculto ? "tipo " : "")\(Text(item.papel))").foregroundStyle(.secondary).frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if item.novo { Text("novo").font(Visual.ui(13, .semibold)).padding(.horizontal, 6).background(Visual.amarelo).foregroundStyle(Visual.preto) }
                if let detalhe = item.detalhe, item.temRotulo {
                    Text("\(Text(detalhe).foregroundStyle(.secondary)): \(Text(item.conteudo))")
                } else {
                    Text(item.conteudo)
                    if let detalhe = item.detalhe { Text(detalhe).foregroundStyle(.secondary) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Uma marca por item, só para dar a medida. Vazia no comum, cheia no que tem trecho oculto ou é novo.
private struct Marcas: View {
    let itens: [QuadroDaPrevia.Item]

    var body: some View {
        let (lado, passo): (CGFloat, CGFloat) = itens.count > 60 ? (7, 9) : (10, 13)
        let porLinha = Int(340 / passo)
        Canvas { contexto, _ in
            for (posicao, item) in itens.enumerated() {
                let canto = CGPoint(x: CGFloat(posicao % porLinha) * passo, y: CGFloat(posicao / porLinha) * passo)
                let marca = CGRect(origin: canto, size: CGSize(width: lado, height: lado))
                let (dentro, contorno) =
                    item.novo ? (Visual.amarelo, Visual.preto) : item.oculto ? (Visual.acao, Visual.acao) : (Color.clear, Visual.borda)
                contexto.fill(Path(marca), with: .color(dentro))
                contexto.stroke(Path(marca.insetBy(dx: 0.5, dy: 0.5)), with: .color(contorno), lineWidth: 1)
            }
        }
        .frame(width: 340, height: CGFloat((itens.count + porLinha - 1) / porLinha) * passo).accessibilityHidden(true)
    }
}

/// Uma barra por linha de texto, em colunas, com o comprimento dela.
private struct Barras: View {
    let linhas: [Int]

    var body: some View {
        // Um texto comprido sai menor. O que passa da largura não cabe na medida.
        let muitas = linhas.count > 30
        let (alto, passo, vao, escala, porColuna) = muitas ? (2.0, 4.0, 6.0, 0.3, 28) : (3.0, 6.0, 8.0, 0.6, 13)
        Canvas { contexto, _ in
            var x = 0.0
            for comeco in stride(from: 0, to: linhas.count, by: porColuna) {
                let coluna = linhas[comeco..<min(comeco + porColuna, linhas.count)]
                for (posicao, letras) in coluna.enumerated() {
                    let barra = CGRect(x: x, y: Double(posicao) * passo, width: Double(letras) * escala, height: alto)
                    contexto.fill(Path(barra), with: .color(Visual.borda))
                }
                x += Double(coluna.max() ?? 0) * escala + vao
            }
        }
        .frame(width: 340, height: Double(min(linhas.count, porColuna)) * passo).clipped()
        .accessibilityHidden(true)
    }
}

extension Text {
    /// O que foi escondido sai com a marca "oculto" e o número dela, em destaque.
    fileprivate init(_ trechos: [QuadroDaPrevia.Trecho], noCartao: Bool = false) {
        let partes = trechos.map { trecho in
            switch trecho {
            case .texto(let solto): return AttributedString(solto)
            case .oculto(let numero): return Self.marca(" oculto \(numero) ", noCartao: noCartao)
            }
        }
        self.init(partes.reduce(into: AttributedString()) { $0 += $1 })
    }

    /// Escura no claro e clara no escuro. No cartão, que é claro nos dois, sempre escura.
    private static func marca(_ texto: String, noCartao: Bool = false) -> AttributedString {
        var marca = AttributedString(texto)
        marca.font = Visual.ui(13, .semibold)
        (marca.backgroundColor, marca.foregroundColor) = noCartao ? (Visual.preto, Visual.osso) : (Visual.acao, Visual.letraDaAcao)
        return marca
    }

    /// O número grande, e o que ele conta ao lado.
    fileprivate init(numeroForte texto: String) {
        let partes = texto.split(separator: " ", maxSplits: 1)
        self.init("\(Text(partes[0]).font(Visual.voz(30, forte: true))) \(Text(partes[1]).font(Visual.ui(15, .semibold)))")
    }

    fileprivate init(comecoForte texto: String) { self.init(Self.comecoForte(texto)) }

    /// A primeira frase em negrito, e a marca citada como ela aparece.
    static func comecoForte(_ texto: String) -> AttributedString {
        var inteiro = AttributedString(texto)
        if let fim = inteiro.range(of: ". ") { inteiro[inteiro.startIndex..<fim.upperBound].font = Visual.texto.weight(.semibold) }
        if let citada = inteiro.range(of: "a marca oculto") {
            let palavra = inteiro.index(citada.lowerBound, offsetByCharacters: 8)..<citada.upperBound
            inteiro.replaceSubrange(palavra, with: Self.marca(" oculto "))
        }
        return inteiro
    }
}
