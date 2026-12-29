import Foundation
import M3ganNucleo

/// O que a etiqueta mostra, sem desenho. O estado, o cabeçalho, a cor, o instante e a linha de
/// parar vêm da parte comum, numa `Mudanca`. A frase, a linha de apoio e os passos vêm de quem
/// conduz a tarefa. Os textos ficam como chegam: o valor não corta, não resume e não interpreta
/// marcação.
public struct ConteudoDaEtiqueta: Equatable, Sendable {
    /// Como um passo aparece na lista.
    public enum Situacao: Equatable, Sendable {
        case feito
        case atual
        case porFazer
    }

    public var estado: Estado
    /// O texto do cabeçalho, ao lado do tempo decorrido.
    public var cabecalho: String
    public var cor: Cor
    /// Quando o estado começou. O tempo do cabeçalho conta a partir dele.
    public var instante: Date
    /// O que ela diz, em letra grande.
    public var frase: String
    /// A linha de apoio, abaixo da frase. Sem ela, a etiqueta não mostra a linha.
    public var apoio: String?
    /// Os passos da tarefa, na ordem. Vazio fora de uma tarefa.
    public var passos: [String]
    /// A posição do passo atual em `passos`, a partir de zero. Quem conduz a tarefa a escolhe.
    public var atual: Int
    /// O texto do botão de parar. Sem ele, a etiqueta não mostra o botão.
    public var botaoDeParar: String?
    /// O texto do lembrete de parar. Sem botão e sem lembrete, a etiqueta não mostra a linha.
    public var lembreteDeParar: String?

    public init(
        _ mudanca: Mudanca, frase: String, apoio: String? = nil, passos: [String] = [],
        atual: Int = 0
    ) {
        estado = mudanca.estado
        cabecalho = mudanca.rotulo
        cor = mudanca.cor
        instante = mudanca.instante
        self.frase = frase
        self.apoio = apoio
        self.passos = passos
        self.atual = atual
        botaoDeParar = mudanca.botaoDeParar
        lembreteDeParar = mudanca.lembreteDeParar
    }

    /// A situação de cada passo, como no protótipo: os que vêm antes do atual estão feitos, e
    /// os que vêm depois, por fazer. Com a posição depois do último, todos estão feitos. Com a
    /// posição antes do primeiro, todos estão por fazer.
    public var situacoes: [Situacao] {
        passos.indices.map { $0 < atual ? .feito : $0 == atual ? .atual : .porFazer }
    }

    /// O tempo decorrido desde o instante do valor, como o cabeçalho o mostra.
    public func tempo(ate agora: Date) -> String {
        Self.tempo(desde: instante, ate: agora)
    }

    /// O texto do tempo do protótipo: os segundos inteiros até 59, como "12 s", e depois os
    /// minutos e os segundos, como "1 min 5 s". Não há unidade de hora: depois de uma hora, os
    /// minutos seguem contando. Com o instante depois de `agora`, que acontece quando o relógio
    /// do sistema é acertado para trás, o texto é "0 s". Uma diferença que não é número, ou que
    /// não cabe num inteiro, também dá "0 s".
    public static func tempo(desde instante: Date, ate agora: Date) -> String {
        let inteiros = Int(exactly: agora.timeIntervalSince(instante).rounded(.down)) ?? 0
        let segundos = max(0, inteiros)
        return segundos < 60 ? "\(segundos) s" : "\(segundos / 60) min \(segundos % 60) s"
    }
}
