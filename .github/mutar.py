"""O roteiro da PR com cada lentidão, e as falhas dele."""
import subprocess,os,sys,time
os.chdir('nucleo'); P='crates/ponte/src/mascara.rs'; T='crates/ponte/tests/mascara.rs'; S='crates/ponte/tests/custo_da_mascara.py'
prod=open(P).read()
def t(a,b): return lambda s:(s.replace(a,b) if s.count(a)==1 else sys.exit(f'NAO ACHEI {s.count(a)} {a}'))
it="        for um in &elementos {\n            let nome = (com_nome(um) || !grande)"
cabe='        if self.guardado + conteudo.len() > TETO {\n'
M={'sem lentidão':lambda s:s,
'sem o teto do que se guarda':t(cabe+'            return;\n        }\n',''),
'sem o limite de palavras seguidas':t('SEGUIDAS.min(todas.len())','todas.len()'),
'compara com cada valor guardado':t('self.valores.contains(&self.resumo.hash_one(&junto))','self.valores.iter().any(|um| *um == self.resumo.hash_one(&junto))'),
'lê o rótulo a cada palavra':t('            do_campo.guardar(&um.nome, ordem < 2);','            for _ in palavras(&um.nome) {\n                std::hint::black_box(rotulado(um));\n            }\n            do_campo.guardar(&um.nome, ordem < 2);'),
'copia o texto a cada palavra':t('        return texto.into();\n    }\n    let da_hora','        return texto.split(\' \').fold(String::new(), |a, b| if a.is_empty() { b.into() } else { format!("{a} {b}") });\n    }\n    let da_hora'),
'cada item contra todos':t(it,it.replace("{\n","{\n            for _ in 0..8 { assert!(elementos.iter().filter(|o| o.papel == um.papel).count() > 0); }\n",1)),
'cada palavra procurada relê as anteriores':t('        for (qual, primeira) in todas.iter().enumerate() {\n','        for (qual, primeira) in todas.iter().enumerate() {\n            for um in todas.iter().cycle().take(qual * 8) { std::hint::black_box(um); }\n'),
'cada palavra guardada relê parte do campo':t('            if valor.iter().map(','            for um in todas.iter().cycle().take(todas.len() * 3 / 10) { std::hint::black_box(um); }\n            if valor.iter().map('),
'percorre sete vezes o que não cabe':t(cabe,cabe+'            for _ in 0..7 { std::hint::black_box(palavras(conteudo).count()); }\n')}


def tt(*ps):
    def f(s):
        for a,b in ps:
            assert s.count(a)==1,(s.count(a),a); s=s.replace(a,b)
        return s
    return f
saida='                self.maior = self.maior.max(valor.len());\n'
M.update({
'R1 procura repetida em todo o campo':tt((saida,saida+'                std::hint::black_box(todas.iter().filter(|outra| **outra == valor[0]).count());\n')),
'R2 cada item quebra o maior campo em palavras':tt(('            let parte = ligada(um);\n','            let parte = ligada(um);\n            std::hint::black_box(palavras(&maior_campo).count());\n'),('        let mut escondeu = vec![false; textos.len()];\n','        let maior_campo = elementos.iter().map(|um| um.nome.clone()).max_by_key(String::len).unwrap_or_default();\n        let mut escondeu = vec![false; textos.len()];\n')),
'R3 cada item copia o que se guardou':tt(('        let todas: Vec<_> = palavras(texto).collect();\n        let mut achados = Vec::new();\n        for (qual, primeira)','        let todas: Vec<_> = palavras(texto).collect();\n        std::hint::black_box(self.valores.iter().copied().collect::<HashSet<u64>>());\n        let mut achados = Vec::new();\n        for (qual, primeira)')),
})
def rodar(nome,trocas):
    antes={f:open(f).read() for f,_ in trocas}
    for f,troca in trocas:
        novo=troca(open(f).read()); assert novo!=open(f).read() or nome.startswith('sem lentidão'),nome; open(f,'w').write(novo)
    i=time.time()
    try: r=subprocess.run(['python3',S],capture_output=True,text=True)
    finally:
        for f,x in antes.items(): open(f,'w').write(x)
    print(f'@@ {nome} | saída {r.returncode} | {time.time()-i:.0f} s | '+' / '.join(l for l in (r.stdout+r.stderr[-900:]).split('\n') if ' vezes, com' in l or 'não terminou' in l or 'falhou' in l or 'panicked' in l or 'caso desc' in l or 'Error' in l),flush=True)
for v in range(4): rodar(f'sem lentidão {v+1}',[(S,lambda s:s)])
for n,f in list(M.items())[1:]: rodar(n,[(P,f)])
rodar('teste com outro nome',[(T,t('async fn uma_previa_medida','async fn outra_previa_medida'))])
rodar('caso que o teste não conhece',[(S,lambda s:s.replace('"Token ": 6','"Tokem ": 6'))])
rodar('cada item contra todos, sem descontar o custo fixo',[(P,M['cada item contra todos']),(S,t('custo[caso, vezes] - custo["nada", 1]','custo[caso, vezes]'))])
rodar('sem lentidão, com a conta cortada em 5 s',[(S,t('CADA_CONTA = 180','CADA_CONTA = 5'))])
viz=[subprocess.Popen(['bash','-c','while :; do :; done']) for _ in range(os.cpu_count())]
try:
    rodar('sem lentidão, ocupado 1',[(S,lambda s:s)]); rodar('sem lentidão, ocupado 2',[(S,lambda s:s)]); rodar('cada item contra todos, ocupado',[(P,M['cada item contra todos'])])
finally:
    for v in viz: v.kill()
