import Foundation
import Testing

@testable import MedicaoDeVoz

@Suite("Aparelho e idioma")
struct AparelhoTests {
    @Test("Só há troca de microfone quando o aparelho muda", arguments: [
        ("a", "a", false), ("a", "b", true), ("a", nil, true),
    ] as [(String, String?, Bool)])
    func trocou(antes: String, agora: String?, esperado: Bool) {
        #expect(trocouDeMicrofone(antes: antes, agora: agora) == esperado)
    }

    @Test("Só o SpeechTranscriber depende do aparelho")
    func funciona() {
        #expect(Reconhecedor.speechTranscriber.funciona(comFala: true))
        #expect(!Reconhecedor.speechTranscriber.funciona(comFala: false))
        #expect(Reconhecedor.dictationTranscriber.funciona(comFala: false))
    }

    @Test("Só aceita o português do Brasil", arguments: [
        ("pt-BR", true), ("pt_BR", true), ("pt-PT", false), ("pt", false),
    ])
    func brasil(identificador: String, aceita: Bool) {
        #expect((soDoBrasil(Locale(identifier: identificador)) != nil) == aceita)
        #expect(soDoBrasil(nil) == nil)
    }
}
