import Foundation
import M3ganNucleo
import Testing

@testable import M3ganPresenca

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Um monitor à direita de outro. A origem não é zero, para a conta que esquecer de somá-la
/// reprovar. Vai de 40 a 1480 na horizontal e de 30 a 900 na vertical.
private let area = CGRect(x: 40, y: 30, width: 1440, height: 870)

/// O tamanho inventado do verbo escrito.
private let escrito = CGSize(width: 70, height: 21)

private func r(_ x: CGFloat, _ y: CGFloat, _ largura: CGFloat, _ altura: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: largura, height: altura)
}

private func mira(_ alvo: CGRect, em a: CGRect = area, _ verbo: Verbo? = .clicando) -> Mira? {
    Mira(alvo: alvo, em: a, verbo: verbo.map { ($0, escrito) })
}

private func dentro(_ r: CGRect, _ a: CGRect) -> Bool {
    r.minX >= a.minX && r.maxX <= a.maxX && r.minY >= a.minY && r.maxY <= a.maxY
}

/// Encostar não conta.
private func cruza(_ a: CGRect, _ b: CGRect) -> Bool {
    a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
}

@Suite("Verbo de cada ação")
struct VerboTests {
    @Test("Os verbos aprovados são quatro, e o texto de cada um é o próprio nome")
    func aprovados() {
        #expect(Verbo.allCases.map(\.rawValue) == ["abrindo", "lendo", "escrevendo", "clicando"])
    }

    @Test("Abrir, clicar e escrever têm verbo. Apertar teclas e rolar ainda não têm")
    func deCadaAcao() {
        #expect(Verbo(.abrir("Correio")) == .abrindo)
        #expect(Verbo(.clicar("Enviar")) == .clicando)
        #expect(Verbo(.escrever(alvo: "Assunto", texto: "Relatório de quinta")) == .escrevendo)
        #expect(Verbo(.apertar(["cmd", "s"])) == nil)
        #expect(Verbo(.rolar(3)) == nil)
    }

    @Test("O verbo vem do tipo da ação, nunca do texto que ela carrega")
    func semLerOTexto() {
        #expect(Verbo(.abrir("clicando")) == .abrindo)
        #expect(Verbo(.clicar("escrevendo")) == .clicando)
        #expect(Verbo(.escrever(alvo: "abrindo", texto: "lendo")) == .escrevendo)
        #expect(Verbo(.apertar(["clicando", "lendo"])) == nil)
    }
}

@Suite("Marca do alvo")
struct MiraTests {
    @Test("No meio do monitor, os colchetes ficam a 5 pt do alvo e o verbo, 3 pt acima deles")
    func noMeio() throws {
        let marca = try #require(mira(r(500, 400, 200, 40)))
        #expect(marca.colchetes == r(495, 395, 210, 50))
        #expect(marca.braco == CGSize(width: 15, height: 15))
        #expect(marca.verbo == .clicando)
        #expect(marca.etiqueta == r(495, 371, 70, 21))
    }

    @Test("As medidas do traço são as do protótipo")
    func medidas() {
        #expect(Mira.folga == 5)
        #expect(Mira.espessura == 2)
    }

    @Test("Ação sem verbo aprovado ganha os colchetes, sem verbo")
    func semVerbo() throws {
        let marca = try #require(mira(r(500, 400, 200, 40), nil))
        #expect(marca.colchetes == r(495, 395, 210, 50))
        #expect(marca.braco == CGSize(width: 15, height: 15))
        #expect(marca.verbo == nil && marca.etiqueta == nil)
        // Sem o argumento, vale o mesmo.
        #expect(Mira(alvo: r(500, 400, 200, 40), em: area) == marca)
    }

    @Test("O verbo fica em cima enquanto couber abaixo do alto da área. Senão, vai para baixo")
    func verboEmbaixo() throws {
        // Com o alvo em 59, os colchetes começam em 54 e o verbo cabe justo: de 30 a 51.
        let justo = try #require(mira(r(500, 59, 200, 40)))
        #expect(justo.etiqueta == r(495, 30, 70, 21))
        // Meio ponto acima, não cabe mais. Os colchetes acabam em 103,5 e o verbo vem 3 pt depois.
        let embaixo = try #require(mira(r(500, 58.5, 200, 40)))
        #expect(embaixo.colchetes == r(495, 53.5, 210, 50))
        #expect(embaixo.etiqueta == r(495, 106.5, 70, 21))
    }

    @Test("Perto da borda da direita, o verbo recua para caber")
    func verboRecua() throws {
        let marca = try #require(mira(r(1440, 400, 30, 20)))
        #expect(marca.colchetes == r(1435, 395, 40, 30))
        #expect(marca.etiqueta == r(1410, 371, 70, 21))
        // Com os colchetes em 1410, o verbo cabe justo e não recua.
        let justo = try #require(mira(r(1415, 400, 30, 20)))
        #expect(justo.etiqueta == r(1410, 371, 70, 21))
    }

    @Test("No canto do monitor, os colchetes param na borda")
    func noCanto() throws {
        // Alvo, colchetes e lugar do verbo, nos quatro cantos.
        let casos = [
            (r(40, 30, 100, 50), r(40, 30, 105, 55), r(40, 88, 70, 21)),
            (r(1430, 30, 50, 20), r(1425, 30, 55, 25), r(1410, 58, 70, 21)),
            (r(1400, 860, 80, 40), r(1395, 855, 85, 45), r(1395, 831, 70, 21)),
            (r(40, 880, 60, 20), r(40, 875, 65, 25), r(40, 851, 70, 21)),
        ]
        for (alvo, colchetes, etiqueta) in casos {
            let marca = try #require(mira(alvo), "\(alvo)")
            #expect(marca.colchetes == colchetes, "\(alvo)")
            #expect(marca.etiqueta == etiqueta, "\(alvo)")
        }
    }

    @Test("Do alvo que sai pela borda, a marca envolve só a parte à vista")
    func saindoPelaBorda() throws {
        // Alvo, colchetes e lugar do verbo, saindo por cada um dos quatro lados.
        let casos = [
            (r(0, 400, 100, 50), r(40, 395, 65, 60), r(40, 371, 70, 21)),
            (r(500, 0, 100, 60), r(495, 30, 110, 35), r(495, 68, 70, 21)),
            (r(1450, 400, 100, 50), r(1445, 395, 35, 60), r(1410, 371, 70, 21)),
            (r(500, 880, 100, 60), r(495, 875, 110, 25), r(495, 851, 70, 21)),
        ]
        for (alvo, colchetes, etiqueta) in casos {
            let marca = try #require(mira(alvo), "\(alvo)")
            #expect(marca.colchetes == colchetes, "\(alvo)")
            #expect(marca.etiqueta == etiqueta, "\(alvo)")
        }
    }

    @Test(
        "Alvo sem tamanho ou fora do monitor não ganha marca",
        arguments: [
            // Largura ou altura zero, ou negativa.
            r(500, 400, 0, 40), r(500, 400, 200, 0), r(500, 400, -200, 40), r(500, 400, 200, -40),
            // Fora por cada um dos quatro lados.
            r(-200, 400, 100, 50), r(1500, 400, 100, 50), r(500, -100, 100, 50),
            r(500, 950, 100, 50),
            // Fora por menos do que a folga dos colchetes.
            r(0, 400, 37, 50), r(1483, 400, 50, 50), r(500, 0, 100, 27), r(500, 903, 100, 50),
            // Encostado na borda, pelo lado de fora.
            r(0, 400, 40, 50), r(1480, 400, 50, 50), r(500, 0, 100, 30), r(500, 900, 100, 50),
        ])
    func semMarca(alvo: CGRect) {
        #expect(mira(alvo) == nil)
    }

    @Test("Alvo com número que não é finito não ganha marca")
    func naoFinito() {
        for ruim in [CGFloat.nan, .infinity, -.infinity] {
            #expect(mira(r(ruim, 400, 200, 40)) == nil, "x \(ruim)")
            #expect(mira(r(500, ruim, 200, 40)) == nil, "y \(ruim)")
            #expect(mira(r(500, 400, ruim, 40)) == nil, "largura \(ruim)")
            #expect(mira(r(500, 400, 200, ruim)) == nil, "altura \(ruim)")
        }
    }

    @Test("Quando o verbo não cabe nem em cima nem embaixo, ele vai para dentro do alvo")
    func verboDentro() throws {
        // O alvo do tamanho do monitor: os colchetes são a própria área.
        let cheio = try #require(mira(area))
        #expect(cheio.colchetes == area)
        #expect(cheio.etiqueta == r(45, 35, 70, 21))
        // Maior do que o monitor para todos os lados: o mesmo.
        #expect(mira(r(0, 0, 2000, 1000)) == cheio)
        // Um alvo alto, que não encosta nas bordas.
        let alto = try #require(mira(r(300, 40, 200, 850)))
        #expect(alto.colchetes == r(295, 35, 210, 860))
        #expect(alto.etiqueta == r(300, 40, 70, 21))
        // Estreito e encostado na borda da direita: o verbo recua para caber.
        let estreito = try #require(mira(r(1460, 30, 20, 870)))
        #expect(estreito.colchetes == r(1455, 30, 25, 870))
        #expect(estreito.etiqueta == r(1410, 35, 70, 21))
    }

    @Test("O verbo fica embaixo enquanto couber acima do pé da área")
    func limiteDeBaixo() throws {
        // Os colchetes acabam em 876 e o verbo cabe justo: de 879 a 900.
        let justo = try #require(mira(r(300, 40, 200, 831)))
        #expect(justo.etiqueta == r(295, 879, 70, 21))
        // Meio ponto a mais, e ele vai para dentro.
        let dentro = try #require(mira(r(300, 40, 200, 831.5)))
        #expect(dentro.etiqueta == r(300, 40, 70, 21))
    }

    @Test("Numa área baixa, o verbo dentro do alvo sobe para não sair dela")
    func verboDentroDeAreaBaixa() throws {
        let marca = try #require(mira(r(10, 2, 50, 20), em: r(0, 0, 400, 24)))
        #expect(marca.colchetes == r(5, 0, 60, 24))
        #expect(marca.etiqueta == r(10, 3, 70, 21))
    }

    @Test("Numa marca pequena, o braço do colchete não passa do lado dela")
    func marcaPequena() throws {
        // Alvo, colchetes e os braços na horizontal e na vertical.
        let casos = [
            (r(700, 500, 4, 4), r(695, 495, 14, 14), CGSize(width: 14, height: 14)),
            (r(700, 500, 100, 4), r(695, 495, 110, 14), CGSize(width: 15, height: 14)),
            (r(700, 500, 4, 100), r(695, 495, 14, 110), CGSize(width: 14, height: 15)),
            (r(700, 500, 5, 5), r(695, 495, 15, 15), CGSize(width: 15, height: 15)),
            (r(40, 30, 1, 1), r(40, 30, 6, 6), CGSize(width: 6, height: 6)),
        ]
        for (alvo, colchetes, braco) in casos {
            let marca = try #require(mira(alvo), "\(alvo)")
            #expect(marca.colchetes == colchetes, "\(alvo)")
            #expect(marca.braco == braco, "\(alvo)")
        }
    }

    @Test("O verbo que não cabe na área fica de fora, e os colchetes continuam")
    func verboQueNaoCabe() throws {
        // Área mais estreita do que o verbo.
        let estreita = try #require(mira(r(10, 100, 30, 30), em: r(0, 0, 69.5, 400)))
        #expect(estreita.colchetes == r(5, 95, 40, 40))
        #expect(estreita.verbo == nil && estreita.etiqueta == nil)
        // Com a largura exata do verbo, ele cabe.
        let justa = try #require(mira(r(10, 100, 30, 30), em: r(0, 0, 70, 400)))
        #expect(justa.verbo == .clicando)
        #expect(justa.etiqueta == r(0, 71, 70, 21))
        // Área mais baixa do que o verbo.
        let baixa = try #require(mira(r(100, 5, 30, 10), em: r(0, 0, 400, 20.5)))
        #expect(baixa.colchetes == r(95, 0, 40, 20))
        #expect(baixa.verbo == nil && baixa.etiqueta == nil)
        // Com a altura exata do verbo, ele cabe.
        let rasa = try #require(mira(r(100, 5, 30, 10), em: r(0, 0, 400, 21)))
        #expect(rasa.verbo == .clicando)
        #expect(rasa.etiqueta == r(100, 0, 70, 21))
    }

    @Test("Numa grade de monitores e alvos, nada sai do monitor e todo alvo à vista ganha marca")
    func grade() {
        let areas = [
            area, r(0, 25, 1280, 775), r(-1920, 0, 1920, 1080), r(0, 0, 120, 90), r(0, 0, 60, 18),
        ]
        let tamanhos: [CGSize] = [
            CGSize(width: 1, height: 1), CGSize(width: 40, height: 20),
            CGSize(width: 300, height: 200), CGSize(width: 3000, height: 2000),
        ]
        var marcas = 0
        for a in areas {
            for tamanho in tamanhos {
                for i in -2...12 {
                    for j in -2...12 {
                        let alvo = CGRect(
                            x: a.minX + a.width * CGFloat(i) / 10 - tamanho.width / 2,
                            y: a.minY + a.height * CGFloat(j) / 10 - tamanho.height / 2,
                            width: tamanho.width, height: tamanho.height)
                        let nota = "\(alvo) em \(a)"
                        guard let marca = mira(alvo, em: a, .escrevendo) else {
                            #expect(!cruza(alvo, a), "\(nota)")
                            continue
                        }
                        marcas += 1
                        #expect(cruza(alvo, a), "\(nota)")
                        #expect(dentro(marca.colchetes, a), "\(nota)")
                        // A parte do alvo que está à vista fica dentro dos colchetes.
                        #expect(dentro(alvo.intersection(a), marca.colchetes), "\(nota)")
                        #expect(
                            marca.braco.width <= min(15, marca.colchetes.width)
                                && marca.braco.height <= min(15, marca.colchetes.height),
                            "\(nota)")
                        #expect(marca.braco.width > 0 && marca.braco.height > 0, "\(nota)")
                        let cabe = escrito.width <= a.width && escrito.height <= a.height
                        #expect((marca.verbo == .escrevendo) == cabe, "\(nota)")
                        #expect((marca.etiqueta != nil) == cabe, "\(nota)")
                        guard let etiqueta = marca.etiqueta else { continue }
                        #expect(etiqueta.size == escrito && dentro(etiqueta, a), "\(nota)")
                        // Com lugar em cima ou embaixo, o verbo não fica sobre os colchetes.
                        let emCima = marca.colchetes.minY - 3 - escrito.height >= a.minY
                        let embaixo = marca.colchetes.maxY + 3 + escrito.height <= a.maxY
                        if emCima {
                            #expect(etiqueta.maxY == marca.colchetes.minY - 3, "\(nota)")
                        } else if embaixo {
                            #expect(etiqueta.minY == marca.colchetes.maxY + 3, "\(nota)")
                        } else {
                            #expect(cruza(etiqueta, marca.colchetes), "\(nota)")
                        }
                    }
                }
            }
        }
        #expect(marcas > 2000)
    }
}
