//! As regras do Freefall para texto digitado e teclas, com o motivo em português.

use freefall_gate::keys::reported_name;
use freefall_gate::rules::CLOSE_REASON;
use freefall_gate::{Action, Command, Platform, Rules};

/// O mesmo limite de texto do Freefall. O que passa dele não é checado e pede confirmação.
const MAXIMO: usize = 2000;

pub enum Veto {
    Confirmar,
    Recusar,
}

pub fn texto(texto: &str) -> Option<Veto> {
    if texto.chars().count() > MAXIMO {
        return Some(Veto::Confirmar);
    }
    let comando = Command {
        verb: "el_type".into(),
        text: Some(texto.into()),
        ..Command::default()
    };
    // Tab troca de campo, e o resto do texto cairia em outro lugar.
    let controle = texto
        .chars()
        .any(char::is_control)
        .then_some(Veto::Confirmar);
    match Rules::new(Platform::Macos).rule_check(&comando, &[]) {
        Some(regra) if regra.action == Action::Deny => Some(Veto::Recusar),
        Some(_) => Some(Veto::Confirmar),
        None => controle,
    }
}

/// Vazio se as teclas são de navegação ou de edição, que o Freefall lista uma a uma. Senão,
/// o que elas podem fazer.
pub fn teclas(teclas: &[String]) -> Option<&'static str> {
    let nomes = teclas.iter().map(|tecla| reported_name(tecla, false));
    let nomes: Vec<_> = nomes.collect();
    let enter = nomes.iter().any(|nome| nome == "return");
    let comando = Command {
        verb: "press".into(),
        keys: Some(nomes),
        ..Command::default()
    };
    let regras = Rules::new(Platform::Macos);
    match regras.rule_check(&comando, &[]) {
        Some(regra) if regra.reason.starts_with("deletes") => Some("Isso pode apagar algo."),
        Some(regra) if regra.reason.starts_with("sends") => Some("Isso pode enviar algo."),
        Some(regra) if regra.reason.starts_with(CLOSE_REASON) => {
            Some("Isso pode fechar a janela ou encerrar o app.")
        }
        None if !regras.needs_risk_check(&comando, &[]) => None,
        _ if enter => Some("Isso pode enviar ou rodar o que foi escrito."),
        _ => Some("Não sei dizer o que isso faz neste app."),
    }
}
