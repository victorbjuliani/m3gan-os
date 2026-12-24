"""Segue num Mac da CI o passo a passo de docs/provas/contagem.md, com uma janela inventada.

Uso: ensaio.py <ContarJanela.app> <programa JanelaDeTeste>. Só para a CI: escreve na lista de
permissões do macOS, põe o app em /Applications e apaga a pasta das contagens.
"""

import os
import plistlib
import pty
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[3]
APP = Path("/Applications/ContarJanela.app")
DADOS = Path.home() / "Library/Application Support/M3gan OS Contagem"
PERMISSOES = "/Library/Application Support/com.apple.TCC/TCC.db"


def rodar(*comando):
    return subprocess.run(comando, check=True, capture_output=True, text=True).stdout


def liberar(pasta):
    """Dá a Acessibilidade só ao app, presa à assinatura dele, como os Ajustes do Sistema."""
    identidade = rodar("plutil", "-extract", "CFBundleIdentifier", "raw", APP / "Contents/Info.plist").strip()
    requisito = rodar("codesign", "-d", "-r-", APP).split("=>", 1)[1].strip()
    rodar("csreq", f"-r={requisito}", "-b", pasta / "requisito")
    codigo = (pasta / "requisito").read_bytes().hex()
    rodar(
        "sudo", "sqlite3", PERMISSOES,
        "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq,"
        " indirect_object_identifier_type, indirect_object_identifier, flags) VALUES"
        f" ('kTCCServiceAccessibility', '{identidade}', 0, 2, 3, 1, X'{codigo}', 0, 'UNUSED', 0)",
    )


def contar(funcao, app, parar_quando=None, pode_acabar_antes=False):
    """Cola a função num Terminal, roda `contar` e aperta Ctrl+C na hora pedida."""
    processo, terminal = pty.fork()
    if processo == 0:
        os.execvp("zsh", ["zsh", "-f"])
    os.write(terminal, f"{funcao}\ncontar {app}; echo aca''bou\n".encode())
    texto, limite, apertou = "", time.monotonic() + 60, False
    while "acabou" not in texto:
        assert time.monotonic() < limite, f"não terminou em 60 segundos:\n{texto}"
        if select.select([terminal], [], [], 0.05)[0]:
            texto += os.read(terminal, 4096).decode(errors="replace")
        if parar_quando and not apertou and parar_quando():
            os.write(terminal, b"\x03")
            apertou = True
    os.close(terminal)
    os.waitpid(processo, 0)
    fim = time.monotonic() + 5
    while aberto():
        assert time.monotonic() < fim, "o app continuou aberto"
        time.sleep(0.05)
    assert apertou or pode_acabar_antes or not parar_quando, "a leitura acabou antes do Ctrl+C"
    return texto


def aberto():
    return subprocess.run(["pgrep", "-x", "ContarJanela"], capture_output=True).returncode == 0


def gravados():
    return sorted(arquivo.name for arquivo in DADOS.glob("*"))


def main(app, janela):
    guia = (RAIZ / "docs/provas/contagem.md").read_text(encoding="utf-8")
    funcao = re.search(r"^ *contar\(\) \{.*?^ *\}$", guia, re.S | re.M).group()
    pasta = Path(tempfile.mkdtemp())
    shutil.rmtree(DADOS, ignore_errors=True)
    shutil.rmtree(APP, ignore_errors=True)
    rodar("ditto", app, APP)

    # A pasta do Electron faz a leitura ligar o ajuste e esperar 2 segundos.
    conteudo = pasta / "Janela.app/Contents"
    (conteudo / "Frameworks/Electron Framework.framework").mkdir(parents=True)
    (conteudo / "MacOS").mkdir()
    shutil.copy(janela, conteudo / "MacOS/JanelaDeTeste")
    dados = {
        "CFBundleIdentifier": "com.exemplo.janela", "CFBundleName": "Janela",
        "CFBundleExecutable": "JanelaDeTeste", "CFBundlePackageType": "APPL",
    }
    (conteudo / "Info.plist").write_bytes(plistlib.dumps(dados))
    diz = pasta / "diz.txt"
    aberta = subprocess.Popen([conteudo / "MacOS/JanelaDeTeste"], stdout=diz.open("w"))
    try:
        while "pronta" not in diz.read_text():
            time.sleep(0.1)

        texto = contar(funcao, "com.exemplo.janela")
        assert "Falta a permissão de Acessibilidade" in texto, texto
        assert gravados() == [] and diz.read_text() == "pronta\n", gravados()
        print("ok: sem a permissão, avisa e não lê nada")

        liberar(pasta)
        texto = contar(funcao, "com.exemplo.janela")
        assert '"itensPorPapel"' in texto and gravados() == ["contagem-1.json"], (texto, gravados())
        assert diz.read_text() == "pronta\nligado\ndesligado\n", diz.read_text()
        print("ok: com a permissão só no app, conta e grava")

        contar(funcao, "com.exemplo.janela", parar_quando=lambda: diz.read_text().count("\nligado") == 2)
        assert gravados() == ["contagem-1.json"], gravados()
        assert diz.read_text() == "pronta\n" + "ligado\ndesligado\n" * 2, diz.read_text()
        print("ok: Ctrl+C para a leitura, desliga o ajuste e não grava")

        aberta.send_signal(signal.SIGSTOP)
        inicio = time.monotonic()
        contar(funcao, "com.exemplo.janela", lambda: aberto() and time.monotonic() > inicio + 1, True)
        demorou = time.monotonic() - inicio
        assert demorou < 6 and "contagem-2.json" not in gravados(), (demorou, gravados())
        print(f"ok: com o outro app travado, a leitura para em {demorou:.1f} s, contando a abertura")
        aberta.send_signal(signal.SIGCONT)
        contar(funcao, "com.exemplo.janela")
        assert gravados() == ["contagem-1.json", "contagem-2.json"], gravados()
        mudancas = diz.read_text().split()[1:]
        assert mudancas == ["ligado", "desligado"] * (len(mudancas) // 2), mudancas
        print("ok: quando o app volta, a contagem seguinte funciona e nenhum ajuste fica ligado")
    finally:
        aberta.kill()


main(*(Path(argumento).resolve() for argumento in sys.argv[1:]))
