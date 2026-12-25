/// O shader que desenha a forma do rosto, na linguagem do Metal. O texto fica no código, e o Metal
/// o compila quando o desenho é criado. As contas da forma são as do protótipo aprovado. O
/// material é liso: a cor de base de cada parte e uma luz só.
///
/// Sete contas partem de trechos de código dos artigos de Inigo Quilez, em
/// https://iquilezles.org/articles/: `junta`, `elipsoide`, `capsula`, `normalEm`, `esfera`, o
/// cilindro da orelha e a folga do contorno. Copyright (c) Inigo Quilez, licença MIT, com o aviso
/// inteiro e o que mudou em `vendor/ORIGENS.md`.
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
            if (!bateu) {
                // Fora do rosto, só o contorno, com a borda suavizada.
                float contorno = saturate(1.0 - folga) * some;
                return float4(float3(0.035, 0.037, 0.035) * contorno, contorno);
            }
            // Material liso: a cor de base de cada parte e uma luz só. O acabamento é da #166.
            float3 luz = cabeca(normalize(float3(-0.55, 0.72, 0.80)), n);
            float claro = 0.30 + 0.70 * saturate((dot(normalEm(ro + rd * t, n), luz) + 0.42) / 1.42);
            float3 base = float3(0.875, 0.825, 0.690);
            if (h.y > 5.5) base = float3(0.10, 0.10, 0.10);
            else if (h.y > 4.5) base = float3(0.90, 0.87, 0.79);
            else if (h.y > 2.5) base = float3(0.36, 0.35, 0.34);
            else if (h.y > 1.5) base = float3(0.11, 0.11, 0.12);
            return float4(pow(base * claro, float3(1.0 / 2.2)) * some, some);
        }
        """#
}
