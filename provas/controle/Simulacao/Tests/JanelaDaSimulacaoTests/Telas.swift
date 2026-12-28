import Leitura

// À parte: a ponte também tem um tipo chamado `Leitura`, que esconde o módulo de quem importa os dois.
let telas = [
    Leitura.Monitor(nome: "principal", lugar: Retangulo(x: 0, y: 0, largura: 1440, altura: 900)),
    Leitura.Monitor(nome: "monitor 2", lugar: Retangulo(x: 1440, y: -200, largura: 1920, altura: 1080)),
]
