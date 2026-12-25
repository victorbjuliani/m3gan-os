import Foundation

extension Textos {
    static func tempo(_ segundos: TimeInterval) -> String {
        let decimos = Int((max(0, segundos) * 10).rounded())
        if decimos < 600 { return "\(decimos / 10),\(decimos % 10) s" }
        let inteiros = Int(segundos.rounded())
        let (horas, minutos, resto) = (inteiros / 3600, inteiros / 60 % 60, inteiros % 60)
        if horas > 0 { return minutos == 0 ? "\(horas) h" : "\(horas) h \(minutos) min" }
        return resto == 0 ? "\(minutos) min" : "\(minutos) min \(resto) s"
    }

    /// De milionésimos de dólar: centavos a partir de dez, e quatro casas abaixo disso.
    static func custo(_ micros: Int?) -> String {
        guard let micros else { return "Não sei" }
        if micros <= 0 { return "US$ 0" }
        if micros < 50 { return "menos de US$ 0,0001" }
        let casas = micros < 100_000 ? 4 : 2
        let unidade = casas == 4 ? 100 : 10_000
        let partes = (micros + unidade / 2) / unidade
        let base = casas == 4 ? 10_000 : 100
        let fracao = String(partes % base)
        let zeros = String(repeating: "0", count: casas - fracao.count)
        return "US$ \(partes / base),\(zeros)\(fracao)"
    }

    /// De `AAAA-MM`.
    static func mes(_ mes: String) -> String {
        let nomes = [
            "Jan.", "Fev.", "Mar.", "Abr.", "Maio", "Jun.", "Jul.", "Ago.", "Set.", "Out.", "Nov.",
            "Dez.",
        ]
        let partes = mes.split(separator: "-")
        guard partes.count == 2, let numero = Int(partes[1]), nomes.indices.contains(numero - 1)
        else { return mes }
        return "\(nomes[numero - 1]) de \(partes[0])"
    }

    static func resultado(_ resultado: Pedido.Resultado) -> (nome: String, explicacao: String) {
        switch resultado {
        case .concluido: ("Concluído", "Conferi na tela que a tarefa terminou.")
        case .semConfirmacao:
            ("Sem confirmação", "Os passos acabaram, e eu não confirmei se a tarefa terminou.")
        case .parado: ("Parado", "A tarefa parou antes do fim.")
        case .recusado: ("Recusado", "Eu não fiz este pedido.")
        case .travou: ("Travou", "Não achei um caminho e parei.")
        }
    }
}
