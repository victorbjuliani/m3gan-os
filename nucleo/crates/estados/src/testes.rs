//! A linha de parar da etiqueta, estado por estado.

use super::*;

use Estado::*;
use LinhaDeParar::{BotaoELembrete, Nenhuma, SoLembrete};

fn passo(atual: u32) -> Passo {
    Passo::novo(atual, 3).unwrap()
}

/// O que o protótipo aprovado mostra no pé da etiqueta em cada estado.
fn aprovadas() -> [(Estado, LinhaDeParar); 11] {
    [
        (Esperando, Nenhuma),
        (Ouvindo, BotaoELembrete),
        (Pensando, BotaoELembrete),
        (Trabalhando(passo(1)), BotaoELembrete),
        (Trabalhando(passo(2)), BotaoELembrete),
        (Trabalhando(passo(3)), BotaoELembrete),
        (PedindoConfirmacao, SoLembrete),
        (ConferindoNaTela, BotaoELembrete),
        (Concluido, Nenhuma),
        (SemConfirmacao, Nenhuma),
        (Travou, Nenhuma),
    ]
}

/// Deixa de compilar quando entra um estado novo. Ele ganha aqui a posição seguinte, uma linha
/// em `aprovadas()` e mais um lugar em `vistos`, no teste abaixo: os três mudam juntos.
fn posicao(estado: Estado) -> usize {
    match estado {
        Esperando => 0,
        Ouvindo => 1,
        Pensando => 2,
        Trabalhando(_) => 3,
        PedindoConfirmacao => 4,
        ConferindoNaTela => 5,
        Concluido => 6,
        SemConfirmacao => 7,
        Travou => 8,
    }
}

#[test]
fn a_tabela_tem_todos_os_estados() {
    let mut vistos = [false; 9];
    for (estado, _) in aprovadas() {
        vistos[posicao(estado)] = true;
    }
    assert_eq!(vistos, [true; 9]);
}

#[test]
fn cada_estado_mostra_a_linha_de_parar_aprovada() {
    for (estado, linha) in aprovadas() {
        assert_eq!(estado.linha_de_parar(), linha, "{estado:?}");
    }
}

#[test]
fn todo_estado_que_mostra_a_linha_aceita_parar() {
    for (estado, _) in aprovadas() {
        if estado.linha_de_parar() != Nenhuma {
            assert_eq!(estado.depois(Evento::Parar), Ok(Esperando), "{estado:?}");
        }
    }
}

#[test]
fn os_textos_da_linha_sao_os_aprovados() {
    let casos = [
        (
            BotaoELembrete,
            Some("Parar"),
            Some("ou aperte esc duas vezes"),
        ),
        (SoLembrete, None, Some("esc duas vezes também cancela")),
        (Nenhuma, None, None),
    ];
    for (linha, botao, lembrete) in casos {
        assert_eq!(linha.botao(), botao, "{linha:?}");
        assert_eq!(linha.lembrete(), lembrete, "{linha:?}");
    }
}
