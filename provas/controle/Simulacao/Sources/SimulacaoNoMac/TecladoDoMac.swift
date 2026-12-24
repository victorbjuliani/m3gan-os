import Carbon
import Simulacao

/// O teclado em uso, lido uma vez. Só traduz teclas: nada é apertado.
public struct TecladoDoMac: Teclado {
    public let nome: String
    private let combinacoes: [String: Combinacao]

    /// `nil` se o macOS não descreve o teclado, como em alguns métodos de entrada.
    @MainActor
    public init?() {
        self.init(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())
    }

    @MainActor
    init?(_ fonte: TISInputSource) {
        guard let nome = Self.propriedade(kTISPropertyLocalizedName, de: fonte) as? String,
            let layout = Self.propriedade(kTISPropertyUnicodeKeyLayoutData, de: fonte) as? Data
        else { return nil }
        var combinacoes: [String: Combinacao] = [:]
        // As mais simples primeiro, e a primeira que serve fica.
        for (shift, option) in [(false, false), (true, false), (false, true), (true, true)] {
            for tecla in UInt16(0)..<128 where !Self.semLetra.contains(tecla) {
                let caractere = Self.caractere(tecla, shift: shift, option: option, em: layout)
                let escrito = Self.caractere(tecla, shift: false, option: false, em: layout)
                guard !caractere.isEmpty, !escrito.isEmpty, combinacoes[caractere] == nil else { continue }
                combinacoes[caractere] = Combinacao(tecla: escrito.uppercased(), shift: shift, option: option)
            }
        }
        (self.nome, self.combinacoes) = (nome, combinacoes)
    }

    public func combinacao(para caractere: String) -> Combinacao? { combinacoes[caractere.lowercased()] }

    /// O bloco numérico repete algarismos que estão na fila de cima.
    private static let semLetra = Set(UInt16(65)...92)

    private static func propriedade(_ nome: CFString, de fonte: TISInputSource) -> AnyObject? {
        TISGetInputSourceProperty(fonte, nome).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }

    private static func caractere(_ tecla: UInt16, shift: Bool, option: Bool, em layout: Data) -> String {
        let modificadoras = (shift ? shiftKey : 0) | (option ? optionKey : 0)
        var (mortas, quantos, letras) = (UInt32(0), 0, [UniChar](repeating: 0, count: 4))
        let resposta = layout.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), tecla, UInt16(kUCKeyActionDown),
                UInt32(modificadoras >> 8) & 0xFF, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &mortas, letras.count, &quantos, &letras)
        }
        let texto = String(decoding: letras.prefix(quantos), as: UTF16.self)
        // Esc, setas e Return também têm um código, que não se vê.
        let invisivel = texto.unicodeScalars.contains { $0.properties.generalCategory == .control || $0 == " " }
        return resposta == noErr && !invisivel ? texto : ""
    }
}
