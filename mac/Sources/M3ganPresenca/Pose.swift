import M3ganNucleo

/// Quanto susto o desenho dá. É um ajuste da pessoa.
public enum Susto: Sendable, CaseIterable {
    case leve, medio, pesado

    /// O número das contas do protótipo e quanto sobra do sorriso e da luz por baixo do rosto.
    var fatores: (nivel: Float, sorriso: Float, luzPorBaixo: Float) {
        switch self {
        case .leve: (0.35, 0.45, 0)
        case .medio: (0.7, 0.8, 0.75)
        case .pesado: (1, 1, 1)
        }
    }
}

/// As caras que ela faz. Nove são os estados da parte comum, e três não têm estado próprio.
public enum Expressao: Hashable, Sendable, CaseIterable {
    case esperando, ouvindo, pensando, trabalhando, pedindoConfirmacao, conferindoNaTela
    case concluido, semConfirmacao, travou
    /// Quando a pessoa responde não.
    case recusa
    /// Quando a pessoa manda parar.
    case parei
    /// Na travessia entre monitores.
    case surfe

    public init(_ estado: Estado) {
        self = switch estado {
        case .esperando: .esperando
        case .ouvindo: .ouvindo
        case .pensando: .pensando
        case .trabalhando: .trabalhando
        case .pedindoConfirmacao: .pedindoConfirmacao
        case .conferindoNaTela: .conferindoNaTela
        case .concluido: .concluido
        case .semConfirmacao: .semConfirmacao
        case .travou: .travou
        }
    }

    /// A cor dos olhos e da etiqueta. Nos nove estados, é a que a parte comum dá.
    public var cor: Cor {
        switch self {
        case .esperando, .ouvindo, .concluido, .recusa, .parei: .osso
        case .pensando, .trabalhando, .conferindoNaTela, .surfe: .amarelo
        case .pedindoConfirmacao, .semConfirmacao, .travou: .vermelho
        }
    }

    /// A linha da tabela do protótipo, antes do nível de susto. O que a linha não diz vale o
    /// padrão de `Pose`.
    var base: Pose {
        switch self {
        case .esperando:
            Pose(rot: [0, 0.05, 0.05], lid: [0, 0], glow: 0.55, smile: 0.12, halo: 0.25)
        case .ouvindo:
            Pose(
                rot: [0, -0.02, 0.34], lid: [1.14, 1.14], pupil: 0, glow: 1, level: 0.6,
                brow: -0.3, smile: 0.35)
        case .pensando:
            Pose(
                rot: [-0.1, 0.03, 0], lid: [1, 1], gaze: [0.05, 0], pupil: 0.1, glow: 1.1,
                seam: 0.3, smile: 0.12, halo: 0.6)
        case .trabalhando:
            Pose(
                rot: [-0.34, 0.04, 0], lid: [1.02, 1.02], pupil: 0.12, glow: 1, seam: 0.8,
                level: 0.8, brow: 0.4, smile: 0.45, halo: 0.6)
        case .pedindoConfirmacao:
            Pose(
                rot: [0, 0.17, 0], lid: [0.8, 0.8], gaze: [0, 0.15], pupil: 0.1, glow: 1.15,
                seam: 0.15, brow: 0.9, smile: 1, under: 1, crack: 1, halo: 1)
        case .conferindoNaTela:
            Pose(
                rot: [-0.3, 0.02, 0.1], lid: [0.62, 1.12], gaze: [-0.36, 0.05], pupil: 0,
                glow: 1.1, seam: 0.3, brow: 0.3, smile: 0.1, halo: 0.6)
        case .concluido:
            Pose(rot: [0, 0, 0], lid: [0.5, 0.5], pupil: 0.6, glow: 0.9, brow: -0.2, smile: 0.9)
        case .semConfirmacao:
            Pose(
                rot: [0.05, 0.04, -0.3], lid: [0.55, 1.12], gaze: [-0.1, 0.02], pupil: 0,
                glow: 1, brow: 0.2, smile: 0.05, halo: 0.7)
        case .travou:
            Pose(
                rot: [0.12, 0.06, -0.52], lid: [1.1, 0.28], gaze: [0.02, 0.05], pupil: 0,
                glow: 0.9, seam: 0.5, brow: -0.3, crack: 1, halo: 0.7)
        case .recusa:
            Pose(
                rot: [0.04, 0.1, -0.1], lid: [0.95, 0.95], pupil: 0, glow: 0.9, brow: 0.7,
                smile: 0.65, crack: 1)
        case .parei:
            Pose(rot: [0, 0.02, 0.16], lid: [1.1, 1.1], pupil: 0.05, brow: -0.4)
        case .surfe:
            Pose(
                rot: [0, 0.02, 0], lid: [1.16, 1.16], pupil: 0, glow: 1.1, seam: 0.7, level: 0.9,
                brow: -0.4, smile: 1, crack: 1, halo: 0.6)
        }
    }
}

/// Os números que o desenho do rosto recebe. Os nomes são os do protótipo aprovado.
public struct Pose: Equatable, Sendable {
    /// Giro da cabeça em três eixos.
    public var rot: SIMD3<Float>
    /// Abertura de cada olho.
    public var lid: SIMD2<Float>
    /// Para onde ela olha.
    public var gaze: SIMD2<Float> = .zero
    public var pupil: Float = 0.2, glow: Float = 0.8, seam: Float = 0, level: Float = 0.1
    public var brow: Float = 0, smile: Float = 0
    /// `under` é a luz por baixo do rosto, e `crack`, quanto a quebra aparece.
    public var under: Float = 0, crack: Float = 0.7, halo: Float = 0.45
    /// `eyeB` vale 1 com os olhos acesos e 0 com eles apagados. `jaw` é a abertura da boca.
    public var eyeB: Float = 1, jaw: Float = 0
    /// O escuro em volta do rosto.
    public var dark: Float = 0.95
    /// A luz dos olhos.
    public var tint = Paleta.luzDosOlhos(.osso)
}

extension Pose {
    /// A pose de uma expressão, com o nível de susto aplicado.
    /// `semMovimento` é o que o protótipo mostra com a opção de menos movimento: na espera, um
    /// olho meio aberto; pensando, a cabeça virada; travada, a boca aberta e os olhos apagados.
    public init(_ expressao: Expressao, susto: Susto = .pesado, semMovimento: Bool = false) {
        self = expressao.base
        tint = Paleta.luzDosOlhos(expressao.cor)
        if semMovimento {
            switch expressao {
            case .esperando: lid = [0.62, 0]
            case .pensando: rot.x += 0.5
            case .travou: (jaw, eyeB) = (0.1, 0)
            default: break
            }
        }
        let (nivel, sorriso, luzPorBaixo) = susto.fatores
        rot.z *= 0.45 + 0.55 * nivel
        smile *= sorriso
        under *= luzPorBaixo
        crack *= 0.25 + 0.75 * nivel
        dark = 0.35 + 0.6 * nivel
    }
}
