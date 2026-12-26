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
                    Dados(dados: previa.mudancas)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).border(Visual.amarelo, width: 2)
            }
            if let aviso = previa.aviso {
                Text(aviso).fontWeight(.semibold).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Visual.campo).border(Visual.linha)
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
                HStack(alignment: .top, spacing: 16) {
                    Text(escondidos).frame(maxWidth: .infinity, alignment: .leading)
                    Botao(texto: "Ver onde", acao: verOnde)
                }
                .padding(12).background(Visual.campo).border(Visual.linha)
            }
            if previa.temTexto { texto }
            itens
            Text(QuadroDaPrevia.rodape).foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
        // Outra janela começa fechada.
        .onChange(of: previa) { (comTexto, comItens, filtro, busca) = (false, false, .todos, "") }
    }

    private var ficha: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Pedido").foregroundStyle(.secondary)
                Text(previa.pedido)
            }
            GridRow {
                Text("App").foregroundStyle(.secondary)
                Text("\(Text(previa.app).fontWeight(.semibold))  \(Text(previa.identidade).foregroundStyle(.secondary))")
            }
            if !previa.janela.isEmpty {
                GridRow {
                    Text("Janela").foregroundStyle(.secondary)
                    Text(previa.janela)
                }
            }
        }
    }

    /// O tamanho do envio, em número e em desenho.
    private var medida: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text(previa.quantosItens).font(Visual.voz(24))
                Marcas(cores: previa.itens.map { $0.novo ? Visual.amarelo : $0.oculto ? Visual.acao : Visual.linha })
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(previa.quantasPalavras).font(Visual.voz(24))
                Marcas(cores: Array(repeating: Visual.linha, count: min(previa.linhasDoTexto, 600)), larga: true)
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
            titulo: "Itens da janela", resumo: previa.tipos, botao: comItens ? "Recolher" : "Ver os \(previa.quantosItens)",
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
                LazyVStack(alignment: .leading, spacing: 6) { ForEach(achados, id: \.numero, content: Linha.init) }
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
            Divider()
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
        HStack(alignment: .top, spacing: 12) {
            Text("\(item.numero)").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            Text("\(item.papelOculto ? "tipo " : "")\(Text(item.papel))").foregroundStyle(.secondary).frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if item.novo { Text("novo").fontWeight(.semibold).padding(.horizontal, 6).background(Visual.amarelo).foregroundStyle(Visual.preto) }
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

/// Uma marca por item ou por linha de texto, só para dar a medida.
private struct Marcas: View {
    let cores: [Color]
    var larga = false

    var body: some View {
        let lado: CGFloat = cores.count > 60 ? 5 : 10
        let passo = CGSize(width: (larga ? lado * 3 : lado) + 2, height: lado + 2)
        let porLinha = Int(340 / passo.width)
        Canvas { contexto, _ in
            for (posicao, cor) in cores.enumerated() {
                let canto = CGPoint(x: CGFloat(posicao % porLinha) * passo.width, y: CGFloat(posicao / porLinha) * passo.height)
                contexto.fill(Path(CGRect(origin: canto, size: CGSize(width: passo.width - 2, height: lado))), with: .color(cor))
            }
        }
        .frame(width: 340, height: CGFloat((cores.count + porLinha - 1) / porLinha) * passo.height).accessibilityHidden(true)
    }
}

extension Text {
    /// O que foi escondido sai com a marca "oculto" e o número dela, em destaque.
    fileprivate init(_ trechos: [QuadroDaPrevia.Trecho]) {
        let partes = trechos.map { trecho in
            switch trecho {
            case .texto(let solto): return AttributedString(solto)
            case .oculto(let numero):
                var marca = AttributedString(" oculto \(numero) ")
                (marca.backgroundColor, marca.foregroundColor) = (Visual.osso, Visual.preto)
                return marca
            }
        }
        self.init(partes.reduce(into: AttributedString()) { $0 += $1 })
    }
}
