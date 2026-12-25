//! O que protege a pessoa: as regras que decidem se um passo segue, pede confirmação ou é
//! recusado, e a conferência que decide se a tarefa terminou.
//!
//! As regras rodam aqui, sem rede e sem modelo. O texto solto da tela não entra nelas, e um
//! nome lido na tela só pode fazer o passo pedir confirmação. Na dúvida, o passo pede.

mod conferencia;
mod dito;
mod endereco;
mod gate;
mod regras;
mod texto;

pub use conferencia::{Conferencia, Configuracao, Fim};
pub use dito::{AppCitado, app_novo};
pub use regras::{Regras, citar};
