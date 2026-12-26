"""Mutantes do desenho da janela do registro, num Mac. Roda dentro da pasta `so`."""
import pathlib, subprocess, time
V='Sources/M3ganJanelaDoRegistro/VistaDoRegistro.swift'; E='Sources/M3ganJanelaDoRegistro/Estilo.swift'
A='Sources/M3ganJanelaDoRegistro/AbreRegistro.swift'
M=[
('painel de salvar não começa a espera',V,'                    trocou = agora\n                    switch salvou','                    switch salvou'),
('sem o botão de apagar',V,'if !quadro.apagarTudo.isEmpty {','if false {'),
('botão de apagar em toda tela',V,'if !quadro.apagarTudo.isEmpty {','if true {'),
('o sim do danificado só tenta de novo',V,'if janela.esperaResposta { return confirma() }','if janela.tela == .aberta { return confirma() }'),
('tentar de novo confirma',V,'if janela.esperaResposta { return confirma() }','return confirma()'),
]
def testa():
    try: r=subprocess.run(['swift','test','--filter','M3ganJanelaDoRegistroTests'],capture_output=True,text=True,timeout=240)
    except subprocess.TimeoutExpired: return 1,'tempo'
    return r.returncode,r.stdout+r.stderr
c,t=testa(); print('sem mutação', 'passa' if c==0 else 'REPROVA '+t[-1500:],flush=True)
vivos=0
for nome,arq,a,b in M:
    p=pathlib.Path(arq); o=p.read_text(); assert o.count(a)==1,(nome,o.count(a))
    p.write_text(o.replace(a,b)); time.sleep(1.1); p.touch(); c,t=testa(); p.write_text(o); time.sleep(1.1); p.touch()
    if 'Test run started' not in t and c and t!='tempo': x='NÃO COMPILA '+([l for l in t.splitlines() if 'error:' in l] or ['?'])[0][:200]
    elif c==0: x='SOBREVIVEU'
    else:
        f=[l for l in t.splitlines() if '✘ Test "' in l and 'failed after' in l]; x='MORTO | '+(f[0].split('✘ Test ')[1].split(' failed after')[0] if f else 'não terminou')
    vivos+=not x.startswith('MORTO'); print(f'{nome} | {x}',flush=True)
print('vivos',vivos,'de',len(M))
