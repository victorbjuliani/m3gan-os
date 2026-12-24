"""O que os ensaios dos dois apps usam num Mac da CI: rodar, dar permissão e tentar invadir."""

import os
import subprocess
import time
from pathlib import Path

DO_MAC = "/Library/Application Support/com.apple.TCC/TCC.db"
DA_PESSOA = str(Path.home() / "Library/Application Support/com.apple.TCC/TCC.db")


def rodar(*comando):
    return subprocess.run(comando, check=True, capture_output=True, text=True).stdout


def banco(servico):
    return DO_MAC if servico == "Accessibility" else DA_PESSOA


def liberar(servico, app, pasta):
    """Dá a permissão só ao app, presa à assinatura dele, como os Ajustes do Sistema."""
    identidade = rodar("plutil", "-extract", "CFBundleIdentifier", "raw", app / "Contents/Info.plist").strip()
    requisito = rodar("codesign", "-d", "-r-", app).split("=>", 1)[1].strip()
    rodar("csreq", f"-r={requisito}", "-b", pasta / "requisito")
    codigo = (pasta / "requisito").read_bytes().hex()
    rodar(
        "sudo", "sqlite3", banco(servico),
        "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq,"
        " indirect_object_identifier_type, indirect_object_identifier, flags) VALUES"
        f" ('kTCCService{servico}', '{identidade}', 0, 2, 3, 1, X'{codigo}', 0, 'UNUSED', 0)",
    )


def permissoes(app):
    """Quantas permissões o macOS ainda guarda para o app."""
    pergunta = f"SELECT count(*) FROM access WHERE client LIKE '%{app}'"
    return sum(int(rodar("sudo", "sqlite3", onde, pergunta)) for onde in (DO_MAC, DA_PESSOA))


def codigo_entra(app, pasta):
    """Tenta pôr uma biblioteca dentro do app, como faria outro programa atrás da permissão dele.

    O Mac da CI roda sem a proteção de integridade do sistema. Nele, só a parte `library` da assinatura
    barra a tentativa. Num Mac comum, a parte `runtime` barra também.
    """
    marca = pasta / "entrei"
    marca.unlink(missing_ok=True)
    fonte = pasta / "intruso.c"
    fonte.write_text(f'#include <stdio.h>\n__attribute__((constructor)) void f(void) {{ fclose(fopen("{marca}", "w")); }}')
    rodar("clang", "-dynamiclib", "-o", pasta / "intruso.dylib", fonte)
    ambiente = {**os.environ, "DYLD_INSERT_LIBRARIES": str(pasta / "intruso.dylib")}
    programa = subprocess.Popen(
        [app / "Contents/MacOS" / app.stem, "nenhum"], env=ambiente, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    fim = time.monotonic() + 5
    while not marca.exists() and time.monotonic() < fim:
        time.sleep(0.1)
    programa.kill()
    programa.wait()
    return marca.exists()
