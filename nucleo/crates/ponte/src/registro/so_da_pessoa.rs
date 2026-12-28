//! O que o `RegistroDeFora` não pode fazer. Cada ordem compila com o `Registro` e não compila com
//! ele. O primeiro trecho garante que o segundo falha pelo tipo, e não por um nome errado.

macro_rules! so_da_pessoa {
    ($($nome:ident: $ordem:literal,)+) => {$(
        #[doc = concat!(
            "```\nasync fn f(r: std::sync::Arc<m3gan_ponte::Registro>) { let _ = r.", $ordem,
            ".await; }\n```\n\n",
            "```compile_fail\nasync fn f(r: std::sync::Arc<m3gan_ponte::RegistroDeFora>) { let _ = r.",
            $ordem, ".await; }\n```",
        )]
        struct $nome;
    )+};
}

so_da_pessoa! {
    Ler: "ler()",
    Estrago: "estrago()",
    Responder: "responder(true)",
    Apagar: "apagar(interacoes::Id(1))",
    ApagarTudo: "apagar_tudo(vec![])",
    ApagarSemVer: "apagar_sem_ver()",
    Exportar: "exportar()",
    Pausar: "pausar()",
    VoltarAGuardar: "voltar_a_guardar()",
    MudarPrazo: "mudar_prazo(30, vec![], 0)",
}
