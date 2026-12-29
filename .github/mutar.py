"""Issue 309 no Mac: a rodada vermelha, a suíte, os mutantes das condições novas e a suíte de novo. Roda na raiz."""
import os, pathlib, re, subprocess, time

M3 = pathlib.Path('mac/Sources')
V = 'M3ganVisual/VistaDoBraco.swift'
J = 'M3ganVisual/Janelas.swift'
FILTRO = 'VistaDoBracoTests'
# `FATIA=k/n` divide os mutantes entre n jobs: este leva os de número k, k+n, k+2n... Só a fatia 1
# roda a rodada vermelha, a suíte inteira e as capturas.
K, N = (int(x) for x in os.environ.get('FATIA', '1/1').split('/'))
# `SO=91,82` roda só os mutantes ditos, numa rodada repetida.
SO = {int(x) for x in os.environ.get('SO', '').split(',') if x}

DESENHA = '        override func draw(_ sujo: NSRect) {\n'
CLIQUE = 'override func hitTest(_ ponto: NSPoint) -> NSView? { nil }'
GUARDA = 'guard let braco, paineis.indices.contains(braco.monitor),'
# A rodada vermelha: os testes novos contra o código sem a mudança que eles cobram.
VERMELHAS = [
    ('a vista entra na janela, não desenha nada e recebe o clique', [
        (V, DESENHA, DESENHA + '            if teto.isFinite { return }\n'),
        (V, CLIQUE, 'override func hitTest(_ ponto: NSPoint) -> NSView? { super.hitTest(ponto) }'),
    ]),
    ('as janelas guardam o valor e nunca ganham o braço', [
        (J, GUARDA, 'guard false, let braco, paineis.indices.contains(braco.monitor),'),
    ]),
]

CORTE = ('            tela.clip(\n                to: CGRect(\n'
         '                    x: bounds.minX, y: teto, width: bounds.width, height: bounds.maxY - teto))\n')
SOMBRA = ('            tela.setShadow(\n'
          '                offset: CGSize(width: 0, height: -10), blur: 20, color: Self.cor(0, 0.35))\n')
CAMADA = ('            tela.beginTransparencyLayer(auxiliaryInfo: nil)\n'
          '            defer { tela.endTransparencyLayer() }\n')
ORDEM = ('            haste(tela)\n            antebraco(tela)\n'
         '            // O cotovelo fica por cima da haste e do antebraço, com o anel.\n'
         '            Self.junta(tela, braco.cotovelo, 12)\n')
PECAS = '            haste(tela)\n            antebraco(tela)\n'
ANEL = ('            tela.strokeEllipse(\n'
        '                in: CGRect(origin: braco.cotovelo, size: .zero).insetBy(dx: -5.5, dy: -5.5))\n')
EIXO = 'a: para.x, b: para.y, c: -para.y * lado, d: para.x * lado, tx: origem.x,\n                ty: origem.y)'
FIOS = '(0x161917, 12.5, 0), (0x4B514E, 9, 0), (0xA3AAA5, 1.8, lado),'
PONTA = '            tela.setLineCap(.round)\n            for (cor, largura, desvio) in fios {'
MEDIDAS = '(largo, fino): (CGFloat, CGFloat) = (11, 6.5)'
CURVA = ('                        to: CGPoint(x: trecho[2], y: trecho[3]),\n'
         '                        control: CGPoint(x: trecho[0], y: trecho[1]))')
CONTORNO = '            tela.setStrokeColor(cor(0x22241D))\n'
ARO = '            tela.setStrokeColor(cor(0x161917))\n'
LUZ = 'let luz = CGPoint(x: circulo.minX + 0.72 * raio, y: circulo.minY + 0.6 * raio)'
DEGRADE = 'degrade, start: CGPoint(x: 0, y: de), end: CGPoint(x: 0, y: a),'
OSSO_DO_ANTEBRACO = 'fechado: true),\n                Self.osso, de: -24, a: 22)'
GIRO = ('                tela.translateBy(x: canto.minX, y: canto.minY)\n'
        '                tela.rotate(by: dobrado[4] * .pi / 180)\n'
        '                tela.translateBy(x: -canto.minX, y: -canto.minY)\n')
FENDA = '            tela.setStrokeColor(Self.cor(0x6B6A58))\n'
BRILHO = 'tela.setStrokeColor(cor(0xFFFDF0, 0.75))'
D = 'public var braco: Apontando? {\n            didSet { marca() }'
REFAZ = '            marca()\n            guard teste else { return }'
FECHA = '            controles = []\n            marca()\n'
ENTRA = '            aponta(areas)\n            escurece(areas)\n'
TIRA = '            vistaDoBraco?.removeFromSuperview()\n'
POE = '            conteudo.addSubview(vista, positioned: .below, relativeTo: nil)\n            vistaDoBraco = vista\n'
ORIGEM = '            vista.bounds.origin = CGPoint(x: janela.minX, y: principal - janela.maxY)\n'
COR = 'let cor = braco.noPedido ? Paleta.vermelho : Paleta.amarelo'
TETO = 'teto: areas[braco.monitor].area.minY)'


def so(condicao):
    """O `didSet` do valor, que só redesenha com a condição dada."""
    return D.replace('didSet { marca() }', 'didSet { if ' + condicao + ' { marca() } }')


MUDOU = '(oldValue == nil) != (braco == nil)'
M = [
    # A vista: o que ela é.
    ('a vista mede de baixo para cima', V,
     'override var isFlipped: Bool { true }', 'override var isFlipped: Bool { false }'),
    ('a vista recebe o clique', V, CLIQUE,
     'override func hitTest(_ ponto: NSPoint) -> NSView? { super.hitTest(ponto) }'),
    # A barra de menus.
    ('o braço sobe na barra de menus', V, CORTE, ''),
    ('o corte da barra fica 1 ponto acima', V, 'x: bounds.minX, y: teto, width', 'x: bounds.minX, y: teto - 1, width'),
    ('o corte da barra fica 1 ponto abaixo', V, 'x: bounds.minX, y: teto, width', 'x: bounds.minX, y: teto + 1, width'),
    # A sombra.
    ('o braço não tem sombra', V, SOMBRA, ''),
    ('a sombra fica acima do braço', V, 'height: -10), blur: 20', 'height: 10), blur: 20'),
    ('a sombra não desce', V, 'height: -10), blur: 20', 'height: 0), blur: 20'),
    ('a sombra vai para o lado', V, 'CGSize(width: 0, height: -10)', 'CGSize(width: 10, height: -10)'),
    ('a sombra é menos esfumada', V, 'blur: 20,', 'blur: 10,'),
    ('a sombra é mais esfumada', V, 'blur: 20,', 'blur: 30,'),
    ('a sombra é mais forte', V, 'color: Self.cor(0, 0.35))', 'color: Self.cor(0, 0.5))'),
    ('a sombra é mais fraca', V, 'color: Self.cor(0, 0.35))', 'color: Self.cor(0, 0.25))'),
    ('cada peça faz a própria sombra', V, CAMADA, ''),
    # As peças e a ordem delas.
    ('o cotovelo fica por baixo da haste e do antebraço', V, ORDEM,
     '            Self.junta(tela, braco.cotovelo, 12)\n            haste(tela)\n            antebraco(tela)\n'),
    ('sem haste', V, PECAS, '            antebraco(tela)\n'),
    ('sem antebraço', V, PECAS, '            haste(tela)\n'),
    ('sem cotovelo', V, '            Self.junta(tela, braco.cotovelo, 12)\n', ''),
    ('o cotovelo é menor', V, 'Self.junta(tela, braco.cotovelo, 12)', 'Self.junta(tela, braco.cotovelo, 10)'),
    ('sem anel', V, ANEL, ''),
    ('o anel é fino', V, 'tela.setLineWidth(1.6)', 'tela.setLineWidth(0.5)'),
    ('o anel fica mais longe do centro', V, 'insetBy(dx: -5.5, dy: -5.5))', 'insetBy(dx: -7.5, dy: -7.5))'),
    ('sem mão', V, '            mao(tela)\n', ''),
    # O eixo das peças.
    ('a mão não vira', V, 'braco.virada ? -1 : 1', '1'),
    ('a mão vira ao contrário', V, 'braco.virada ? -1 : 1', 'braco.virada ? 1 : -1'),
    ('as peças não giram com a direção', V, EIXO, 'a: 1, b: 0, c: 0, d: lado, tx: origem.x,\n                ty: origem.y)'),
    ('as peças giram ao contrário', V, EIXO,
     'a: para.x, b: -para.y, c: para.y * lado, d: para.x * lado, tx: origem.x,\n                ty: origem.y)'),
    ('as peças ficam no canto da tela', V, EIXO,
     'a: para.x, b: para.y, c: -para.y * lado, d: para.x * lado, tx: 0,\n                ty: 0)'),
    # A haste.
    ('o fio claro fica sempre do mesmo lado', V, '(dx < 0 ? -2.4 : 2.4)', '2.4'),
    ('o fio claro fica do lado de baixo', V, '(dx < 0 ? -2.4 : 2.4)', '(dx < 0 ? 2.4 : -2.4)'),
    ('com a haste a prumo, o fio claro troca de lado', V, '(dx < 0 ? -2.4 : 2.4)', '(dx <= 0 ? -2.4 : 2.4)'),
    ('o fio claro corre no meio da haste', V, FIOS, FIOS.replace('1.8, lado', '1.8, 0')),
    ('a haste não tem fio claro', V, FIOS, '(0x161917, 12.5, 0), (0x4B514E, 9, 0),'),
    ('a haste não tem meio cinza', V, FIOS, '(0x161917, 12.5, 0), (0xA3AAA5, 1.8, lado),'),
    ('a haste não tem borda escura', V, FIOS, '(0x4B514E, 9, 0), (0xA3AAA5, 1.8, lado),'),
    ('a haste tem ponta reta', V, PONTA, PONTA.replace('.round', '.butt')),
    # O antebraço.
    ('o antebraço não afina', V, MEDIDAS, MEDIDAS.replace('(11, 6.5)', '(11, 11)')),
    ('o antebraço é fino desde o cotovelo', V, MEDIDAS, MEDIDAS.replace('(11, 6.5)', '(6.5, 6.5)')),
    ('o antebraço começa no punho', V, 'tela.concatenate(eixo(braco.cotovelo))', 'tela.concatenate(eixo(braco.punho))'),
    ('o antebraço vai até a ponta do dedo', V,
     'let fim = hypot(braco.punho.x - braco.cotovelo.x, braco.punho.y - braco.cotovelo.y)',
     'let fim = hypot(braco.dedo.x - braco.cotovelo.x, braco.dedo.y - braco.cotovelo.y)'),
    ('o osso do antebraço é escuro em cima', V, OSSO_DO_ANTEBRACO, 'fechado: true),\n                Self.osso, de: 22, a: -24)'),
    ('o antebraço não tem brilho', V, '            Self.brilho(tela, [[7, -largo * 0.52], [fim - 5, -fino * 0.46]])\n', ''),
    ('o brilho do antebraço fica embaixo', V, '[[7, -largo * 0.52], [fim - 5, -fino * 0.46]]',
     '[[7, largo * 0.52], [fim - 5, fino * 0.46]]'),
    ('o antebraço não tem fenda', V, FENDA, '            tela.setStrokeColor(Self.cor(0x6B6A58, 0))\n'),
    ('a fenda fica no meio do antebraço', V, 'let fenda = fim * 0.34', 'let fenda = fim * 0.5'),
    # A mão.
    ('a mão fica no punho', V, 'tela.concatenate(eixo(braco.dedo))', 'tela.concatenate(eixo(braco.punho))'),
    ('a mão não tem dedos dobrados', V, 'for dobrado in Self.dobrados {', 'for dobrado in Self.dobrados.prefix(0) {'),
    ('a mão tem um dedo dobrado só', V, 'for dobrado in Self.dobrados {', 'for dobrado in Self.dobrados.prefix(1) {'),
    ('os dedos dobrados não giram', V, 'tela.rotate(by: dobrado[4] * .pi / 180)', 'tela.rotate(by: 0)'),
    ('os dedos dobrados giram em volta da ponta do indicador', V, GIRO,
     '                tela.rotate(by: dobrado[4] * .pi / 180)\n'),
    ('os dedos dobrados têm o osso claro', V, 'Self.ossoNaSombra, de: 0, a: 30)', 'Self.osso, de: -24, a: 22)'),
    ('a mão não tem palma', V, 'for forma in Self.pecas {', 'for forma in Self.pecas.dropFirst() {'),
    ('a mão só tem palma', V, 'for forma in Self.pecas {', 'for forma in Self.pecas.prefix(1) {'),
    ('a mão não tem indicador', V, 'for forma in Self.pecas {', 'for forma in Self.pecas.prefix(2) {'),
    ('o indicador não tem a ponta', V, 'for forma in Self.pecas {', 'for forma in Self.pecas.dropLast() {'),
    ('a mão não tem brilhos', V, '            Self.brilhos.forEach { Self.brilho(tela, $0) }\n', ''),
    ('a mão não tem juntas', V, 'for (onde, raio) in Self.juntas {', 'for (onde, raio) in Self.juntas.prefix(0) {'),
    ('a mão só tem a junta da ponta', V, 'for (onde, raio) in Self.juntas {', 'for (onde, raio) in Self.juntas.prefix(1) {'),
    ('a mão não tem a junta do punho', V, 'for (onde, raio) in Self.juntas {', 'for (onde, raio) in Self.juntas.dropLast() {'),
    # Os caminhos, as peças de osso, as juntas e os brilhos.
    ('as curvas viram retas', V, 'if trecho.count == 4 {', 'if trecho.count == 5 {'),
    ('a curva troca a ponta pelo ponto de controle', V, CURVA,
     '                        to: CGPoint(x: trecho[0], y: trecho[1]),\n'
     '                        control: CGPoint(x: trecho[2], y: trecho[3]))'),
    ('os caminhos nunca fecham', V, 'if fechado { caminho.closeSubpath() }', 'if false { caminho.closeSubpath() }'),
    ('os caminhos sempre fecham', V, 'if fechado { caminho.closeSubpath() }', 'if true { caminho.closeSubpath() }'),
    ('as peças de osso não têm contorno', V, CONTORNO, '            tela.setStrokeColor(cor(0x22241D, 0))\n'),
    ('o degradê do osso corre de lado', V, DEGRADE, 'degrade, start: CGPoint(x: de, y: 0), end: CGPoint(x: a, y: 0),'),
    ('o osso não tem degradê', V, DEGRADE, 'degrade, start: CGPoint(x: 0, y: de), end: CGPoint(x: 0, y: de + 0.01),'),
    ('as juntas não têm contorno', V, ARO, '            tela.setStrokeColor(cor(0x161917, 0))\n'),
    ('a luz da junta fica no meio', V, LUZ, 'let luz = centro'),
    ('a luz da junta se apaga mais longe', V, 'endRadius: 1.7 * raio', 'endRadius: 3 * raio'),
    ('os brilhos são opacos', V, BRILHO, BRILHO.replace('0.75', '1')),
    ('os brilhos são fracos', V, BRILHO, BRILHO.replace('0.75', '0.4')),
    # As janelas: o valor.
    ('pôr ou tirar o braço não muda a tela', J, D, D.replace('didSet { marca() }', 'didSet {}')),
    ('tirar o braço deixa o desenho na tela', J, D, so('braco != nil')),
    ('começar a apontar não desenha nada', J, D, so('oldValue != nil')),
    ('o mesmo valor posto de novo não é desenhado com as medidas de agora', J, D, so('oldValue != braco')),
    ('trocar só o monitor não troca o desenho', J, D,
     so('oldValue?.braco != braco?.braco || oldValue?.noPedido != braco?.noPedido || ' + MUDOU)),
    ('trocar só o braço não troca o desenho', J, D,
     so('oldValue?.monitor != braco?.monitor || oldValue?.noPedido != braco?.noPedido || ' + MUDOU)),
    ('trocar só a cor do anel não troca o desenho', J, D,
     so('oldValue?.monitor != braco?.monitor || oldValue?.braco != braco?.braco || ' + MUDOU)),
    # As janelas: pôr e tirar a vista.
    ('o braço antigo fica na janela', J, TIRA, ''),
    ('o braço novo não é guardado, e o seguinte não o tira', J, POE,
     '            conteudo.addSubview(vista, positioned: .below, relativeTo: nil)\n'),
    ('com o monitor da ação fora das janelas, o app cai', J, GUARDA, 'guard let braco, true,'),
    ('com o monitor da ação fora das áreas, o app cai', J,
     '                areas.indices.contains(braco.monitor),\n                let conteudo = paineis[braco.monitor].contentView',
     '                let conteudo = paineis[braco.monitor].contentView'),
    ('o braço vai sempre para a primeira janela', J,
     'let conteudo = paineis[braco.monitor].contentView', 'let conteudo = paineis[0].contentView'),
    ('a vista do braço não cobre a janela', J,
     'frame: conteudo.bounds, braco: braco.braco,', 'frame: .zero, braco: braco.braco,'),
    ('a vista mede do canto da própria janela', J, ORIGEM, ''),
    ('a vista mede do canto do principal só na vertical', J, ORIGEM, ORIGEM.replace('x: janela.minX', 'x: 0')),
    ('a vista mede do canto do principal só na horizontal', J, ORIGEM, ORIGEM.replace('y: principal - janela.maxY', 'y: 0')),
    ('a janela é medida de baixo para cima', J, ORIGEM, ORIGEM.replace('y: principal - janela.maxY', 'y: janela.minY')),
    ('a origem da vista é a da primeira janela', J,
     'let janela = paineis[braco.monitor].frame', 'let janela = paineis[0].frame'),
    ('o corte da barra é o do primeiro monitor', J, TETO, 'teto: areas[0].area.minY)'),
    ('o corte da barra fica no alto da janela', J, TETO,
     'teto: principal - paineis[braco.monitor].frame.maxY)'),
    ('o braço vai por cima do que a janela mostra', J, POE,
     '            conteudo.addSubview(vista)\n            vistaDoBraco = vista\n'),
    ('o véu fica na frente do braço', J, ENTRA, '            escurece(areas)\n            aponta(areas)\n'),
    ('o anel é sempre amarelo', J, COR, 'let cor = Paleta.amarelo'),
    ('o anel é sempre vermelho', J, COR, 'let cor = Paleta.vermelho'),
    ('o anel troca as cores', J, COR, 'let cor = braco.noPedido ? Paleta.amarelo : Paleta.vermelho'),
    # Os lugares que redesenham.
    ('sem trabalho, o braço não é refeito', J, ENTRA, '            if trabalho != nil { aponta(areas) }\n            escurece(areas)\n'),
    ('sem pedido, o braço não é refeito', J, ENTRA, '            if pedido != nil { aponta(areas) }\n            escurece(areas)\n'),
    ('com braço, refazer as janelas não o põe nas novas', J, REFAZ, REFAZ.replace('marca()', 'if braco == nil { marca() }')),
    ('com a ação no segundo monitor, refazer as janelas não põe o braço nas novas', J, REFAZ,
     REFAZ.replace('marca()', 'if braco?.monitor != 1 { marca() }')),
    ('com a ação no primeiro monitor, refazer as janelas não põe o braço nas novas', J, REFAZ,
     REFAZ.replace('marca()', 'if braco?.monitor != 0 { marca() }')),
    ('com braço, esconder deixa a vista na janela fechada', J, FECHA, FECHA.replace('marca()', 'if braco == nil { marca() }')),
    ('com a ação no segundo monitor, esconder deixa o braço na janela fechada', J, FECHA,
     FECHA.replace('marca()', 'if braco?.monitor != 1 { marca() }')),
]
for _, f, a, b in M:
    assert (M3 / f).read_text().count(a) == 1, (f, a)
for _, trocas in VERMELHAS:
    for f, a, b in trocas:
        assert (M3 / f).read_text().count(a) == 1, (f, a)


def rodar(filtro=None, limite=600, compila=True, capturas=False):
    """Com `compila`, renova a data das fontes para o código trocado entrar. Sem ele, roda o que já está compilado."""
    if compila:
        agora = time.time()
        for p in list(pathlib.Path('mac/Sources').rglob('*.swift')) + list(pathlib.Path('mac/Tests').rglob('*.swift')):
            os.utime(p, (agora, agora))
    ambiente = dict(os.environ)
    # Só a suíte sem mutante grava as capturas.
    if not capturas:
        ambiente.pop('CAPTURAS', None)
    comando = ('swift test --package-path mac' + ('' if compila else ' --skip-build')
               + (f" --filter '{filtro}'" if filtro else '') + ' 2>&1')
    inicio = time.time()
    try:
        r = subprocess.run(comando, shell=True, capture_output=True, text=True, errors='replace', timeout=limite, env=ambiente)
    except subprocess.TimeoutExpired as e:
        o = e.stdout or ''
        return 124, (o if isinstance(o, str) else o.decode(errors='replace')) + '\nTEMPO', time.time() - inicio
    return r.returncode, r.stdout, time.time() - inicio


invalidos = []


def mostra(nome, cod, o, segundos, linhas=4, nomes=False, falhos=False):
    fim = re.search(r'.*Test run with .*', o)
    # Sem nenhum teste começado, o código trocado não compilou: a rodada não prova nada.
    if 'Test run started' not in o:
        invalidos.append(nome)
        nome += ' | NAO COMPILOU'
    print(f'== {nome} | saida {cod} | {segundos:.0f} s |', fim.group(0) if fim else 'SEM FIM ' + o[-2500:], flush=True)
    todas = o.splitlines()
    achadas = []
    for i, l in enumerate(todas):
        if 'recorded an issue' in l or ('error:' in l and not fim) or 'Fatal error' in l or 'crashed' in l:
            texto = ' '.join(l.split())[:420]
            # O comentário do teste vem nas linhas seguintes, com a seta.
            for seguinte in todas[i + 1:i + 4]:
                if not seguinte.strip().startswith('↳'):
                    break
                texto += ' // ' + seguinte.strip()[1:].strip()[:80]
            achadas.append(texto)
    for l in achadas[:linhas]:
        print('   ', l, flush=True)
    if len(achadas) > linhas:
        print(f'    e mais {len(achadas) - linhas} linhas', flush=True)
    if falhos:
        # Os testes que reprovaram com este código, para dizer quem derruba o mutante.
        caidos = [m.group(1) for m in re.finditer(r'✘ Test "(.*?)" (?:with \d+ test cases? )?failed after', o)]
        if caidos:
            print(f'    reprovaram {len(caidos)}:', '; '.join(c[:48] for c in caidos), flush=True)
        if 'Fatal error' in o:
            antes = o[:o.index('Fatal error')]
            ultimo = re.findall(r'◇ Test "(.*?)" started', antes)
            print('    o processo caiu durante o teste:', ultimo[-1] if ultimo else 'nenhum começado', flush=True)
    if nomes:
        for l in o.splitlines():
            if re.search(r'Test .* (passed|failed) after ', l) and 'Test run' not in l:
                print('    ', ' '.join(l.split())[:200], flush=True)
    return cod


def com_trocas(trocas, acao):
    antes = {f: (M3 / f).read_text() for f in {f for f, _, _ in trocas}}
    try:
        for f, a, b in trocas:
            (M3 / f).write_text((M3 / f).read_text().replace(a, b))
        return acao()
    finally:
        for f, s in antes.items():
            (M3 / f).write_text(s)


# `FASE=base` roda a rodada vermelha, a suíte inteira e os testes novos sem mutante, e grava as
# capturas. `FASE=mutantes` roda os mutantes. Sem `FASE`, roda as duas.
FASE = os.environ.get('FASE', 'tudo')
ruins, vivos = [], []
print(f'FASE {FASE} | FATIA {K}/{N}', flush=True)
if FASE in ('base', 'tudo'):
    for n, (nome, trocas) in enumerate(VERMELHAS, 1):
        cod = com_trocas(trocas, lambda: mostra(f'VERMELHA {n}: {nome}', *rodar(FILTRO), linhas=60, nomes=True))
        if cod == 0:
            ruins.append(f'vermelha {n} passou')
    # A suíte inteira, três vezes, como a CI roda. A primeira grava as capturas.
    for vez in range(1, 4):
        if mostra(f'SUITE INTEIRA {vez}', *rodar(compila=(vez == 1), capturas=(vez == 1)), linhas=40) != 0:
            ruins.append(f'suíte inteira {vez}')
    # Só os testes novos, cinco vezes.
    for vez in range(1, 6):
        if mostra(f'BASE {vez}', *rodar(FILTRO, compila=False), linhas=40, nomes=(vez == 1)) != 0:
            ruins.append(f'base {vez}')
    print('FONTES DEPOIS DA FASE:', subprocess.run('git status --short -- mac', shell=True, capture_output=True, text=True).stdout.strip() or 'iguais às do commit', flush=True)
    # Com a suíte sem mutante reprovando, os mutantes não dizem nada: a rodada para aqui.
    if ruins or invalidos:
        raise SystemExit(f'sem mutante, deu errado: {ruins} | não compilaram: {invalidos}')
if FASE in ('mutantes', 'tudo'):
    # Nas fatias que não rodaram a fase de cima, os testes novos passam antes do primeiro mutante.
    if FASE == 'mutantes' and mostra('BASE antes dos mutantes', *rodar(FILTRO, compila=False), linhas=40) != 0:
        raise SystemExit('sem mutante, os testes novos reprovam: os mutantes não diriam nada')
    feitos = []
    for n, (nome, f, a, b) in enumerate(M, 1):
        if (n - 1) % N != K - 1:
            continue
        if SO and n not in SO:
            continue
        feitos.append(n)
        cod = com_trocas([(f, a, b)], lambda: mostra(f'MUTANTE {n}: {nome}', *rodar(FILTRO), falhos=True))
        if cod == 0:
            vivos.append(n)
    if mostra('BASE no fim', *rodar(FILTRO), linhas=40) != 0:
        ruins.append('base no fim')
    if mostra('SUITE INTEIRA no fim', *rodar(compila=False), linhas=40) != 0:
        ruins.append('suíte inteira no fim')
    print('FONTES DEPOIS DA RODADA:', subprocess.run('git status --short -- mac', shell=True, capture_output=True, text=True).stdout.strip() or 'iguais às do commit', flush=True)
    print(f'FATIA {K}/{N} | MUTANTES: {len(feitos)} de {len(M)} | VIVOS: {vivos or "nenhum"} '
          f'| SEM MUTANTE: {ruins or "tudo passou"} | NAO COMPILARAM: {invalidos or "nenhum"}', flush=True)
    if vivos or ruins or invalidos:
        raise SystemExit(1)
