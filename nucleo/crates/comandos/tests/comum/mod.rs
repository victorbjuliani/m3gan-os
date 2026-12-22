use std::collections::BTreeMap;

use serde::Deserialize;

type Grupos = BTreeMap<String, Vec<String>>;

/// As frases de `frases.json`, agrupadas pelo comando esperado ou pelo motivo da recusa.
#[derive(Deserialize)]
pub struct Frases {
    pub em_qualquer_app: Grupos,
    pub no_navegador: Grupos,
    pub negativas: Grupos,
}

pub fn frases() -> Frases {
    serde_json::from_str(include_str!("../frases.json")).unwrap()
}

pub fn pares(grupos: &Grupos) -> impl Iterator<Item = (&str, &str)> {
    grupos
        .iter()
        .flat_map(|(grupo, frases)| frases.iter().map(move |f| (grupo.as_str(), f.as_str())))
}
