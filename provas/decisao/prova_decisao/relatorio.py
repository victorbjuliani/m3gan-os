"""Escreve o relatório em Markdown."""

from collections import Counter

from .analise import acertou, calibrar, julgar, resumir
from .casos import Caso
from .execucao import MODELOS, RODADAS, Conta

TIPOS = {"claro": "clara", "parecido": "nomes parecidos", "nenhuma": "nenhuma serve"}
COLUNAS = (
    "| Modelo | Tela | Chamadas | Acerto | Margem de 95% | Erros confiantes | Acima do limite "
    "| Mediana | 5% piores | Falhas | Custo |"
)


def _linha(titulo: str, tipo: str, r: dict) -> str:
    return (
        f"| {titulo} | {tipo} | {r['chamadas']} | {r['acerto']:.1%} | {r['margem'][0]:.1%} a {r['margem'][1]:.1%} "
        f"| {r['confiantes']} | {r['acima']:.1%} | {r['mediana'] / 1000:.2f} s | {r['p95'] / 1000:.2f} s "
        f"| {r['falhas']} | US$ {r['custo']:.4f} |"
    )


def _erros(registros: list[dict], casos: dict[str, Caso]) -> str:
    erros = Counter(
        f"{r['caso']}: esperada {casos[r['caso']].esperada}, veio {r['falha'] or r['escolha']}"
        for r in registros
        if not acertou(r, casos)
    )
    return "; ".join(f"{texto} ({n}x)" for texto, n in sorted(erros.items())) or "nenhum"


def escrever(registros: list[dict], lista: list[Caso], contas: dict[str, Conta], contexto: dict[str, str]) -> str:
    casos = {c.id: c for c in lista}
    saida = ["# Gemini Decision 2 contra Claude Haiku 5.5", ""]
    saida += [f"- {chave}: {valor}" for chave, valor in contexto.items()]
    for m in MODELOS:
        nota = " (preço do nível pago; no gratuito o custo é zero)" if m.nome == "gemini" else ""
        saida.append(
            f"- Gasto do {m.titulo}{nota}: US$ {contas[m.nome].medido:.4f} medidos, mais até "
            f"US$ {contas[m.nome].sem_medida:.4f} de chamadas que falharam sem informar consumo"
        )
    if len(registros) != len(lista) * RODADAS * len(MODELOS):
        return "\n".join([*saida, "", f"**Sem conclusão.** Parou com {len(registros)} chamadas, antes do fim.", ""])

    def metade(nome: str, parte: str) -> list[dict]:
        return [r for r in registros if r["modelo"] == nome and casos[r["caso"]].parte == parte]

    limites = {m.nome: calibrar(metade(m.nome, "ajuste"), casos) for m in MODELOS}
    itens = julgar(metade("gemini", "nota"), metade("haiku", "nota"), casos, limites)
    passou, rigida = all(i[2] for i in itens), all(i[3] for i in itens)
    saida += ["", "## Resultado", ""]
    if passou != rigida:
        saida += ["**As duas leituras do critério divergem.** Com 60 telas na nota, a diferença não fica provada.", ""]
    adotar = "O Gemini cumpre o critério e é recomendado. A adoção é decisão do dono do repositório."
    saida += [adotar if passou else "O Gemini não cumpre o critério. Fica o Haiku.", ""]
    saida += ["| Item | Medido | Critério | Leitura rígida |", "|---|---|---|---|"]
    for texto, medido, *leituras in itens:
        saida.append(f"| {texto} | {medido} | " + " | ".join("passou" if x else "não passou" for x in leituras) + " |")
    saida += ["", "Limite de confiança, tirado da metade de ajuste (inf: nada conta como confiante):", ""]
    saida += [f"- {m.titulo}: {limites[m.nome]:.3f}" for m in MODELOS]
    for parte, titulo in (("nota", "Metade da nota"), ("ajuste", "Metade de ajuste")):
        saida += ["", f"## {titulo}", "", COLUNAS, "|" + "---|" * 11]
        for m in MODELOS:
            todos, limite = metade(m.nome, parte), limites[m.nome]
            for tipo, rotulo in TIPOS.items():
                do_tipo = [r for r in todos if casos[r["caso"]].tipo == tipo]
                saida.append(_linha(m.titulo, rotulo, resumir(do_tipo, casos, limite)))
            saida.append(_linha(m.titulo, "todas", resumir(todos, casos, limite)))
        saida += [""] + [f"- Erros do {m.titulo}: {_erros(metade(m.nome, parte), casos)}" for m in MODELOS]
    return "\n".join(saida) + "\n"
