/// O shader que desenha o rosto, na linguagem do Metal. O texto fica no código, e o Metal o
/// compila quando o desenho é criado. As contas da forma e do material são as do protótipo
/// aprovado, com duas diferenças: a oclusão, que escurece as dobras, foi escrita pela fórmula
/// publicada, e o sorteio do granulado usa contas inteiras, para o desenho sair igual em qualquer
/// placa de vídeo.
///
/// Nove contas partem de trechos de código dos artigos de Inigo Quilez, em
/// https://iquilezles.org/articles/: `junta`, `elipsoide`, `capsula`, `normalEm`, `esfera`, o
/// cilindro da orelha, a folga do contorno, `sombra` e `craquelado`. Copyright (c) Inigo Quilez,
/// licença MIT. `filme` é a curva de tons de Krzysztof Narkowicz, que ele liberou em domínio
/// público (CC0) ou sob a licença MIT. `oclusao` é código nosso, escrito pela fórmula que Inigo
/// Quilez mostra na apresentação "Rendering Worlds with Two Triangles", de uma técnica de Alex
/// Evans. Os avisos inteiros e o que mudou estão em `vendor/ORIGENS.md`.
enum ShaderDoRosto {
    /// Os nomes das duas funções do texto que o desenho usa.
    static let vertice = "cantos"
    static let fragmento = "rosto"

    static let texto = #"""
        #include <metal_stdlib>
        using namespace metal;

        // Os números do desenho, na ordem de `NumeroDoRosto`. São todos de 32 bits, sem espaço entre eles.
        struct Numeros {
            float resX, resY;
            float rotX, rotY, rotZ;
            float lidE, lidD;
            float gazeX, gazeY;
            float pupil, ring, glow, mouth, seam, level, eyeB;
            float day;
            float brow, smile, jaw, dark, crack, under, halo;
            float tintR, tintG, tintB;
        };

        #define OLHO float3(0.228, 0.050, 0.392)
        #define RAIO_DO_OLHO 0.157

        // Como o smoothstep, com resultado definido também quando a é maior do que b.
        static float suave(float a, float b, float x) {
            float t = saturate((x - a) / (b - a));
            return t * t * (3.0 - 2.0 * t);
        }

        // Vai de uma cor a outra, com `t` de 0 a 1.
        static float3 mistura(float3 a, float3 b, float t) {
            return a + (b - a) * t;
        }

        // Junta duas formas com a emenda arredondada.
        static float junta(float a, float b, float k) {
            float h = max(k - abs(a - b), 0.0) / k;
            return min(a, b) - h * h * k * 0.25;
        }

        // Fica com o que as duas formas têm em comum, com a quina arredondada.
        static float corta(float a, float b, float k) {
            return -junta(-a, -b, k);
        }

        static float elipsoide(float3 p, float3 r) {
            float a = length(p / r), b = length(p / (r * r));
            return a * (a - 1.0) / b;
        }

        static float capsula(float3 p, float3 a, float3 b, float ra, float rb) {
            float3 q = p - a, c = b - a;
            float h = saturate(dot(q, c) / dot(c, c));
            return length(q - c * h) - mix(ra, rb, h);
        }

        // A distância de um ponto a um trecho de reta: a conta de `capsula`, em duas dimensões.
        static float trecho(float2 p, float2 a, float2 b) {
            float2 q = p - a, c = b - a;
            return length(q - c * saturate(dot(q, c) / dot(c, c)));
        }

        static float2 gira(float2 v, float a) {
            float c = cos(a), s = sin(a);
            return float2(c * v.x + s * v.y, c * v.y - s * v.x);
        }

        static float serra(float x) {
            return abs(fract(x) - 0.5);
        }

        // O vão entre as pálpebras: menor do que zero dentro dele. `o` é a abertura do olho.
        static float vao(float2 q, float o) {
            q.y -= q.x * 0.13;
            float w = q.x > 0.0 ? 0.172 : 0.152;
            float h = 1.0 - pow(min(abs(q.x) / w, 1.0), 2.3);
            return max(max(q.y - mix(-0.056, 0.108, o) * h, -0.066 * h - q.y), abs(q.x) - w);
        }

        // Entorta a boca com o sorriso.
        static float3 curva(float3 p, float sorriso) {
            float x = p.x * p.x;
            return float3(sqrt(x + 0.00004), p.y - sorriso * (2.1 * x - 0.012), p.z + sorriso * 1.75 * x);
        }

        static float labioDeCima(float3 q, float b) {
            return elipsoide(
                q - float3(0.030 + 0.058 * b, -0.316 + 0.012 * b, 0.582),
                float3(0.068 + 0.092 * b, 0.023 - 0.007 * b, 0.042));
        }

        static float labioDeBaixo(float3 q, float b) {
            return elipsoide(
                q - float3(0.0, -0.362 - 0.034 * b, 0.580),
                float3(0.070 + 0.125 * b, 0.026 - 0.008 * b, 0.045));
        }

        // A peça do queixo, que desce quando a boca abre.
        static float queixo(float3 p) {
            return max(max(abs(p.x) - (0.128 + 0.05 * suave(-0.36, -0.70, p.y)), p.y + 0.342), 0.26 - p.z);
        }

        // A quebra da máscara: maior do que zero é o lado que caiu.
        static float quebra(float3 p) {
            float u = dot(p.xy, float2(0.661, -0.75));
            float w = dot(p.xy - float2(0.300, 0.335), float2(0.75, 0.661));
            return w + 0.058 * serra(u * 4.1 + 0.22) + 0.020 * serra(u * 9.7 + 0.61) - 0.0195;
        }

        // A máscara inteira: testa, queixo, maçãs do rosto, nariz, lábios e pálpebras.
        static float pele(float3 p, constant Numeros &n) {
            float3 s = float3(sqrt(p.x * p.x + 0.00004), p.yz);
            float d = elipsoide(p - float3(0.0, 0.17, 0.0), float3(0.60, 0.74, 0.64));
            d = junta(d, elipsoide(p - float3(0.0, -0.30, 0.10), float3(0.37, 0.45, 0.45)), 0.30);
            d = junta(d, elipsoide(s - float3(0.262, -0.150, 0.365), float3(0.19, 0.17, 0.19)), 0.22);
            d = corta(d, -elipsoide(s - float3(0.360, -0.310, 0.548), float3(0.088, 0.138, 0.092)), 0.22);
            d = junta(d, elipsoide(p - float3(0.0, -0.615, 0.375), float3(0.11, 0.085, 0.11)), 0.18);
            d = corta(d, -elipsoide(s - float3(0.234, 0.058, 0.72), float3(0.195, 0.135, 0.23)), 0.13);
            d = junta(d, capsula(p, float3(0.0, 0.12, 0.560), float3(0.0, -0.125, 0.664), 0.029, 0.034), 0.11);
            d = junta(d, length(p - float3(0.0, -0.150, 0.672)) - 0.042, 0.05);
            d = junta(d, length(s - float3(0.045, -0.166, 0.620)) - 0.029, 0.04);
            d = corta(d, -(length(s - float3(0.024, -0.196, 0.664)) - 0.012), 0.016);
            d = corta(d, -capsula(p, float3(0.0, -0.215, 0.690), float3(0.0, -0.285, 0.668), 0.011, 0.014), 0.030);
            float b = n.smile;
            float3 q = curva(p, b);
            d = junta(d, labioDeCima(q, b), 0.030);
            d = junta(d, labioDeBaixo(q, b), 0.032);
            d = corta(
                d,
                -elipsoide(
                    q - float3(0.0, -0.338 - 0.010 * b, 0.66),
                    float3(0.088 + 0.130 * b, 0.0035 + 0.030 * n.mouth + 0.030 * b, 0.082 + 0.055 * b)),
                0.012);
            float3 e = s - OLHO;
            float palpebra = max(abs(length(e) - 0.166) - 0.006, -vao(e.xy, p.x < 0.0 ? n.lidE : n.lidD));
            palpebra = max(palpebra, -(e.z - 0.02));
            return junta(d, palpebra, 0.045);
        }

        // A distância até a superfície mais próxima e a parte a que ela pertence:
        // 1 máscara, 2 olho, 3 calota, 4 orelha, 5 dentes, 6 pescoço.
        static float2 cena(float3 p, constant Numeros &n) {
            float3 s = float3(abs(p.x), p.yz);
            float testa = p.y - (0.500 - 0.62 * p.x * p.x);
            float borda = corta(0.05 - p.z - 0.10 * suave(-0.2, -0.6, p.y), testa, 0.06);
            borda = corta(borda, quebra(p) + 0.25 * step(p.z, 0.0), 0.007);
            float mascara = pele(p, n);
            if (n.jaw > 0.002) {
                float3 pj = p + float3(0.0, n.jaw, 0.0);
                mascara = min(max(mascara, -queixo(p)), max(pele(pj, n), queixo(pj) + 0.005));
            }
            float2 r = float2(corta(mascara, borda, 0.014), 1.0);
            float olho = length(s - OLHO) - RAIO_DO_OLHO;
            if (olho < r.x) r = float2(olho, 2.0);
            float calota = elipsoide(p - float3(0.0, 0.17, -0.05), float3(0.565, 0.70, 0.60));
            calota = junta(calota, elipsoide(p - float3(0.0, -0.28, 0.03), float3(0.33, 0.40, 0.40)), 0.25);
            float anel = length(p.xy - float2(0.0, 0.15));
            calota += 0.004 * suave(0.86, 1.0, cos(anel * 52.0))
                + 0.004 * suave(0.004, 0.0, abs(abs(p.x) - 0.11) - 0.001) * step(0.3, p.y);
            if (calota < r.x) r = float2(calota, 3.0);
            if (n.smile > 0.02 || n.jaw > 0.002) {
                float3 q = curva(p, n.smile);
                float dentes = max(
                    max(abs(q.y + 0.337) - 0.046, q.x - (0.080 + 0.135 * n.smile)),
                    q.z + 1.1 * q.x * q.x * (1.0 - 0.8 * n.smile) - (0.553 + 0.007 * sqrt(abs(sin(q.x * 92.0)))));
                dentes = max(dentes, 0.40 - q.z);
                if (dentes < r.x) r = float2(dentes, 5.0);
            }
            float3 a = s - float3(0.585, 0.03, -0.03);
            a.xy = gira(a.xy, -0.10);
            float2 c = float2(length(a.yz) - 0.125, abs(a.x) - 0.045);
            float orelha = min(max(c.x, c.y), 0.0) + length(max(c, float2(0.0))) - 0.012;
            if (orelha < r.x) r = float2(orelha, 4.0);
            float pescoco = capsula(p, float3(0.0, -0.45, -0.10), float3(0.0, -1.4, -0.16), 0.19, 0.21)
                + 0.007 * cos(p.y * 62.0);
            if (pescoco < r.x) r = float2(pescoco, 6.0);
            return r;
        }

        static float3 normalEm(float3 p, constant Numeros &n) {
            float2 e = float2(0.0016, -0.0016);
            return normalize(
                e.xyy * cena(p + e.xyy, n).x + e.yyx * cena(p + e.yyx, n).x
                    + e.yxy * cena(p + e.yxy, n).x + e.xxx * cena(p + e.xxx, n).x);
        }

        // Leva do espaço da tela para o da cabeça, que gira nos três eixos.
        static float3 cabeca(float3 v, constant Numeros &n) {
            v.xy = gira(v.xy, n.rotZ);
            v.yz = gira(v.yz, n.rotY);
            v.xz = gira(v.xz, n.rotX);
            return v;
        }

        // Onde o raio entra e sai de uma esfera.
        static float2 esfera(float3 ro, float3 rd, float3 c, float r) {
            float3 oc = ro - c;
            float b = dot(oc, rd), d = b * b - dot(oc, oc) + r * r;
            if (d < 0.0) return float2(1e9, -1e9);
            d = sqrt(d);
            return float2(-b - d, -b + d);
        }

        // Embaralha os bits de um inteiro. O sorteio usa contas inteiras para sair igual em
        // qualquer placa de vídeo: com seno, ele muda de uma placa para outra.
        static uint embaralha(uint x) {
            x *= 0x5D559D9Du;
            x ^= x >> 16;
            x *= 0xDB017387u;
            x ^= x >> 15;
            return x;
        }

        // Um número de 0 a 1 sorteado para cada inteiro.
        static float sorteio(float n) {
            return float(embaralha(uint(int(n))) >> 8) / 16777216.0;
        }

        // Ruído de uma dimensão: vai do sorteio de um inteiro ao do vizinho.
        static float ruido(float x) {
            float f = fract(x);
            return mix(sorteio(floor(x)), sorteio(floor(x) + 1.0), f * f * (3.0 - 2.0 * f));
        }

        // Dois números de 0 a 1 sorteados para cada célula de uma grade.
        static float2 sorteio2(float2 p) {
            uint h = embaralha(uint(int(p.x)) + embaralha(uint(int(p.y))));
            return float2(float(h >> 16), float(h & 0xFFFFu)) / 65536.0;
        }

        // O craquelado do esmalte: perto de zero na borda entre duas células. Cada célula da
        // grade tem um ponto sorteado, e a conta guarda a distância aos dois pontos mais próximos.
        static float craquelado(float2 x) {
            float2 celula = floor(x), dentro = fract(x);
            float primeiro = 8.0, segundo = 8.0;
            for (int j = -1; j <= 1; j++) {
                for (int i = -1; i <= 1; i++) {
                    float2 g = float2(float(i), float(j));
                    float2 r = g + sorteio2(celula + g) - dentro;
                    float d = dot(r, r);
                    if (d < primeiro) {
                        segundo = primeiro;
                        primeiro = d;
                    } else if (d < segundo) {
                        segundo = d;
                    }
                }
            }
            return sqrt(segundo) - sqrt(primeiro);
        }

        // A oclusão escurece as dobras do rosto: vale 1 no ponto aberto e cai onde outra parte do
        // rosto fica perto, na direção da normal. Segue a fórmula que Inigo Quilez mostra em
        // "Rendering Worlds with Two Triangles", de uma técnica de Alex Evans: cinco passos ao
        // longo da normal e, em cada um, quanto a distância até o rosto fica abaixo do passo, com
        // metade do peso do passo anterior.
        static float oclusao(float3 p, float3 normal, constant Numeros &n) {
            float soma = 0.0, peso = 0.5;
            for (int i = 1; i <= 5; i++) {
                float passo = 0.035 * float(i);
                soma += peso * (passo - cena(p + normal * passo, n).x);
                peso *= 0.5;
            }
            return saturate(1.0 - 9.0 * soma);
        }

        // Quanto da luz chega a um ponto: 1 com o caminho livre e 0 na sombra, com a borda suave.
        static float sombra(float3 p, float3 luz, constant Numeros &n) {
            float t = 0.03, r = 1.0;
            for (int i = 0; i < 12; i++) {
                float h = cena(p + luz * t, n).x;
                r = min(r, 7.0 * h / t);
                t += clamp(h, 0.03, 0.16);
                if (r < 0.02 || t > 1.3) break;
            }
            return saturate(r);
        }

        // As luzes da sala, já no espaço da cabeça: a principal, a fria de lado, a de trás e o
        // teto, com a cor da luz quente e a da fria.
        struct Luzes {
            float3 chave, lado, tras, cima;
            float3 quente, fria;
        };

        // O ponto em que o raio bateu e o que as luzes fazem nele.
        struct Toque {
            float3 p, normal, raio, reflexo;
            // 1 fora das dobras, menos dentro delas, e 1 com a luz principal livre, 0 na sombra.
            float dobra, livre;
            // A luz principal dando a volta na peça, a mesma luz só de frente e a fria de lado.
            float volta, direta, lado;
            // Quanto a peça está virada para quem olha e o reflexo que cresce quando ela vira.
            float frente, rasante;
        };

        // O estúdio que as peças refletem: uma caixa de luz na frente, uma faixa fria ao lado e o
        // teto. `r` já está no espaço da cabeça, e `fosco` espalha o reflexo.
        static float3 estudio(float3 r, float fosco, Luzes luz, constant Numeros &n) {
            float caixa = suave(mix(0.940, 0.30, fosco), mix(0.992, 0.92, fosco), dot(r, luz.chave))
                * mix(3.6, 1.15, fosco) * (1.0 - 0.85 * n.under)
                + suave(0.70, 0.97, dot(r, luz.chave)) * 0.28 * (1.0 - fosco);
            float faixa = suave(mix(0.90, 0.20, fosco), mix(0.965, 0.90, fosco), dot(r, luz.lado))
                * mix(1.9, 0.9, fosco);
            return luz.quente * caixa + luz.fria * faixa
                + float3(0.105, 0.112, 0.118) * suave(-0.25, 0.95, dot(r, luz.cima)) + 0.012;
        }

        // A luz dos olhos que contorna a peça por trás.
        static float3 contraluz(Toque t, Luzes luz, float3 tinta) {
            return mistura(luz.fria, tinta, 0.82) * pow(1.0 - t.frente, 3.0)
                * suave(-0.40, 0.50, dot(t.normal, luz.tras)) * t.dobra;
        }

        // A porcelana esmaltada da máscara, com a pintura dela: lábios, olhos, sobrancelhas,
        // emendas e rachaduras.
        static float3 corDaMascara(Toque t, Luzes luz, constant Numeros &n) {
            float3 p = t.p, tinta = float3(n.tintR, n.tintG, n.tintB);
            // Na peça do queixo, a pintura desce com ela.
            float3 pc = p;
            if (n.jaw > 0.002 && queixo(p + float3(0.0, n.jaw, 0.0)) < 0.012) pc.y += n.jaw;
            float3 s = float3(abs(p.x), p.yz), e = s - OLHO, qc = curva(pc, n.smile);
            // De longe, o craquelado e os cílios somem.
            float dePerto = suave(250.0, 560.0, n.resY);
            float3 cor = float3(0.875, 0.825, 0.690);
            cor *= 0.93
                + 0.10 * suave(0.05, 0.45, ruido(p.x * 9.0 + 31.0) * ruido(p.y * 7.0 + p.x * 3.0 + 9.0));
            cor = mistura(
                cor, float3(0.44, 0.41, 0.31), 0.22 * suave(0.085, -0.01, 0.5 - p.y - 0.62 * p.x * p.x));
            float manchas = suave(
                0.30, 0.62,
                ruido(p.x * 3.1 + 7.0) * 0.5 + ruido(p.y * 2.7 + p.x * 1.3 + 2.0) * 0.5 + 0.18 * n.crack);
            cor *= 1.0 - 0.13 * dePerto * manchas * (0.35 + 0.65 * n.crack)
                * suave(0.026, 0.006, craquelado(p.xy * 5.6 + float2(p.z * 1.6, p.z * 0.9)));
            float labio = suave(
                0.010, -0.004, min(labioDeCima(qc, n.smile), labioDeBaixo(qc, n.smile)) - 0.004);
            cor = mistura(cor, float3(0.082, 0.030, 0.027), 0.94 * labio);
            // A linha preta da pálpebra de cima, o vinco acima dela e os cílios de baixo.
            float aberto = p.x < 0.0 ? n.lidE : n.lidD;
            float op = vao(e.xy, aberto);
            float hh = 1.0 - pow(min(abs(e.x) / (e.x > 0.0 ? 0.172 : 0.152), 1.0), 2.3);
            float emCima = suave(
                -0.006, 0.004, e.y - e.x * 0.13 - 0.5 * (mix(-0.056, 0.108, aberto) - 0.066) * hh);
            cor = mistura(
                cor, float3(0.030, 0.030, 0.028),
                emCima * suave(0.017, 0.009, op) * step(-0.03, op));
            cor = mistura(
                cor, float3(0.22, 0.20, 0.16),
                0.40 * suave(0.007, 0.001, abs(op - 0.036)) * suave(0.02, 0.06, e.y)
                    * suave(0.17, 0.11, abs(e.x)));
            float cilios = suave(0.30, 0.10, serra(e.x * 31.0 - op * 7.0)) * suave(0.006, 0.012, op)
                * suave(0.046, 0.020, op) * suave(-0.06, 0.02, e.x) * suave(0.165, 0.12, e.x);
            cor = mistura(cor, float3(0.07, 0.06, 0.05), 0.58 * (1.0 - emCima) * cilios * dePerto);
            // As sobrancelhas, que sobem e descem com `brow`.
            float bx = (s.x - 0.225) / 0.155;
            float by = 0.252 + 0.026 * (1.0 - bx * bx) + 0.012 * bx - n.brow * (0.030 - 0.030 * bx);
            cor = mistura(
                cor, float3(0.12, 0.105, 0.085),
                0.78 * suave(1.0, 0.78, abs(bx))
                    * suave(0.0105 * (1.10 - 0.6 * bx), 0.003, abs(s.y - by)));
            // As emendas das peças: a do queixo e a das têmporas.
            float emenda = suave(0.0042, 0.0016, abs(s.x - (0.128 + 0.05 * suave(-0.36, -0.70, pc.y))))
                * step(pc.y, -0.345) * step(0.0, s.z);
            float tempora = 0.455 - 0.12 * pow(max(s.y - 0.20, 0.0) / 0.5, 2.0);
            emenda = max(emenda, suave(0.0045, 0.0016, abs(s.x - tempora)) * step(0.20, s.y));
            cor *= 1.0 - 0.76 * emenda;
            // O escuro em volta dos olhos.
            float olheira = suave(0.25, 0.07, length((s.xy - float2(0.232, 0.045)) * float2(1.0, 1.22)));
            cor *= mistura(float3(1.0), float3(0.215, 0.200, 0.170), olheira * n.dark * 0.92);
            // As rachaduras pintadas: um ramo aparece primeiro, e o outro, com `crack` mais alto.
            float2 a = float2(-0.392, 0.225), b = float2(-0.340, 0.300), c = float2(-0.300, -0.180);
            float2 d = float2(-0.255, 0.345);
            float ramo1 = min(
                min(trecho(p.xy, float2(-0.335, 0.135), a), trecho(p.xy, a, b)),
                min(trecho(p.xy, b, float2(-0.395, 0.395)), trecho(p.xy, b, d)));
            float ramo2 = min(
                min(trecho(p.xy, d, float2(-0.205, 0.440)), trecho(p.xy, a, float2(-0.455, 0.215))),
                min(trecho(p.xy, float2(-0.245, -0.075), c), trecho(p.xy, c, float2(-0.262, -0.262))));
            ramo2 = min(ramo2, trecho(p.xy, c, float2(-0.375, -0.215)));
            float a1 = suave(0.15, 0.45, n.crack), a2 = suave(0.55, 0.95, n.crack);
            float risco = max(suave(0.0050, 0.0016, ramo1) * a1, suave(0.0050, 0.0016, ramo2) * a2);
            float sujo = max(suave(0.020, 0.004, ramo1) * a1, suave(0.020, 0.004, ramo2) * a2);
            cor *= (1.0 - 0.88 * risco) * (1.0 - 0.16 * sujo);
            emenda = max(emenda, risco * 0.8);
            // A borda do caco mostra a massa branca, sem esmalte.
            float caco = suave(-0.020, -0.004, quebra(p));
            cor = mistura(
                cor, float3(0.80, 0.785, 0.74) * (0.93 + 0.07 * ruido(p.x * 140.0 + p.y * 90.0)), caco);
            float esmalte = (1.0 - caco) * mix(1.0, 1.5, labio);
            // A luz principal, a fria de cima e de lado, e um tom quente onde a luz acaba.
            float chave = t.volta * t.volta * mix(0.26, 1.0, t.livre)
                * mix(1.0, 0.22 + 1.25 * suave(0.62, -0.62, p.y), n.under);
            float3 fria = luz.fria * (0.082 + 0.058 * dot(t.normal, luz.cima) + t.lado * 0.30) * t.dobra;
            float3 clara = cor * (luz.quente * chave * 1.04 + fria);
            clara += cor * float3(1.0, 0.78, 0.50) * 0.085 * suave(0.02, 0.34, t.volta)
                * suave(0.80, 0.34, t.volta) * t.dobra;
            clara *= mistura(float3(0.50, 0.50, 0.47), float3(1.0), suave(0.0, 0.75, t.dobra));
            // O esmalte reflete o estúdio, mais de lado do que de frente.
            float reflete = (0.052 + 0.948 * t.rasante) * esmalte;
            clara = clara * (1.0 - 0.6 * reflete)
                + estudio(t.reflexo, 0.045, luz, n) * reflete * mix(0.30, 1.0, t.livre)
                    * mix(0.45, 1.0, t.dobra);
            // A luz dos olhos contorna o rosto, acende as emendas e tinge a pálpebra.
            clara += contraluz(t, luz, tinta) * (0.16 + 0.60 * n.seam + 0.30 * n.under);
            clara += tinta * emenda * n.seam * 1.5;
            return clara
                + cor * tinta * n.glow * n.halo * 0.055 * suave(0.34, 0.12, length(e)) * t.dobra;
        }

        // Os dentes. O vão entre um dente e outro e a linha da gengiva são escuros.
        static float3 corDosDentes(Toque t, Luzes luz, constant Numeros &n) {
            float3 q = curva(t.p, n.smile);
            float dente = suave(0.0, 0.30, abs(sin(q.x * 92.0))) * suave(0.0012, 0.0040, abs(q.y + 0.342));
            float3 cor = float3(0.90, 0.87, 0.79) * mix(0.14, 1.0, dente)
                * (luz.quente * t.volta * 0.95 + luz.fria * 0.22) * mix(0.35, 1.0, t.dobra)
                * suave(0.225, 0.14, q.x);
            return cor
                + estudio(t.reflexo, 0.08, luz, n) * (0.05 + 0.95 * t.rasante) * dente
                    * mix(0.3, 1.0, t.livre);
        }

        // O olho de vidro. A íris fica num plano recuado dentro do vidro: o raio entra, desvia e
        // bate nela.
        static float3 corDoOlho(Toque t, Luzes luz, constant Numeros &n) {
            float lado = t.p.x < 0.0 ? -1.0 : 1.0;
            float3 tinta = float3(n.tintR, n.tintG, n.tintB);
            float3 e = float3(abs(t.p.x), t.p.yz) - OLHO;
            float3 v = (t.p - OLHO * float3(lado, 1.0, 1.0)) / RAIO_DO_OLHO;
            float3 olhar = normalize(float3(n.gazeX - lado * 0.03, n.gazeY, 1.0));
            // O olho da direita da tela apaga com `eyeB`.
            float vg = dot(v, olhar), aceso = lado > 0.0 ? n.eyeB : 1.0;
            float3 desvio = refract(t.raio, v, 0.74);
            float3 q = v + desvio * max((0.75 - vg) / min(dot(desvio, olhar), -0.05), 0.0);
            float3 ux = normalize(cross(float3(0.0, 1.0, 0.0), olhar)), uy = cross(olhar, ux);
            float2 ic = float2(dot(q, ux), dot(q, uy)) / 0.60;
            float r = length(ic), th = atan2(ic.y, ic.x), pupila = mix(0.15, 0.46, n.pupil);
            float fibra = mix(0.5 + 0.5 * ruido(th * 20.0 + 3.0) * ruido(th * 57.0 + r * 4.0), 1.0, 0.3);
            float3 iris = tinta * mix(0.10, 0.80, suave(1.0, pupila, r) * fibra);
            // Um diafragma de sete lâminas no lugar da pupila redonda.
            float sg = 0.8976, an = th + n.ring * 0.12 + pupila * 1.3;
            float pr = r * cos(an - sg * floor(an / sg) - sg * 0.5) / cos(sg * 0.5);
            float lamina = suave(pupila + 0.20, pupila + 0.02, pr)
                * suave(pupila - 0.012, pupila + 0.012, pr);
            iris = mistura(
                iris, float3(0.16, 0.16, 0.17) * (0.45 + 0.9 * fract(an / sg)) + tinta * 0.05, lamina * 0.85);
            // Os anéis de luz: dois na íris e um em volta do diafragma.
            float r1 = suave(0.022, 0.008, abs(r - 0.865)) * step(0.30, fract((th + n.ring) / 6.2832 * 3.0));
            float r2 = suave(0.016, 0.006, abs(r - 0.705))
                * step(0.5, fract((th - n.ring * 1.7) / 6.2832 * 24.0));
            float r3 = suave(0.020, 0.007, abs(pr - pupila - 0.035));
            float3 aneis = (tinta * (r1 * 2.1 + r2 * 1.3 + r3 * 1.6) + (r1 + r3) * 0.30) * n.glow;
            // A luz bate de um lado e acende o lado oposto da íris.
            float2 l2 = normalize(float2(dot(luz.chave, ux), dot(luz.chave, uy)) + 1e-4);
            float oposto = suave(0.2, 1.0, -dot(ic, l2) / max(r, 0.05)) * suave(pupila, 0.9, r);
            iris = iris * (0.50 + 0.55 * n.glow + 0.55 * oposto) + aneis;
            iris = mistura(iris, float3(0.008, 0.008, 0.011), suave(pupila + 0.014, pupila - 0.014, pr));
            float borda = suave(0.84, 1.0, r);
            iris *= 1.0 - 0.94 * borda;
            // Apagada, a íris fica cinza.
            iris = mistura(float3(0.11, 0.11, 0.12) * (0.5 + fibra) * (1.0 - 0.9 * borda), iris, aceso);
            // O branco do olho, mais escuro e mais quente perto da pálpebra.
            float na = acos(clamp(vg, -1.0, 1.0)), limbo = suave(0.58, 0.665, na);
            float3 branco = float3(0.845, 0.830, 0.770) * (0.70 + 0.30 * suave(1.35, 0.55, na));
            branco = mistura(branco, branco * float3(0.86, 0.74, 0.66), 0.35 * suave(0.9, 1.5, na));
            // O branco recebe a luz da sala, e a íris acende sozinha.
            float volta = saturate((dot(v, luz.chave) + 0.45) / 1.45);
            float3 cor = mistura(iris, branco, limbo)
                * mix(0.42 + 0.70 * volta, 0.30 + 0.50 * volta, 1.0 - limbo) * mix(0.55, 1.0, t.livre)
                + iris * (1.0 - limbo) * 0.55 * n.glow * aceso;
            // A pálpebra de cima faz sombra no olho.
            float palpebra = suave(0.012, -0.050, vao(e.xy, t.p.x < 0.0 ? n.lidE : n.lidD)) * 0.75 + 0.25;
            palpebra *= mix(0.46, 1.0, suave(0.05, -0.03, e.y));
            // O vidro reflete uma janela, com o caixilho em cruz, e a luz fria de lado.
            float3 wx = normalize(cross(luz.cima, luz.chave)), wy = cross(luz.chave, wx);
            float jx = dot(t.reflexo, wx), jy = dot(t.reflexo, wy);
            float janela = suave(0.115, 0.090, abs(jx)) * suave(0.150, 0.120, abs(jy))
                * step(0.0, dot(t.reflexo, luz.chave));
            janela *= 1.0 - 0.55 * suave(0.012, 0.004, abs(jx)) - 0.55 * suave(0.012, 0.004, abs(jy + 0.01));
            return cor * palpebra + luz.quente * janela * 1.25 * mix(0.25, 1.0, palpebra)
                + luz.fria * suave(0.93, 0.99, dot(t.reflexo, luz.lado)) * 0.20 + 0.05 * t.rasante;
        }

        // A borracha sanfonada do pescoço.
        static float3 corDoPescoco(Toque t, Luzes luz, constant Numeros &n) {
            float sanfona = 0.5 + 0.5 * cos(t.p.y * 62.0);
            float3 cor = float3(0.030, 0.032, 0.031) * (0.25 + 1.1 * t.direta * t.livre + 0.5 * t.lado)
                * mix(0.25, 1.0, t.dobra) * (0.55 + 0.45 * sanfona);
            cor += estudio(t.reflexo, 0.55, luz, n) * (0.035 + 0.5 * t.rasante) * sanfona
                * mix(0.3, 1.0, t.dobra);
            return cor
                + mistura(luz.fria, float3(n.tintR, n.tintG, n.tintB), 0.8) * pow(1.0 - t.frente, 3.0)
                    * 0.10 * t.dobra;
        }

        // O titânio escovado da calota e das orelhas. `orelha` diz qual das duas peças é.
        static float3 corDoMetal(Toque t, bool orelha, Luzes luz, constant Numeros &n) {
            float3 p = t.p, tinta = float3(n.tintR, n.tintG, n.tintB);
            float escovado = 0.86 + 0.14 * ruido(p.y * 64.0 + p.x * 13.0) + 0.08 * ruido(p.y * 19.0);
            float3 base = float3(0.360, 0.350, 0.338) * (orelha ? 1.18 : 1.0);
            // O escovado estica o reflexo no sentido contrário ao dos riscos.
            float3 riscado = normalize(t.reflexo + luz.cima * (ruido(p.y * 86.0 + p.x * 7.0) - 0.5) * 0.55);
            float3 cor = estudio(riscado, 0.55, luz, n) * base * 0.74 * escovado * mix(0.22, 1.0, t.dobra)
                * mix(0.60, 1.0, t.livre);
            cor += base * (0.030 + 0.10 * t.direta * t.livre) * t.dobra;
            cor += estudio(t.reflexo, 0.30, luz, n) * mistura(base * 0.08, float3(0.30), t.rasante)
                * mix(0.25, 1.0, t.dobra);
            cor += contraluz(t, luz, tinta) * (0.14 + 0.50 * n.seam + 0.25 * n.under);
            if (orelha) {
                // O anel de luz da orelha, que acende com `level`.
                float anel = abs(length((float3(abs(p.x), p.yz) - float3(0.585, 0.03, -0.03)).yz) - 0.088);
                cor = mistura(cor, cor * 0.25, suave(0.030, 0.022, anel));
                return cor + tinta * suave(0.014, 0.006, anel) * (0.25 + 1.6 * n.level + 0.9 * n.glow * 0.6);
            }
            if (p.z < -0.2) {
                // O adesivo amarelo da nuca, com dois olhos e um sorriso.
                float2 m = (p.xy - float2(0.0, 0.16)) / 0.17;
                float olhos = min(
                    length((m - float2(-0.30, 0.24)) * float2(1.5, 1.0)),
                    length((m - float2(0.30, 0.24)) * float2(1.5, 1.0)));
                float sorriso = max(abs(length(m - float2(0.0, 0.06)) - 0.60) - 0.055, m.y + 0.12);
                float3 adesivo = mistura(
                    float3(0.98, 0.77, 0.10), float3(0.06, 0.03, 0.03),
                    max(suave(0.17, 0.14, olhos), suave(0.02, -0.01, sorriso)));
                cor = mistura(
                    cor,
                    adesivo * (0.35 + 0.75 * t.volta + 0.25 * t.dobra)
                        + estudio(t.reflexo, 0.2, luz, n) * 0.03,
                    suave(1.01, 0.98, length(m)));
            }
            if (p.z > 0.0) {
                // O fio de luz na borda da calota, junto da testa, que acende com `seam`.
                cor += tinta * suave(0.007, 0.002, abs(p.y - (0.500 - 0.62 * p.x * p.x) - 0.030))
                    * (0.10 + 1.9 * n.seam);
            }
            return cor;
        }

        // O brilho dos olhos que vaza para fora deles, com o olho de frente e aberto.
        static float3 brilho(float3 ro, float3 rd, constant Numeros &n) {
            float soma = 0.0;
            for (int i = 0; i < 2; i++) {
                float lado = i == 0 ? -1.0 : 1.0;
                float3 oc = OLHO * float3(lado, 1.0, 1.0) - ro;
                // A distância do centro do olho ao raio, pela projeção. A diferença de quadrados
                // multiplicaria por milhares o erro do seno e do cosseno de cada placa de vídeo.
                float d = length(oc - rd * (dot(oc, rd) / dot(rd, rd)));
                float3 olhar = normalize(float3(n.gazeX - lado * 0.03, n.gazeY, 1.0));
                soma += exp(-max(d - 0.06, 0.0) * 13.0) * suave(0.15, 0.75, dot(olhar, -rd))
                    * suave(0.05, 0.6, lado < 0.0 ? n.lidE : n.lidD) * (lado > 0.0 ? n.eyeB : 1.0);
            }
            return float3(n.tintR, n.tintG, n.tintB) * soma * n.halo * n.glow * 0.38;
        }

        // A curva de tons de cinema, que segura as luzes fortes sem estourar.
        static float3 filme(float3 x) {
            x *= 0.92;
            return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
        }

        struct Canto {
            float4 posicao [[position]];
        };

        // Um triângulo só, que cobre o desenho inteiro.
        vertex Canto cantos(uint id [[vertex_id]]) {
            Canto canto;
            canto.posicao = float4(float2((id << 1) & 2, id & 2) * 2.0 - 1.0, 0.0, 1.0);
            return canto;
        }

        fragment float4 rosto(Canto canto [[stage_in]], constant Numeros &n [[buffer(0)]]) {
            float2 res = float2(n.resX, n.resY);
            // No Metal, o y do pixel cresce para baixo. Nas contas do protótipo, para cima.
            float2 uv = (float2(canto.posicao.x, res.y - canto.posicao.y) * 2.0 - res) / res.y;
            float3 pivo = float3(0.0, -0.55, -0.05);
            float3 ro = cabeca(float3(0.0, 0.02, 4.2) - pivo, n) + pivo;
            float3 rd = cabeca(normalize(float3(uv * 0.305, -1.0)), n);
            // O pescoço some aos poucos na borda de baixo.
            float some = suave(-1.0, -0.74, uv.y);
            float pixel = 0.305 * 2.0 / res.y;
            float2 cima = esfera(ro, rd, float3(0.0, 0.02, 0.02), 0.96);
            float2 baixo = esfera(ro, rd, float3(0.0, -0.95, -0.13), 0.60);
            float t = min(cima.x, baixo.x), fim = max(cima.y, baixo.y);
            float2 h = float2(1.0);
            float folga = 1.0;
            bool bateu = false;
            if (t < 1e8) {
                for (int i = 0; i < 84; i++) {
                    h = cena(ro + rd * t, n);
                    if (h.x < 0.0006 * t) {
                        bateu = true;
                        break;
                    }
                    folga = min(folga, h.x / (pixel * t));
                    t += h.x * 0.86;
                    if (t > fim) break;
                }
            }
            float3 vaza = brilho(ro, rd, n) * some;
            if (!bateu) {
                // Fora do rosto, o contorno, com a borda suavizada, e o brilho dos olhos.
                float contorno = saturate(1.0 - folga) * some;
                return float4(
                    float3(0.035, 0.037, 0.035) * contorno + vaza,
                    min(1.0, contorno + dot(vaza, float3(0.45))));
            }
            // As luzes ficam paradas na sala e giram para o espaço da cabeça. A principal desce
            // para baixo do rosto e esquenta com `under`.
            Luzes luz;
            luz.chave = cabeca(
                normalize(mistura(float3(-0.55, 0.72, 0.80), float3(-0.10, -0.98, 0.62), n.under)), n);
            luz.lado = cabeca(normalize(float3(0.95, 0.18, -0.32)), n);
            luz.tras = cabeca(normalize(float3(0.25, -0.45, -1.0)), n);
            luz.cima = cabeca(float3(0.0, 1.0, 0.0), n);
            luz.quente = mistura(float3(1.0, 0.965, 0.90), float3(1.0, 0.84, 0.56) * 0.90, n.under);
            luz.fria = float3(0.68, 0.74, 0.82);
            Toque toque;
            toque.p = ro + rd * t;
            toque.normal = normalEm(toque.p, n);
            toque.raio = rd;
            toque.reflexo = reflect(rd, toque.normal);
            toque.dobra = oclusao(toque.p, toque.normal, n);
            toque.livre = sombra(toque.p + toque.normal * 0.004, luz.chave, n);
            float deFrente = dot(toque.normal, luz.chave);
            toque.volta = saturate((deFrente + 0.42) / 1.42);
            toque.direta = max(deFrente, 0.0);
            toque.lado = max(dot(toque.normal, luz.lado), 0.0);
            toque.frente = max(dot(toque.normal, -rd), 0.0);
            toque.rasante = pow(1.0 - toque.frente, 5.0);
            float3 cor;
            if (h.y < 1.5) cor = corDaMascara(toque, luz, n);
            else if (h.y < 2.5) cor = corDoOlho(toque, luz, n);
            else if (h.y < 4.5) cor = corDoMetal(toque, h.y > 3.5, luz, n);
            else if (h.y < 5.5) cor = corDosDentes(toque, luz, n);
            else cor = corDoPescoco(toque, luz, n);
            cor = pow(filme(cor * 0.90), float3(1.0 / 2.2));
            return float4(cor * some + vaza * 0.6, some);
        }
        """#
}
