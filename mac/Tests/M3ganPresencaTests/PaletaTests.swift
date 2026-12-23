import M3ganNucleo
import Testing

@testable import M3ganPresenca

@Suite("Cores do protótipo")
struct PaletaTests {
    private func bytes(_ cor: SIMD3<Float>) -> [Int] {
        [cor.x, cor.y, cor.z].map { Int(($0 * 255).rounded()) }
    }

    @Test("As quatro cores são as do protótipo")
    func cores() {
        #expect(bytes(Paleta.osso) == [0xEC, 0xE8, 0xD8])
        #expect(bytes(Paleta.preto) == [0x0D, 0x0F, 0x0D])
        #expect(bytes(Paleta.amarelo) == [0xFF, 0xC7, 0x26])
        #expect(bytes(Paleta.vermelho) == [0xE0, 0x26, 0x1A])
    }

    @Test("A etiqueta usa a cor que a parte comum deu")
    func etiqueta() {
        #expect(Paleta.etiqueta(.osso) == Paleta.osso)
        #expect(Paleta.etiqueta(.amarelo) == Paleta.amarelo)
        #expect(Paleta.etiqueta(.vermelho) == Paleta.vermelho)
    }

    @Test("A luz dos olhos tem os valores do protótipo")
    func luzDosOlhos() {
        #expect(Paleta.luzDosOlhos(.osso) == [0.80, 0.92, 0.86])
        #expect(Paleta.luzDosOlhos(.amarelo) == [1, 0.76, 0.14])
        #expect(Paleta.luzDosOlhos(.vermelho) == [1, 0.15, 0.08])
    }
}
