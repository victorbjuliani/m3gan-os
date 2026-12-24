import Foundation
import Testing

@testable import M3ganPresenca

private let outras = Expressao.allCases.filter { $0 != .esperando }

@Suite("Etiqueta na espera")
struct EtiquetaNaEsperaTests {
    @Test("Os tempos são os do protótipo")
    func tempos() {
        #expect(EtiquetaNaEspera.prazo == 6)
        #expect(EtiquetaNaEspera.novaTentativa == 2.5)
    }

    @Test("Antes da primeira expressão, a etiqueta está aberta e não há contagem")
    func deInicio() {
        var etiqueta = EtiquetaNaEspera()
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
        etiqueta.conferir(agora: 1000, segura: false)
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
        etiqueta.mostrar(agora: 1001)
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
    }

    @Test("A etiqueta se recolhe 6 segundos depois de ela entrar na espera")
    func recolhe() {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: .esperando, agora: 100)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 106)
        etiqueta.conferir(agora: 105.9, segura: false)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 106)
        etiqueta.conferir(agora: 106, segura: false)
        #expect(etiqueta.recolhida && etiqueta.proxima == nil)
        // Recolhida, conferir de novo não muda nada.
        etiqueta.conferir(agora: 500, segura: true)
        #expect(etiqueta.recolhida && etiqueta.proxima == nil)
    }

    @Test("Enquanto a pessoa segura a etiqueta, a regra tenta de novo a cada 2,5 segundos")
    func segura() {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: .esperando, agora: 100)
        // Segurar antes da hora não troca os 6 segundos pela nova tentativa.
        etiqueta.conferir(agora: 103, segura: true)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 106)
        etiqueta.conferir(agora: 106, segura: true)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 108.5)
        // Antes da nova hora, nada muda, com a etiqueta segura ou solta.
        etiqueta.conferir(agora: 107, segura: true)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 108.5)
        etiqueta.conferir(agora: 108.4, segura: false)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 108.5)
        etiqueta.conferir(agora: 108.5, segura: true)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 111)
        etiqueta.conferir(agora: 111, segura: false)
        #expect(etiqueta.recolhida && etiqueta.proxima == nil)
    }

    @Test("Conferida com atraso, a nova tentativa conta da hora da conferência")
    func comAtraso() {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: .esperando, agora: 100)
        etiqueta.conferir(agora: 107, segura: true)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 109.5)
    }

    @Test("O ponteiro no aviso da barra de menus traz a etiqueta de volta e recomeça os 6 segundos")
    func mostrar() {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: .esperando, agora: 100)
        etiqueta.conferir(agora: 106, segura: false)
        #expect(etiqueta.recolhida)
        etiqueta.mostrar(agora: 130)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 136)
        // Com a etiqueta aberta, a contagem também recomeça.
        etiqueta.mostrar(agora: 133)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 139)
        etiqueta.conferir(agora: 138.9, segura: false)
        #expect(!etiqueta.recolhida)
        etiqueta.conferir(agora: 139, segura: false)
        #expect(etiqueta.recolhida)
    }

    @Test("Fora da espera, a etiqueta fica aberta", arguments: outras)
    func foraDaEspera(expressao: Expressao) {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: expressao, agora: 100)
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
        etiqueta.conferir(agora: 1000, segura: false)
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
        // O aviso da barra não começa contagem fora da espera.
        etiqueta.mostrar(agora: 1001)
        #expect(!etiqueta.recolhida && etiqueta.proxima == nil)
        etiqueta.conferir(agora: 2000, segura: false)
        #expect(!etiqueta.recolhida)
    }

    @Test("Sair da espera cancela a contagem e abre a etiqueta", arguments: outras)
    func sairDaEspera(expressao: Expressao) {
        // No meio da contagem.
        var contando = EtiquetaNaEspera()
        contando.mudou(para: .esperando, agora: 100)
        contando.mudou(para: expressao, agora: 103)
        #expect(!contando.recolhida && contando.proxima == nil)
        contando.conferir(agora: 106, segura: false)
        #expect(!contando.recolhida)
        // Com a etiqueta recolhida.
        var recolhida = EtiquetaNaEspera()
        recolhida.mudou(para: .esperando, agora: 100)
        recolhida.conferir(agora: 106, segura: false)
        #expect(recolhida.recolhida)
        recolhida.mudou(para: expressao, agora: 110)
        #expect(!recolhida.recolhida && recolhida.proxima == nil)
        recolhida.mostrar(agora: 111)
        #expect(recolhida.proxima == nil)
    }

    @Test("Voltar para a espera recomeça a contagem")
    func voltarParaAEspera() {
        var etiqueta = EtiquetaNaEspera()
        etiqueta.mudou(para: .esperando, agora: 100)
        etiqueta.mudou(para: .esperando, agora: 104)
        #expect(etiqueta.proxima == 110)
        etiqueta.conferir(agora: 106, segura: false)
        #expect(!etiqueta.recolhida)
        etiqueta.conferir(agora: 110, segura: false)
        #expect(etiqueta.recolhida)
        // Recolhida, a volta para a espera abre a etiqueta.
        etiqueta.mudou(para: .esperando, agora: 200)
        #expect(!etiqueta.recolhida && etiqueta.proxima == 206)
    }
}

@Suite("Rosto na espera")
struct RostoNaEsperaTests {
    /// Um rosto de 250 pt, com o centro quase na borda de baixo. A distância é medida 45 pt
    /// acima do centro, em 1300 por 835. Perto é a menos de 200 pt, e longe, a 262,5 pt ou mais.
    private static let centro = CGPoint(x: 1300, y: 880)
    private static let tamanho: CGFloat = 250

    private static func naEspera() -> RostoNaEspera {
        var rosto = RostoNaEspera()
        rosto.mudou(para: .esperando)
        return rosto
    }

    /// Leva o ponteiro a um ponto dado pela distância ao ponto de medida, de lado e para cima.
    private static func move(_ rosto: inout RostoNaEspera, _ dx: CGFloat, _ dy: CGFloat) {
        rosto.moveu(
            ponteiro: CGPoint(x: 1300 - dx, y: 835 - dy), rosto: centro, tamanho: tamanho)
    }

    @Test("As medidas são as do protótipo")
    func medidas() {
        #expect(RostoNaEspera.perto == 0.8)
        #expect(RostoNaEspera.longe == 1.05)
        #expect(RostoNaEspera.descida == 0.27)
        #expect(RostoNaEspera.acimaDoCentro == 0.18)
    }

    @Test("O rosto se abaixa quando o ponteiro chega a menos de 0,8 vez o tamanho dele")
    func abaixa() {
        var rosto = Self.naEspera()
        #expect(!rosto.abaixado && rosto.desce(250) == 0)
        Self.move(&rosto, 200, 0)
        #expect(!rosto.abaixado)
        Self.move(&rosto, 199.5, 0)
        #expect(rosto.abaixado)
        // Abaixado, desce 0,27 vez o próprio tamanho.
        #expect(abs(rosto.desce(250) - 67.5) < 1e-9)
        #expect(abs(rosto.desce(100) - 27) < 1e-9)
    }

    @Test("Abaixado, o rosto só volta quando o ponteiro chega a 1,05 vez o tamanho")
    func volta() {
        var rosto = Self.naEspera()
        Self.move(&rosto, 199.5, 0)
        Self.move(&rosto, 230, 0)
        #expect(rosto.abaixado)
        Self.move(&rosto, 262, 0)
        #expect(rosto.abaixado)
        Self.move(&rosto, 262.5, 0)
        #expect(!rosto.abaixado && rosto.desce(250) == 0)
        // De volta em cima, a mesma distância de antes não o abaixa de novo.
        Self.move(&rosto, 230, 0)
        #expect(!rosto.abaixado)
    }

    @Test("Com o ponteiro parado na borda, o rosto não treme")
    func semTremer() {
        var rosto = Self.naEspera()
        for _ in 0..<5 {
            Self.move(&rosto, 199.5, 0)
            #expect(rosto.abaixado)
        }
        for _ in 0..<5 {
            Self.move(&rosto, 200.5, 0)
            #expect(rosto.abaixado)
        }
        Self.move(&rosto, 300, 0)
        for _ in 0..<5 {
            Self.move(&rosto, 200.5, 0)
            #expect(!rosto.abaixado)
        }
    }

    @Test("A distância é medida 0,18 vez o tamanho acima do centro do rosto")
    func pontoDeMedida() {
        // 190 pt abaixo do centro: perto do centro, longe do ponto de medida.
        var embaixo = Self.naEspera()
        embaixo.moveu(
            ponteiro: CGPoint(x: 1300, y: 1070), rosto: Self.centro, tamanho: Self.tamanho)
        #expect(!embaixo.abaixado)
        // 240 pt acima do centro: longe do centro, perto do ponto de medida.
        var emCima = Self.naEspera()
        emCima.moveu(
            ponteiro: CGPoint(x: 1300, y: 640), rosto: Self.centro, tamanho: Self.tamanho)
        #expect(emCima.abaixado)
    }

    @Test("Na diagonal, vale a distância em linha reta")
    func naDiagonal() {
        // 120 de lado e 160 para cima dão 200 em linha reta.
        var rosto = Self.naEspera()
        Self.move(&rosto, 120, 160)
        #expect(!rosto.abaixado)
        Self.move(&rosto, 119, 159)
        #expect(rosto.abaixado)
        // Para o outro lado e para baixo, a conta é a mesma.
        var outro = Self.naEspera()
        Self.move(&outro, -120, -160)
        #expect(!outro.abaixado)
        Self.move(&outro, -119, -159)
        #expect(outro.abaixado)
    }

    @Test("Com outro rosto, a conta acompanha o lugar e o tamanho dele")
    func outroRosto() {
        // 100 pt de tamanho, centro em 600 por 400: a medida sai de 600 por 382.
        let centro = CGPoint(x: 600, y: 400)
        var rosto = Self.naEspera()
        rosto.moveu(ponteiro: CGPoint(x: 520, y: 382), rosto: centro, tamanho: 100)
        #expect(!rosto.abaixado)
        rosto.moveu(ponteiro: CGPoint(x: 521, y: 382), rosto: centro, tamanho: 100)
        #expect(rosto.abaixado)
        rosto.moveu(ponteiro: CGPoint(x: 600, y: 278), rosto: centro, tamanho: 100)
        #expect(rosto.abaixado)
        rosto.moveu(ponteiro: CGPoint(x: 600, y: 277), rosto: centro, tamanho: 100)
        #expect(!rosto.abaixado)
    }

    @Test("Quando o ponteiro sai do monitor, o rosto volta")
    func semPonteiro() {
        var rosto = Self.naEspera()
        Self.move(&rosto, 10, 0)
        #expect(rosto.abaixado)
        rosto.moveu(ponteiro: nil, rosto: Self.centro, tamanho: Self.tamanho)
        #expect(!rosto.abaixado)
    }

    @Test("Fora da espera, o rosto não se abaixa", arguments: outras)
    func foraDaEspera(expressao: Expressao) {
        var rosto = RostoNaEspera()
        rosto.mudou(para: expressao)
        Self.move(&rosto, 0, 0)
        #expect(!rosto.abaixado && rosto.desce(250) == 0)
        // Abaixado na espera, ele volta quando ela sai da espera, e o ponteiro não o abaixa mais.
        var antes = Self.naEspera()
        Self.move(&antes, 0, 0)
        #expect(antes.abaixado)
        antes.mudou(para: expressao)
        #expect(!antes.abaixado)
        Self.move(&antes, 0, 0)
        #expect(!antes.abaixado)
    }

    @Test("Antes da primeira expressão, o rosto não se abaixa")
    func deInicio() {
        var rosto = RostoNaEspera()
        // Recém-criado, antes de qualquer aviso, ele já está em cima.
        #expect(!rosto.abaixado && rosto.desce(250) == 0)
        Self.move(&rosto, 0, 0)
        #expect(!rosto.abaixado && rosto.desce(250) == 0)
    }

    @Test("Voltar para a espera põe o rosto em cima até o ponteiro se mexer de novo")
    func voltarParaAEspera() {
        var rosto = Self.naEspera()
        Self.move(&rosto, 0, 0)
        #expect(rosto.abaixado)
        rosto.mudou(para: .esperando)
        #expect(!rosto.abaixado)
        Self.move(&rosto, 0, 0)
        #expect(rosto.abaixado)
    }
}
