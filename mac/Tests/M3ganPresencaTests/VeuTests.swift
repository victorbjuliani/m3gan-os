import Foundation
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// As contas do véu, sem desenho: rodam também no Linux. Todos os retângulos são inventados.
@Suite("Véu do pedido de confirmação")
struct VeuTests {
    typealias Furo = Veu.Furo

    /// O principal, de 600 por 400, e um segundo à direita, de 500 por 300, que começa 60 pontos
    /// abaixo. Cada um tem 10 pontos de barra de menus. As medidas contam do canto de cima do
    /// principal, como as da conta do lugar.
    static let um: Veu.Monitor = (
        janela: CGRect(x: 0, y: 0, width: 600, height: 400),
        area: CGRect(x: 0, y: 10, width: 600, height: 390)
    )
    static let outro: Veu.Monitor = (
        janela: CGRect(x: 600, y: 60, width: 500, height: 300),
        area: CGRect(x: 600, y: 70, width: 500, height: 290)
    )
    /// O que escurece em cada um, nas medidas da janela dele.
    static let escuroDoUm = CGRect(x: 0, y: 10, width: 600, height: 390)
    static let escuroDoOutro = CGRect(x: 0, y: 10, width: 500, height: 290)

    /// Um recorte e um botão no primeiro monitor, longe um do outro.
    static let recorte = CGRect(x: 100, y: 100, width: 200, height: 120)
    static let botao = CGRect(x: 400, y: 300, width: 100, height: 40)

    /// Um resultado da conta do lugar com o recorte, o botão aceso e o aviso postos à mão.
    static func lugar(_ recorte: CGRect?, _ aceso: CGRect?, coberto: Bool = false) -> Lugar {
        var lugar = Lugar(.pedindoConfirmacao, em: um.area, altura: { _, _ in 96 })
        (lugar.recorte, lugar.aceso, lugar.botaoCoberto) = (recorte, aceso, coberto)
        return lugar
    }

    static func veus(
        _ lugar: Lugar, monitor: Int = 0, _ monitores: [Veu.Monitor] = [um, outro]
    ) -> [Veu?] {
        Veu.deCadaJanela(lugar, monitor: monitor, monitores: monitores)
    }

    @Test("No monitor da ação, o véu deixa claros o recorte e o botão. O outro só escurece")
    func noMonitorDaAcao() {
        let esperado: [Veu?] = [
            Veu(
                escuro: Self.escuroDoUm,
                furos: [Furo(lugar: Self.recorte), Furo(lugar: Self.botao)]),
            Veu(escuro: Self.escuroDoOutro),
        ]
        #expect(Self.veus(Self.lugar(Self.recorte, Self.botao)) == esperado)
        // O recorte e o botão têm contorno, e o monitor que só escurece não tem nada claro.
        #expect(esperado[0]?.furos.map(\.contorno) == [true, true])
        #expect(esperado[1]?.furos.isEmpty == true)
    }

    @Test("No segundo monitor, o recorte e o botão são medidos do canto da janela dele")
    func noSegundoMonitor() {
        // O segundo monitor começa em 600 por 60.
        let lugar = Self.lugar(
            CGRect(x: 700, y: 160, width: 80, height: 30),
            CGRect(x: 900, y: 300, width: 60, height: 20))
        let esperado: [Veu?] = [
            Veu(escuro: Self.escuroDoUm),
            Veu(
                escuro: Self.escuroDoOutro,
                furos: [
                    Furo(lugar: CGRect(x: 100, y: 100, width: 80, height: 30)),
                    Furo(lugar: CGRect(x: 300, y: 240, width: 60, height: 20)),
                ]),
        ]
        #expect(Self.veus(lugar, monitor: 1) == esperado)
    }

    @Test("O véu vai da barra de menus até embaixo, na largura inteira, também sobre o Dock")
    func parteEscura() {
        let lugar = Self.lugar(Self.recorte, nil)
        let escuro = { (area: CGRect) in
            Self.veus(lugar, [(janela: Self.um.janela, area: area)])[0]?.escuro
        }
        // A barra de menus com 10 e com 30 pontos, e um monitor sem barra.
        #expect(escuro(Self.um.area) == CGRect(x: 0, y: 10, width: 600, height: 390))
        #expect(
            escuro(CGRect(x: 0, y: 30, width: 600, height: 370))
                == CGRect(x: 0, y: 30, width: 600, height: 370))
        #expect(escuro(Self.um.janela) == Self.um.janela)
        // Com o Dock numa lateral, a área perde a faixa dele, e o véu não.
        #expect(
            escuro(CGRect(x: 60, y: 10, width: 540, height: 390))
                == CGRect(x: 0, y: 10, width: 600, height: 390))
        #expect(
            escuro(CGRect(x: 0, y: 10, width: 540, height: 390))
                == CGRect(x: 0, y: 10, width: 600, height: 390))
        // A parte escura vai até o pé da janela, mesmo com uma área que acaba antes.
        #expect(
            escuro(CGRect(x: 0, y: 10, width: 600, height: 300))
                == CGRect(x: 0, y: 10, width: 600, height: 390))
        // No segundo monitor, a parte escura conta do canto da janela dele.
        #expect(Self.veus(lugar)[1]?.escuro == CGRect(x: 0, y: 10, width: 500, height: 290))
    }

    @Test("Sem botão, só o recorte fica claro. Sem recorte, só o botão")
    func umTrechoSo() {
        #expect(Self.veus(Self.lugar(Self.recorte, nil))[0]?.furos == [Furo(lugar: Self.recorte)])
        #expect(Self.veus(Self.lugar(nil, Self.botao))[0]?.furos == [Furo(lugar: Self.botao)])
    }

    @Test("Com o aviso de botão coberto, nada é desenhado em nenhum monitor")
    func botaoCoberto() {
        let nada: [Veu?] = [nil, nil]
        #expect(Self.veus(Self.lugar(Self.recorte, Self.botao, coberto: true)) == nada)
        #expect(Self.veus(Self.lugar(Self.recorte, nil, coberto: true)) == nada)
        #expect(Self.veus(Self.lugar(Self.recorte, Self.botao, coberto: true), monitor: 1) == nada)
    }

    @Test("Com o monitor da ação fora da lista, nada é desenhado em nenhum monitor")
    func monitorQueNaoExiste() {
        let lugar = Self.lugar(Self.recorte, Self.botao)
        let nada: [Veu?] = [nil, nil]
        for monitor in [2, -1, 7] {
            #expect(Self.veus(lugar, monitor: monitor) == nada, "\(monitor)")
        }
        // Sem monitor nenhum, a lista sai vazia.
        #expect(Self.veus(lugar, []).isEmpty)
        // Com um monitor só, o segundo não existe.
        #expect(Self.veus(lugar, monitor: 1, [Self.um]) == [nil])
        #expect(Self.veus(lugar, monitor: 0, [Self.um]).count == 1)
    }

    @Test("Sem recorte e sem botão, nada é desenhado: a tela não escurece sem nada claro")
    func semNadaClaro() {
        let nada: [Veu?] = [nil, nil]
        #expect(Self.veus(Self.lugar(nil, nil)) == nada)
        #expect(Self.veus(Self.lugar(nil, nil), monitor: 1) == nada)
        // O resultado de fora do pedido não tem recorte nem botão aceso.
        let noCanto = Lugar(.trabalhando, em: Self.um.area, altura: { _, _ in 96 })
        #expect(Self.veus(noCanto) == nada)
    }

    @Test("Recorte ou botão que não cabe na parte escura do monitor da ação não desenha nada")
    func trechoQueNaoCabe() {
        let nada: [Veu?] = [nil, nil]
        let dentro = CGRect(x: 100, y: 100, width: 80, height: 30)
        // O resultado é de outro monitor: o trecho fica todo fora do monitor da ação.
        let noOutro = CGRect(x: 700, y: 160, width: 80, height: 30)
        #expect(Self.veus(Self.lugar(noOutro, nil)) == nada)
        #expect(Self.veus(Self.lugar(dentro, nil), monitor: 1) == nada)
        // Passa 1 ponto de cada lado da parte escura do primeiro monitor, que vai de 0 a 600 e
        // de 10 a 400. Em cima, é a barra de menus.
        let passando = [
            CGRect(x: -1, y: 100, width: 80, height: 30),
            CGRect(x: 521, y: 100, width: 80, height: 30),
            CGRect(x: 100, y: 9, width: 80, height: 30),
            CGRect(x: 100, y: 371, width: 80, height: 30),
        ]
        for trecho in passando {
            // Como recorte e como botão, com o outro no lugar certo.
            #expect(Self.veus(Self.lugar(trecho, nil)) == nada, "\(trecho)")
            #expect(Self.veus(Self.lugar(nil, trecho)) == nada, "\(trecho)")
            #expect(Self.veus(Self.lugar(trecho, dentro)) == nada, "\(trecho)")
            #expect(Self.veus(Self.lugar(dentro, trecho)) == nada, "\(trecho)")
        }
        // Encostado por dentro nas quatro bordas, cabe.
        let cheio = CGRect(x: 0, y: 10, width: 600, height: 390)
        #expect(Self.veus(Self.lugar(cheio, cheio))[0]?.furos.map(\.lugar) == [cheio, cheio])
        // O que vale é a parte escura, e não a área: com o Dock numa lateral, a área perde a
        // faixa dele, e o trecho que fica nessa faixa cabe.
        let naFaixa = CGRect(x: 10, y: 100, width: 40, height: 30)
        for area in [
            CGRect(x: 60, y: 10, width: 540, height: 390),
            CGRect(x: 0, y: 10, width: 540, height: 390),
        ] {
            let comDock: [Veu.Monitor] = [(janela: Self.um.janela, area: area)]
            let trecho = area.minX > 0 ? naFaixa : naFaixa.offsetBy(dx: 540, dy: 0)
            #expect(
                Self.veus(Self.lugar(trecho, nil), comDock)[0]?.furos == [Furo(lugar: trecho)],
                "\(area)")
            #expect(
                Self.veus(Self.lugar(dentro, trecho), comDock)[0]?.furos.map(\.lugar)
                    == [dentro, trecho], "\(area)")
        }
        // Passar da borda por meio centésimo de ponto é resto de conta, e cabe.
        let porUmResto = [
            CGRect(x: -0.005, y: 100, width: 80, height: 30),
            CGRect(x: 520.005, y: 100, width: 80, height: 30),
            CGRect(x: 100, y: 9.995, width: 80, height: 30),
            CGRect(x: 100, y: 370.005, width: 80, height: 30),
        ]
        for trecho in porUmResto {
            #expect(
                Self.veus(Self.lugar(trecho, nil))[0]?.furos == [Furo(lugar: trecho)], "\(trecho)")
            #expect(
                Self.veus(Self.lugar(dentro, trecho))[0]?.furos.map(\.lugar) == [dentro, trecho],
                "\(trecho)")
        }
        // Por dois centésimos, já não cabe.
        let porPouco = [
            CGRect(x: -0.02, y: 100, width: 80, height: 30),
            CGRect(x: 520.02, y: 100, width: 80, height: 30),
            CGRect(x: 100, y: 9.98, width: 80, height: 30),
            CGRect(x: 100, y: 370.02, width: 80, height: 30),
        ]
        for trecho in porPouco {
            #expect(Self.veus(Self.lugar(trecho, nil)) == nada, "\(trecho)")
            #expect(Self.veus(Self.lugar(dentro, trecho)) == nada, "\(trecho)")
        }
        // Número que não é finito não cabe em lugar nenhum.
        let ruins = [
            CGRect(x: CGFloat.nan, y: 100, width: 80, height: 30),
            CGRect(x: 100, y: 100, width: CGFloat.nan, height: 30),
            CGRect(x: 100, y: 100, width: 80, height: CGFloat.infinity),
            CGRect(x: -CGFloat.infinity, y: 100, width: 80, height: 30),
        ]
        for trecho in ruins {
            #expect(Self.veus(Self.lugar(trecho, dentro)) == nada, "\(trecho)")
            #expect(Self.veus(Self.lugar(dentro, trecho)) == nada, "\(trecho)")
        }
    }

    /// O recorte vai de 100 a 300 e de 100 a 220.
    @Test("O botão tem contorno dentro e fora do recorte. Na leitura da versão 4, só fora")
    func contornoDoBotao() {
        let contornos = { (botao: CGRect?, sempre: Bool) in
            Veu.deCadaJanela(
                Self.lugar(Self.recorte, botao), monitor: 0, monitores: [Self.um, Self.outro],
                botaoSempreAceso: sempre)[0]?.furos.map(\.contorno)
        }
        let inteiroDentro = [
            // No meio, encostado por dentro em cada borda e do tamanho do recorte.
            CGRect(x: 150, y: 150, width: 60, height: 20),
            CGRect(x: 100, y: 150, width: 60, height: 20),
            CGRect(x: 240, y: 150, width: 60, height: 20),
            CGRect(x: 150, y: 100, width: 60, height: 20),
            CGRect(x: 150, y: 200, width: 60, height: 20),
            Self.recorte,
        ]
        let comParteFora = [
            // Passa 1 ponto de cada borda, encosta por fora e fica longe.
            CGRect(x: 99, y: 150, width: 60, height: 20),
            CGRect(x: 241, y: 150, width: 60, height: 20),
            CGRect(x: 150, y: 99, width: 60, height: 20),
            CGRect(x: 150, y: 201, width: 60, height: 20),
            CGRect(x: 300, y: 150, width: 60, height: 20),
            Self.botao,
        ]
        // Passa de cada borda do recorte por meio centésimo de ponto, que é resto de conta e
        // ainda conta como dentro, e por dois centésimos, que já é parte fora.
        let porUmResto = [
            CGRect(x: 99.995, y: 150, width: 60, height: 20),
            CGRect(x: 240.005, y: 150, width: 60, height: 20),
            CGRect(x: 150, y: 99.995, width: 60, height: 20),
            CGRect(x: 150, y: 200.005, width: 60, height: 20),
        ]
        let porPouco = [
            CGRect(x: 99.98, y: 150, width: 60, height: 20),
            CGRect(x: 240.02, y: 150, width: 60, height: 20),
            CGRect(x: 150, y: 99.98, width: 60, height: 20),
            CGRect(x: 150, y: 200.02, width: 60, height: 20),
        ]
        for botao in inteiroDentro + porUmResto + comParteFora + porPouco {
            #expect(contornos(botao, true) == [true, true], "\(botao)")
        }
        // Na leitura da versão 4, o botão que está inteiro dentro do recorte perde o contorno
        // próprio. O recorte nunca perde o dele.
        for botao in inteiroDentro + porUmResto {
            #expect(contornos(botao, false) == [true, false], "\(botao)")
        }
        for botao in comParteFora + porPouco {
            #expect(contornos(botao, false) == [true, true], "\(botao)")
        }
        // Sem recorte, o botão tem contorno nas duas leituras.
        for sempre in [true, false] {
            let so = Veu.deCadaJanela(
                Self.lugar(nil, Self.botao), monitor: 0, monitores: [Self.um],
                botaoSempreAceso: sempre)
            #expect(so[0]?.furos == [Furo(lugar: Self.botao, contorno: true)])
        }
        // O que vale no app é o botão sempre com contorno.
        #expect(Veu.botaoSempreAceso)
        let noApp = Self.veus(Self.lugar(Self.recorte, inteiroDentro[0]))[0]
        #expect(noApp?.furos.map(\.contorno) == [true, true])
    }

    @Test("O canto tem 10 pt, ou a metade do lado menor. O traço fica a 3 pt do trecho claro")
    func medidasDoContorno() {
        // Os números do protótipo: cantos de 10 pt, contorno de 2 pt a 2 pt do trecho claro, e o
        // véu em `rgb(4 5 4)` cobrindo 76% da luz.
        #expect(Veu.canto == 10)
        #expect(Veu.espessura == 2)
        #expect(Veu.afastado == 3)
        #expect(Veu.opacidade == 0.76)
        #expect(Veu.cor == SIMD3<Float>(4, 5, 4) / 255)
        let canto = { (largura: CGFloat, altura: CGFloat) in
            Furo(lugar: CGRect(x: 50, y: 60, width: largura, height: altura)).canto
        }
        #expect(canto(200, 120) == 10)
        #expect(canto(20, 20) == 10)
        // Estreito ou baixo, o canto é a metade do lado menor.
        #expect(canto(12, 120) == 6)
        #expect(canto(200, 8) == 4)
        #expect(canto(6, 8) == 3)
        // O meio do traço: 3 pt para fora de cada lado.
        #expect(
            Furo(lugar: CGRect(x: 50, y: 60, width: 200, height: 120)).traco
                == CGRect(x: 47, y: 57, width: 206, height: 126))
    }

    @Test("Com a área de outro monitor, o véu não sai da janela nem passa do alto dela")
    func areaDeOutraHora() {
        // Antes de o aviso de mudança de monitor chegar, a janela pode ser a de antes e a área,
        // a de agora. O segundo monitor é o da ação, e o primeiro só escurece.
        let lugar = Self.lugar(CGRect(x: 700, y: 160, width: 80, height: 30), nil)
        let noPrimeiro = { (area: CGRect) in
            Self.veus(lugar, monitor: 1, [(janela: Self.um.janela, area: area), Self.outro])[0]?
                .escuro
        }
        // A área começa acima da janela: o véu começa no alto dela.
        #expect(
            noPrimeiro(CGRect(x: 0, y: -50, width: 600, height: 300))
                == CGRect(x: 0, y: 0, width: 600, height: 400))
        // A área começa abaixo da janela: não sobra nada para escurecer.
        #expect(
            noPrimeiro(CGRect(x: 0, y: 450, width: 600, height: 100))
                == CGRect(x: 0, y: 400, width: 600, height: 0))
        // No monitor da ação, sem parte escura não há onde caber o recorte: nada é desenhado.
        let abaixo = CGRect(x: 600, y: 400, width: 500, height: 90)
        let semEscuro: [Veu.Monitor] = [Self.um, (janela: Self.outro.janela, area: abaixo)]
        #expect(Self.veus(lugar, monitor: 1, semEscuro) == [nil, nil])
        // O monitor cresceu e a janela ainda é a de antes, de 600 por 400. O trecho que cabe na
        // área nova e fica fora da janela não desenha nada: a janela escureceria inteira, com o
        // que vai ser enviado fora dela.
        let crescida: [Veu.Monitor] = [
            (janela: Self.um.janela, area: CGRect(x: 0, y: 10, width: 1000, height: 790))
        ]
        let foraDaJanela = [
            CGRect(x: 700, y: 100, width: 80, height: 30),
            CGRect(x: 100, y: 500, width: 80, height: 30),
        ]
        for trecho in foraDaJanela {
            #expect(Self.veus(Self.lugar(trecho, nil), crescida) == [nil], "\(trecho)")
            #expect(Self.veus(Self.lugar(nil, trecho), crescida) == [nil], "\(trecho)")
            #expect(Self.veus(Self.lugar(Self.recorte, trecho), crescida) == [nil], "\(trecho)")
        }
        // O que está na janela continua aparecendo com a área maior.
        #expect(
            Self.veus(Self.lugar(Self.recorte, nil), crescida)[0]?.furos
                == [Furo(lugar: Self.recorte)])
    }

    @Test("Um resto de arredondamento na borda não recusa o resultado da conta do lugar")
    func restoDeArredondamento() throws {
        // Um monitor de 1440 por 900 à esquerda do principal, que começa em x -1000 e vai até
        // 440. A conta do lugar corta o envio na borda e guarda a largura como a borda menos o
        // x. A soma de volta pode passar da borda por um resto: aqui, dá 440,00000000000006.
        let janela = CGRect(x: -1000, y: 0, width: 1440, height: 900)
        let area = CGRect(x: -1000, y: 25, width: 1440, height: 875)
        let aEsquerda: [Veu.Monitor] = [(janela: janela, area: area)]
        let doEnvio = { (x: CGFloat) in
            Lugar(
                .pedindoConfirmacao, em: area,
                envio: CGRect(x: x, y: 300, width: 900, height: 200), altura: { _, _ in 96 })
        }
        let exemplo = try #require(doEnvio(-109.2).recorte)
        #expect(exemplo.maxX > 440)
        #expect(exemplo.maxX < 440.01)
        // O trecho claro é medido do canto da janela, que começa em x -1000.
        #expect(
            Self.veus(doEnvio(-109.2), aEsquerda)[0]?.furos
                == [Furo(lugar: exemplo.offsetBy(dx: 1000, dy: 0))])
        // De décimo em décimo de ponto, todo resultado da conta do lugar aparece.
        var recusados: [CGFloat] = []
        for decimo in -1300 ... -900 {
            let lugar = doEnvio(CGFloat(decimo) / 10)
            if lugar.recorte != nil, Self.veus(lugar, aEsquerda) == [nil] {
                recusados.append(CGFloat(decimo) / 10)
            }
        }
        #expect(recusados.isEmpty, "\(recusados)")
    }
}
