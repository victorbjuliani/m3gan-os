//! Gera o Swift da ponte a partir da biblioteca compilada. Quem chama é o `ponte.sh`.

fn main() {
    uniffi::uniffi_bindgen_swift();
}
