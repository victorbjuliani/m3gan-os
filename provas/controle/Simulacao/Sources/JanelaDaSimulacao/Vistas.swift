import Leitura
import Simulacao
import SwiftUI

/// Um momento da simulação, com os passos já feitos e o próximo.
struct VistaDoQuadro: View {
    let quadro: Quadro
    let modelo: Modelo

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let titulo = quadro.titulo { Text(titulo).font(Visual.voz(30)) }
            if quadro.passo == nil { textos }
            if quadro.comPassos || quadro.teclas != nil { pedido }
            if quadro.botoes.first?.acao == .continuar { Dados(dados: modelo.relatorio.gasto) }
            if !quadro.pontos.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(quadro.pontos.enumerated()), id: \.offset) { posicao, ponto in
                        Divider()
                        Ponto(texto: ponto, foi: posicao < quadro.pontoAtual, agora: posicao == quadro.pontoAtual)
                    }
                }
            }
            if let teclas = quadro.teclas { VistaDasTeclas(teclas: teclas) }
            if quadro.comPassos {
                ForEach(Array(modelo.feitos.enumerated()), id: \.offset) { _, feito in
                    Divider()
                    Text("✓  \(Text(feito).fontWeight(.semibold).foregroundStyle(.primary)), feito por você").foregroundStyle(.secondary)
                }
            }
            if let passo = quadro.passo { proximo(passo).id("proximo") } else { Dados(dados: quadro.dados) }
            if let aviso = modelo.aviso, quadro.comPassos { Text(aviso).foregroundStyle(.secondary) }
        }
        .textSelection(.enabled)
    }

    private var textos: some View { ForEach(quadro.textos, id: \.self) { Text($0) } }

    private var pedido: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Pedido").foregroundStyle(.secondary)
            Text(modelo.pedido).font(Visual.ui(17, .semibold))
            Text(modelo.appEmUso?.nome ?? "").foregroundStyle(.secondary)
        }
    }

    private func proximo(_ passo: ProximoPasso) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Próximo passo").font(Visual.ui(14, .semibold)).foregroundStyle(.secondary)
            Text(passo.intencao).font(Visual.voz(26))
            if let pergunta = quadro.pergunta {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Eu perguntaria")
                    Text(pergunta).font(Visual.voz(28, forte: true))
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Visual.osso)
                .foregroundStyle(Visual.preto)
                ForEach(quadro.motivos, id: \.self) { Text("**Motivo:** \($0)") }
            }
            textos
            HStack(alignment: .top, spacing: 24) {
                Dados(dados: quadro.dados)
                if let posicao = passo.alvo?.posicao {
                    Mapa(posicao: posicao, monitores: modelo.monitores, legenda: passo.legendaDoMapa)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Visual.campo)
        .border(quadro.sinal == .vermelho ? Visual.vermelho : Visual.amarelo, width: 3)
    }
}

private struct Ponto: View {
    let texto: String
    let foi, agora: Bool

    var body: some View {
        HStack(spacing: 12) {
            if foi {
                Text("✓").foregroundStyle(Visual.acao).frame(width: 12)
            } else if agora {
                Rectangle().fill(Visual.amarelo).border(Visual.preto, width: 2).frame(width: 12, height: 12)
            } else {
                Rectangle().stroke(Visual.borda, lineWidth: 2).padding(1).frame(width: 12, height: 12)
            }
            Text(texto)
            Spacer()
            if agora { Text("agora") }
        }
        .fontWeight(agora ? .semibold : .regular).foregroundStyle(agora ? Visual.acao : .secondary).accessibilityElement(children: .combine)
    }
}

private struct Dados: View {
    let dados: [Quadro.Dado]

    var body: some View {
        if !dados.isEmpty {
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(dados, id: \.self) { dado in
                    if dado != dados.first { Divider().overlay(Visual.linha) }
                    GridRow {
                        Text(dado.nome).foregroundStyle(.secondary)
                        Text(dado.valor).monospacedDigit()
                    }
                }
            }
        }
    }
}

/// Os monitores em miniatura, com uma marca no lugar do item. Nada é desenhado sobre o outro app.
private struct Mapa: View {
    let posicao: Posicao
    let monitores: [Leitura.Monitor]
    let legenda: String

    var body: some View {
        let todos = monitores.map { CGRect(x: $0.lugar.x, y: $0.lugar.y, width: $0.lugar.largura, height: $0.lugar.altura) }
        let inteiro = todos.reduce(CGRect.null) { $0.union($1) }
        let escala = 270 / max(inteiro.width, 1)
        VStack(alignment: .leading, spacing: 6) {
            Canvas { contexto, _ in
                for (monitor, lugar) in zip(monitores, todos) {
                    let quadro = CGRect(
                        x: (lugar.minX - inteiro.minX) * escala, y: (lugar.minY - inteiro.minY) * escala,
                        width: lugar.width * escala, height: lugar.height * escala)
                    contexto.stroke(Path(quadro.insetBy(dx: 1, dy: 1)), with: .color(.secondary))
                    let nome = Text(monitor.nome).font(Visual.ui(12)).foregroundStyle(.secondary)
                    contexto.draw(nome, at: CGPoint(x: quadro.midX, y: quadro.maxY - 10))
                    guard monitor.nome == posicao.monitor else { continue }
                    let (x, y) = (quadro.minX + Double(posicao.x) * escala, quadro.minY + Double(posicao.y) * escala)
                    let marca = Path(CGRect(x: x - 8, y: y - 5, width: 16, height: 10))
                    contexto.fill(marca, with: .color(Visual.amarelo))
                    contexto.stroke(marca, with: .color(Visual.preto))
                }
            }
            .frame(width: 270, height: max(1, inteiro.height * escala))
            Text(legenda).font(Visual.ui(13)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct VistaDasTeclas: View {
    let teclas: TeclasMostradas

    var body: some View {
        HStack(spacing: 10) {
            ForEach(teclas.teclas, id: \.self) { tecla in
                Text(tecla).fontWeight(.semibold).padding(12).frame(minWidth: 76, minHeight: 64)
                    .background(teclas.acrescentadas.contains(tecla) ? Visual.amarelo : Visual.osso)
                    .foregroundStyle(Visual.preto).border(Visual.preto)
            }
        }
    }
}

struct VistaDoRelatorio: View {
    let relatorio: Relatorio
    let envios: [Envio]
    let aviso: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let aviso { Text(aviso) }
            Text("Relatório desta execução").font(Visual.voz(30))
            Text("Aqui não há texto da tela, do pedido nem dos passos.")
            Dados(dados: relatorio.resumo(envios))
            Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text("Etapa").gridColumnAlignment(.leading)
                    Text("Chamadas")
                    Text("Tempo")
                    Text("Custo")
                }
                .foregroundStyle(.secondary)
                ForEach(relatorio.etapas, id: \.nome) { etapa in
                    GridRow {
                        Text(etapa.nome)
                        Text("\(etapa.chamadas)")
                        Text(etapa.tempo)
                        Text(etapa.custo)
                    }
                }
            }
            .monospacedDigit()
            ForEach(relatorio.notas(envios), id: \.self) { Text($0).foregroundStyle(.secondary) }
        }
        .textSelection(.enabled)
    }
}
