import Foundation

// No Mac, as contas do retângulo vêm do CoreGraphics. No Linux, do Foundation.
#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// O que chega aos controles da janela transparente que fica por cima dos outros apps.
public enum EntradaNaJanela {
    /// A folga em volta de cada controle, em pontos. É a mesma do Freefall.
    static let folga: CGFloat = 2
    /// A marca que o app põe em todo clique e em toda tecla que envia. São as letras "M3GAN OS".
    public static let marca: Int64 = 0x4D33_4741_4E20_4F53

    /// A janela deixa o mouse passar o tempo todo. Só o aceita com o ponteiro em cima de um
    /// controle dela, contando a folga e as quatro bordas. Controle sem tamanho não conta.
    public static func aceitaMouse(ponteiro: CGPoint, controles: [CGRect]) -> Bool {
        controles.contains { controle in
            controle.width > 0 && controle.height > 0
                && ponteiro.x >= controle.minX - folga && ponteiro.x <= controle.maxX + folga
                && ponteiro.y >= controle.minY - folga && ponteiro.y <= controle.maxY + folga
        }
    }

    /// Verdadeiro para o clique ou a tecla que o próprio app enviou, que chega com a marca dele.
    /// A janela descarta essa entrada, e nenhum controle dela a recebe.
    public static func doProprioApp(marca recebida: Int64) -> Bool {
        recebida == marca
    }
}
