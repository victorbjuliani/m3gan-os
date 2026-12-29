import Foundation

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O que escurece um monitor no pedido de confirmação, parado, como no protótipo aprovado. As
/// medidas são em pontos, a partir do canto de cima da janela do monitor, com o y para baixo.
public struct Veu: Equatable, Sendable {
    /// Um trecho que fica claro: o recorte do que vai ser enviado ou o botão aceso.
    public struct Furo: Equatable, Sendable {
        public var lugar: CGRect
        /// O contorno vermelho em volta. Só falta na leitura da versão 4 do protótipo, no botão
        /// que está inteiro dentro do recorte.
        public var contorno = true

        /// O raio do canto: 10 pt, ou a metade do lado menor num trecho estreito ou baixo.
        public var canto: CGFloat { min(Veu.canto, lugar.width / 2, lugar.height / 2) }
        /// O meio do traço do contorno, que tem 2 pt e fica a 2 pt do trecho claro.
        public var traco: CGRect {
            CGRect(
                x: lugar.minX - Veu.afastado, y: lugar.minY - Veu.afastado,
                width: lugar.width + 2 * Veu.afastado, height: lugar.height + 2 * Veu.afastado)
        }
    }

    /// A parte escura: a largura inteira do monitor, da barra de menus para baixo, também sobre
    /// o Dock. Nada do véu é desenhado fora dela, nem o contorno.
    public var escuro: CGRect
    /// Vazio nos monitores em que ela não age, que só escurecem.
    public var furos: [Furo] = []

    public static let canto: CGFloat = 10
    public static let espessura: CGFloat = 2
    /// Do trecho claro ao meio do traço.
    public static let afastado: CGFloat = 3
    /// Quanto da luz da tela o véu cobre.
    public static let opacidade: CGFloat = 0.76
    /// O quase preto do véu no protótipo, `rgb(4 5 4)`.
    public static let cor = SIMD3<Float>(4, 5, 4) / 255
    /// Com `false`, vale a leitura da versão 4 do protótipo: o botão que está inteiro dentro do
    /// recorte fica sem contorno próprio.
    public static let botaoSempreAceso = true
}

extension Veu {
    /// A janela de um monitor e a área dele, sem a barra de menus, com a origem no canto de cima
    /// do monitor principal, como na conta do lugar.
    public typealias Monitor = (janela: CGRect, area: CGRect)

    /// O véu de cada janela, na ordem de `monitores`. No monitor da ação, com o recorte e o
    /// botão aceso claros. Nos outros, sem nada claro.
    ///
    /// Sai `nil` para todas, e nada é desenhado, quando a conta do lugar avisa que o botão
    /// ficaria coberto, quando o monitor da ação não está na lista, quando não há recorte nem
    /// botão e quando um dos dois não cabe na parte escura do monitor da ação. Sem esta última
    /// regra, a tela escureceria com o que vai ser enviado no escuro. Com o resultado e a janela
    /// do mesmo monitor e da mesma hora, os dois cabem: a conta do lugar corta os dois na área.
    /// Não cabem quando o resultado é de outro monitor, ou quando a janela e a área são uma de
    /// antes e a outra de depois de uma mudança de monitor. O que conta é a parte escura da
    /// janela, e não a área: o trecho na faixa de um Dock lateral cabe.
    ///
    /// - Parameters:
    ///   - lugar: o resultado da conta do lugar na área do monitor da ação.
    ///   - monitor: o monitor da ação, na ordem de `monitores`.
    public static func deCadaJanela(
        _ lugar: Lugar, monitor: Int, monitores: [Monitor],
        botaoSempreAceso: Bool = Veu.botaoSempreAceso
    ) -> [Veu?] {
        // A parte de cada janela que escurece, ainda nas medidas do monitor principal. O alto
        // da área é onde a barra de menus acaba. Até o aviso de mudança de monitor chegar, a
        // área pode ser de outro monitor: o véu não sai da janela nem passa do alto dela.
        let escuros = monitores.map { janela, area in
            let alto = min(max(area.minY, janela.minY), janela.maxY)
            return CGRect(x: janela.minX, y: alto, width: janela.width, height: janela.maxY - alto)
        }
        let claros = [lugar.recorte, lugar.aceso].compactMap { $0 }
        guard !lugar.botaoCoberto, !claros.isEmpty,
            let daAcao = escuros.indices.contains(monitor) ? escuros[monitor] : nil,
            claros.allSatisfy({ dentro($0, daAcao) })
        else { return monitores.map { _ in nil } }
        return escuros.enumerated().map { indice, escuro in
            let canto = monitores[indice].janela.origin
            let naJanela = { (r: CGRect) in
                CGRect(x: r.minX - canto.x, y: r.minY - canto.y, width: r.width, height: r.height)
            }
            var veu = Veu(escuro: naJanela(escuro))
            guard indice == monitor else { return veu }
            if let recorte = lugar.recorte { veu.furos.append(Furo(lugar: naJanela(recorte))) }
            if let aceso = lugar.aceso {
                let noRecorte = lugar.recorte.map { dentro(aceso, $0) } ?? false
                veu.furos.append(
                    Furo(lugar: naJanela(aceso), contorno: botaoSempreAceso || !noRecorte))
            }
            return veu
        }
    }
}

/// Verdadeiro se `r` está inteiro em `a`. Encostar na borda por dentro conta, e passar dela por
/// até um centésimo de ponto também: a conta do lugar guarda a largura como a borda menos o x,
/// e a soma de volta pode passar da borda por um resto de arredondamento.
private func dentro(_ r: CGRect, _ a: CGRect) -> Bool {
    let resto: CGFloat = 0.01
    return r.minX >= a.minX - resto && r.maxX <= a.maxX + resto && r.minY >= a.minY - resto
        && r.maxY <= a.maxY + resto
}
