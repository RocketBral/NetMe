# Compõe as músicas da retrospectiva, uma por tema, e grava em assets/recap/*.ogg.
# Tudo é gerado aqui, sem amostras de terceiros. Cada faixa emenda no próprio começo.
# Uso: python tool/recap/musicas.py [tema ...]   (precisa de numpy e ffmpeg)
import numpy as np, subprocess, os, sys, wave
SR = 44100
AQUI = os.path.dirname(os.path.abspath(__file__))
SAIDA = os.path.join(AQUI, '..', '..', 'assets', 'recap')
rnd = np.random.default_rng(7)
N = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}

def hz(n):
    """'A4', 'F#3', 'Bb2' ou número MIDI."""
    if isinstance(n, str):
        m = N[n[0]] + (n[1] == '#') - (n[1] == 'b') + 12 * (int(n[-1]) + 1)
    else: m = n
    return 440 * 2 ** ((m - 69) / 12)

class Faixa:
    """Um círculo de som: o que passa do fim volta ao começo."""
    def __init__(s, bpm, tempos):
        s.b = 60 / bpm; s.n = int(tempos * s.b * SR); s.seco = np.zeros((2, s.n)); s.eco = np.zeros((2, s.n))
    def toca(s, tempo, som, ganho=.2, pan=0., eco=.2):
        i = (int(tempo * s.b * SR) + np.arange(len(som))) % s.n
        for c, g in enumerate((np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4))):
            np.add.at(s.seco[c], i, som * ganho * g); np.add.at(s.eco[c], i, som * ganho * g * eco)
    def filtro(s, x, ganho_por_hz):
        return np.fft.irfft(np.fft.rfft(x, axis=-1) * ganho_por_hz(np.fft.rfftfreq(s.n, 1 / SR)), s.n)
    def sala(s, segundos=1.8, brilho=4500):
        t = np.arange(int(segundos * SR)) / SR
        out = []
        for c in range(2):
            ir = rnd.standard_normal(len(t)) * np.exp(-6.9 * t / segundos); ir[:int(.012 * SR)] = 0
            ir = np.pad(ir / np.sqrt((ir ** 2).sum()), (0, max(0, s.n - len(ir))))[:s.n]
            f = np.fft.rfftfreq(s.n, 1 / SR)
            H = np.fft.rfft(ir) / (1 + (f / brilho) ** 2) * (f / (f + 180))
            out.append(np.fft.irfft(np.fft.rfft(s.eco[c]) * H, s.n))
        return np.array(out)
    def repete(s, tempo, volta=.4, vezes=4):
        d = int(tempo * s.b * SR); x = s.eco.copy()
        return sum(np.roll(x[::-1] if k % 2 else x, d * k, axis=1) * volta ** k for k in range(1, vezes + 1))

def env(n, a, d=0., sus=1., r=.05):
    a, r = max(1, int(a * SR)), max(1, int(r * SR)); e = np.ones(n) * sus
    dn = int(d * SR)
    if dn: e = sus + (1 - sus) * np.exp(-np.arange(n) / (dn / 3))
    e[:min(a, n)] *= np.linspace(0, 1, a)[:n]; r = min(r, n)
    e[-r:] *= np.linspace(1, 0, r); return e
def T(dur): return np.arange(int(dur * SR)) / SR

def soma(f, dur, cai=1., corte=6000, impar=False, vib=0., desaf=(0,)):
    """Onda por harmônicos: 1/k^cai até o corte, sem chiado de digitalização."""
    t = T(dur); y = np.zeros(len(t))
    fase = vib * np.sin(2 * np.pi * 5.2 * t) * np.clip(t * 2 - .3, 0, 1) if vib else 0
    for c in desaf:
        g = f * 2 ** (c / 1200); p0 = rnd.uniform(0, 6.28)
        for k in range(1, 40, 2 if impar else 1):
            if g * k > min(corte * 2.2, 15000): break
            y += np.sin(2 * np.pi * g * k * t + p0 * k + fase * k) / k ** cai / (1 + (g * k / corte) ** 3)
    return y / len(desaf)
def cordas(f, dur, corte=2200): return soma(f, dur, 1.1, corte, vib=.12, desaf=(-9, 0, 8)) * env(int(dur * SR), .35, r=.45)
def almofada(f, dur, corte=1300): return soma(f, dur, 1.2, corte, desaf=(-12, -4, 5, 13)) * env(int(dur * SR), min(1.2, dur * .3), r=min(1.4, dur * .35))
def piano(f, dur=1.6, duro=1.):
    t = T(dur); y = np.zeros(len(t))
    for k in range(1, 12):
        fk = f * k * np.sqrt(1 + .0004 * k * k)
        if fk > 9000: break
        y += np.sin(2 * np.pi * fk * t) * np.exp(-t * (1.6 + .55 * k) * (f / 330) ** .35) / k ** (1.5 / duro)
    return y * env(len(t), .003, r=.08) + rnd.standard_normal(len(t)) * np.exp(-t * 300) * .03
def sino(f, dur=2.2, r=3.5, m=1.6):
    t = T(dur); return np.sin(2 * np.pi * f * t + m * np.exp(-t * 6) * np.sin(2 * np.pi * f * r * t)) * np.exp(-t * 2.6) * env(len(t), .002, r=.2)
def vibrafone(f, dur=1.8):
    t = T(dur); return (np.sin(2 * np.pi * f * t) + .25 * np.sin(2 * np.pi * f * 4 * t) * np.exp(-t * 9)) * np.exp(-t * 2) * (1 + .22 * np.sin(2 * np.pi * 5 * t)) * env(len(t), .004, r=.2)
def metal(f, dur, forte=1.):
    t = T(dur); y = np.zeros(len(t)); a = np.clip(t / .07, 0, 1)
    for k in range(1, 18):
        if f * k > 7000: break
        y += np.sin(2 * np.pi * f * k * t + .06 * k * np.sin(2 * np.pi * 5 * t) * np.clip(t - .3, 0, 1)) * a ** (1 + k * .35) * np.exp(-((k - 1) / (5 * forte)) ** 2 * .7) / k ** .45
    return y * env(len(t), .02, .5, .75, .1)
def baixo(f, dur, corte=700): return (soma(f, dur, 1, corte) + .6 * np.sin(2 * np.pi * f * T(dur))) * env(int(dur * SR), .005, .3, .6, .04)
def contrabaixo(f, dur=.6):
    t = T(dur); return (np.sin(2 * np.pi * f * t) + .5 * np.sin(4 * np.pi * f * t) * np.exp(-t * 6) + .2 * np.sin(6 * np.pi * f * t) * np.exp(-t * 12)) * np.exp(-t * 3.2) * env(len(t), .006, r=.06)
def quadrada(f, dur, larg=.5, vib=0.):
    t = T(dur); p = f * t + vib * np.sin(2 * np.pi * 6 * t) * np.clip(t * 4 - .6, 0, 1)
    return np.where(p % 1 < larg, 1., -1.) * env(len(t), .002, .25, .55, .02)
def triangulo(f, dur):
    t = T(dur); return np.round((4 * np.abs((f * t) % 1 - .5) - 1) * 7) / 7 * env(len(t), .002, r=.01)
def chiado(dur, cai, lo=0, hi=20000):
    t = T(dur); x = rnd.standard_normal(len(t)); F = np.fft.rfft(x); f = np.fft.rfftfreq(len(t), 1 / SR)
    F *= (f > lo) / (1 + (f / hi) ** 4); y = np.fft.irfft(F, len(t)); return y / (y.std() + 1e-9) * .3 * np.exp(-t * cai) * env(len(t), .001, r=.01)
def bumbo(dur=.35, de=130, para=45): t = T(dur); return np.sin(2 * np.pi * (para * t + (de - para) / 28 * (1 - np.exp(-t * 28)))) * np.exp(-t * 9) * env(len(t), .002, r=.03)
def caixa(dur=.25, tom=185): t = T(dur); return chiado(dur, 14, 900, 9000) + .5 * np.sin(2 * np.pi * tom * t) * np.exp(-t * 22)
def palma(): return sum(np.pad(chiado(.2, 24, 900, 5000), (int(k * .011 * SR), int((3 - k) * .011 * SR))) for k in range(3)) * .6
def timpano(f, dur=1.6): t = T(dur); return (np.sin(2 * np.pi * f * t) + .5 * np.sin(2 * np.pi * f * 1.5 * t) * np.exp(-t * 3)) * np.exp(-t * 3) * env(len(t), .003, r=.2)

def melodia(F, inicio, notas, som, ganho, pan=0., eco=.3, solta=1.):
    """notas: 'E5:1.5 -:.5 G5:1' em tempos."""
    t = inicio
    for x in notas.split():
        n, d = x.split(':'); d = float(d)
        if n != '-': F.toca(t, som(hz(n), d * F.b * solta), ganho, pan, eco)
        t += d
    return t
def acordes(s): return [x.split(',') for x in s.split()]

def cinema():
    F = Faixa(92, 96)  # valsa lenta, 32 compassos
    ac = acordes('D3,F3,A3,C4 G2,F3,Bb3,D4 C3,E3,Bb3,D4 F2,A3,C4,E4 Bb2,D3,F3,A3 E3,G3,Bb3,D4 A2,E3,G3,C#4 D3,F3,A3,D4') * 2
    for i, a in enumerate(ac):
        for v in (0, 1):
            c = i * 6 + v * 3
            F.toca(c, contrabaixo(hz(a[0]), 1.1), .30, 0, .2)
            for k in (1, 2):
                for j, n in enumerate(a[1:]): F.toca(c + k, piano(hz(n), .8, .8), .06, -.3 + j * .2, .4)
        for j, n in enumerate(a[1:]): F.toca(i * 6, cordas(hz(n), 6.4 * F.b, 1500), .055, (j - 1) * .5, .5)
    m1 = 'A4:2 D5:1 F5:3 G5:2 F5:1 D5:3 E5:2 D5:1 C5:3 A4:2 C5:1 E5:3 D5:2 C5:1 A4:3 G4:2 Bb4:1 D5:3 C#5:2 E5:1 G5:3 F5:3 D5:3'
    m2 = 'F5:2 E5:1 D5:3 Bb4:2 D5:1 G5:3 E5:2 G5:1 Bb5:3 A5:3 C5:3 D5:2 F5:1 A5:3 G5:2 E5:1 D5:3 E5:2 C#5:1 A4:3 D5:6'
    melodia(F, 0, m1, lambda f, d: sino(f, max(d, 1.6), 3, .9), .13, .25, .7)
    melodia(F, 48, m2, lambda f, d: cordas(f, d + .2, 3000), .11, -.1, .6)
    for i in range(0, 96, 24): F.toca(i, timpano(hz('D2')), .16, 0, .5)
    return F, F.seco + F.sala(2.6) * 1.2

def jornal():
    F = Faixa(126, 64)
    ac = acordes('C3,E3,G3,Bb3 A2,G3,C#4,E4 D3,F#3,A3,C4 G2,F3,B3,D4 C3,E3,G3,C4 E3,G#3,B3,D4 F3,A3,C4,D4 G2,F3,A3,B3') * 2
    for i, a in enumerate(ac):
        for k in range(2):
            c = i * 4 + k * 2; q = hz(a[0]) if k == 0 else hz(a[0]) * 2 ** (7 / 12) / 2
            F.toca(c, piano(q, .5, 1.1), .20, -.35, .15); F.toca(c, contrabaixo(q, .45), .2, -.2, .1)
            for n in a[1:]: F.toca(c + 1, piano(hz(n), .32, 1.1), .10, -.1, .2)
    s = 'E5:.66 G5:.34 C6:.66 A5:.34 G5:.66 E5:.34 D#5:.66 E5:.34 C#5:.66 E5:.34 G5:.66 A5:.34 G5:1 -:1 ' \
        'F#5:.66 A5:.34 D6:.66 C6:.34 A5:.66 F#5:.34 D5:1 B4:.66 D5:.34 F5:.66 A5:.34 G5:1 -:1 ' \
        'E5:.66 G5:.34 C6:1 G5:.66 E5:.34 C5:1 G#5:.66 B5:.34 E6:.66 D6:.34 B5:1 G#5:1 A5:.66 C6:.34 F6:1 D6:.66 C6:.34 A5:1 B5:.66 G5:.34 F5:.66 D5:.34 G5:1 -:1'
    fim = melodia(F, 0, s, lambda f, d: piano(f, max(.3, d * 1.1), 1.2), .17, .3, .25)
    melodia(F, 32, s.replace('C6:1', 'E6:1', 1), lambda f, d: soma(f, d * .9, 1.0, 2400, impar=True, vib=.1) * env(int(d * .9 * SR), .02, r=.04), .12, .3, .3)
    for b in range(64):
        F.toca(b, chiado(.12, 30, 3000, 9000), .07 if b % 2 else .03, .4, .1)
        if b % 2: F.toca(b + .66, chiado(.05, 60, 4000, 9000), .04, .4, .1)
        # máquina de escrever, só na primeira metade de cada volta
        if b % 16 < 8:
            for k in (0, .25, .5, .75):
                if rnd.random() < .55: F.toca(b + k, chiado(.03, 160, 1500, 5000), .10, rnd.uniform(-.6, .6), .1)
        if b % 16 == 8: F.toca(b, sino(hz('C7'), .9, 2, .4), .05, -.6, .3)
    return F, F.filtro(F.seco + F.sala(.7) * .6, lambda f: f ** 2 / (f ** 2 + 90 ** 2) / (1 + (f / 7500) ** 4))

def cosmos():
    F = Faixa(60, 64)
    ac = acordes('D2,A2,F#3,C#4,E4 B1,F#2,D3,A3,C#4 G2,D3,B3,F#4,A4 E2,B2,G3,D4,F#4') * 2
    for i, a in enumerate(ac):
        for j, n in enumerate(a): F.toca(i * 8 - .5, almofada(hz(n), 10, 900 + 500 * (i % 4 == 2)), .11 / (1 + .25 * j), (j - 2) * .4, .6)
    m = 'F#5:3 E5:1 A5:4 C#6:3 B5:1 F#5:4 D6:4 A5:2 B5:2 G5:3 F#5:1 D5:4'
    for v in (0, 32): melodia(F, v, m, lambda f, d: sino(f, 4.5, 2, .7), .10, .3 if v else -.3, 1.)
    for i in range(64):
        n = ac[i // 8 % 8][2 + i * 2 % 3]
        F.toca(i + .5, sino(hz(n) * 4, 2., 5, .5), .022, np.sin(i * 2.1), 1.)
    t = np.arange(F.n) / F.n
    vento = F.filtro(rnd.standard_normal((2, F.n)), lambda f: np.exp(-((f - 420) / 260) ** 2)) * (.5 + .5 * np.sin(2 * np.pi * 3 * t))
    return F, F.seco + F.sala(5.5, 5000) * 1.7 + F.repete(.75, .45) * .25 + vento * .06

def oitenta():
    F = Faixa(98, 64)
    ac = acordes('A2,A3,C4,E4 F2,A3,C4,F4 C3,G3,C4,E4 G2,G3,B3,D4') * 4
    for i, a in enumerate(ac):
        for k in range(8):
            f = hz(a[0]) / (1 if k % 4 == 3 else 2); F.toca(i * 4 + k / 2, baixo(f * (2 if a[0][-1] == '2' else 1), .27, 620 + 160 * (k % 2)), .17, 0, .05)
        for j, n in enumerate(a[1:]): F.toca(i * 4, soma(hz(n), 4.2 * F.b, 1, 1900 + 500 * (i // 4 % 2), desaf=(-14, 0, 13)) * env(int(4.2 * F.b * SR), .12, r=.5), .055, (j - 1) * .7, .5)
        if i >= 4:
            for k in range(16):
                n = a[1 + (0, 1, 2, 1, 2, 0, 1, 2)[k % 8]]; F.toca(i * 4 + k / 4, soma(hz(n) * 2, .17, 1, 3200) * env(int(.17 * SR), .003, .12, .2, .03), .05, .5 if k % 2 else -.5, .5)
    m = 'E5:1.5 D5:.5 C5:1 A4:1 C5:3 A4:1 G4:1.5 C5:.5 E5:1 G5:1 D5:4 E5:1.5 G5:.5 A5:2 F5:1.5 E5:.5 C5:2 E5:1.5 D5:.5 C5:1 E5:1 D5:2 B4:2'
    melodia(F, 32, m, lambda f, d: soma(f, d, 1, 2800, vib=.14, desaf=(-6, 6)) * env(int(d * SR), .03, r=.08), .10, 0, .7)
    for b in range(64):
        if b >= 8: F.toca(b, bumbo(.32, 150), .34 if b % 2 == 0 else .0, 0, .03)
        if b >= 8 and b % 2: F.toca(b, caixa(.3, 175), .30, 0, .9)
        for k in (0, .5): F.toca(b + k, chiado(.06, 60, 6000), .045 if k else .025, .3, .05)
    return F, F.seco + F.sala(1.3) * 1.1 + F.repete(.75, .38) * .35

def tv():
    F = Faixa(112, 64)
    ac = acordes('F3,A3,C4,E4 D3,F3,A3,C4 G2,F3,Bb3,D4 C3,E3,Bb3,D4 A2,G3,C4,E4 D3,F#3,C4,E4 G2,F3,Bb3,D4 C3,Bb3,D4,E4') * 2
    for i, a in enumerate(ac):
        r = hz(a[0]); prox = hz(ac[(i + 1) % 16][0])
        for k, f in enumerate((r, r * 2 ** (4 / 12 if i % 8 in (0, 5) else 3 / 12), r * 2 ** (7 / 12), prox * 2 ** (1 / 12))): F.toca(i * 4 + k, contrabaixo(f / (2 if f > 170 else 1), .5), .30, -.1, .1)
        for t in ((1, 2.66) if i % 2 else (.66, 2)):
            for j, n in enumerate(a[1:]): F.toca(i * 4 + t, soma(hz(n), .28, 1.6, 1500) * env(int(.28 * SR), .004, .2, .3, .05), .075, .35, .3)
    m = 'C5:.66 D5:.34 F5:1 A5:1 G5:.66 F5:.34 D5:2 -:1 C5:1 Bb4:.66 D5:.34 F5:1 A5:1 F5:.66 D5:.34 E5:3 -:1 ' \
        'G5:.66 A5:.34 C6:1 A5:1 G5:1 F#5:.66 E5:.34 D5:1 A4:1 C5:1 Bb4:.66 C5:.34 D5:.66 F5:.34 A5:1 G5:1 F5:2 -:2'
    for v in (0, 32): melodia(F, v, m, lambda f, d: vibrafone(f, max(d, .9)), .16, .1, .4)
    for b in range(64):
        F.toca(b, chiado(.25, 9, 2500, 8000), .035, .3, .2)
        if b % 2: F.toca(b, chiado(.08, 40, 5000), .05, .3, .1); F.toca(b + .66, chiado(.08, 40, 5000), .03, .3, .1)
    est = F.filtro(rnd.standard_normal((1, F.n)), lambda f: (f > 900) * (f < 5000)) * .006
    for _ in range(90): F.toca(rnd.uniform(0, 64), chiado(.01, 500, 800, 6000), rnd.uniform(.02, .08), 0, 0)
    y = F.seco + F.sala(.8) * .7
    mono = y.mean(0, keepdims=True) + est
    return F, np.repeat(F.filtro(np.tanh(mono * 1.6) / 1.4, lambda f: f ** 3 / (f ** 3 + 190 ** 3) / (1 + (f / 4600) ** 6)), 2, 0)

def herois():
    F = Faixa(116, 64)
    ac = acordes('D3,F#3,A3,D4 C3,G3,C4,E4 G2,G3,B3,D4 A2,A3,C#4,E4 B2,F#3,B3,D4 G2,G3,B3,D4 E3,G3,B3,E4 A2,A3,D4,E4') * 2
    for i, a in enumerate(ac):
        for j, n in enumerate(a[1:]): F.toca(i * 4, cordas(hz(n), 4.2 * F.b, 2400), .06, (j - 1) * .7, .5)
        for k in range(8):
            F.toca(i * 4 + k / 2, soma(hz(a[0]) if k % 4 != 3 else hz(a[0]) * 1.5, .2, 1, 900) * env(int(.2 * SR), .008, .12, .3, .04), .13, -.4, .2)
        F.toca(i * 4, timpano(hz(a[0]) / (2 if hz(a[0]) > 120 else 1), 1.2), .24, 0, .4)
        if i % 4 == 3:
            for k in range(6): F.toca(i * 4 + 2 + k / 3, timpano(hz('A2') / 1, .5), .07 + .025 * k, 0, .4)
    m1 = 'D4:.75 D4:.25 A4:2 F#4:1 G4:1.5 E4:.5 C5:2 B4:.75 A4:.25 G4:1 D5:2 C#5:2 A4:2 D5:.75 D5:.25 F#5:2 E5:1 D5:1.5 B4:.5 G4:2 G4:1 B4:1 E5:2 D5:1 C#5:3'
    m2 = 'A4:.75 A4:.25 D5:2 F#5:1 E5:1.5 C5:.5 G5:2 F#5:.75 E5:.25 D5:1 B4:2 E5:2 C#5:2 F#5:1.5 E5:.5 D5:2 B4:1 D5:1 G5:2 E5:1 G5:1 B5:2 A5:4'
    for v, m in ((0, m1), (32, m2)):
        melodia(F, v, m, lambda f, d: metal(f, d + .05), .10, .15, .6)
        melodia(F, v, m, lambda f, d: metal(f / 2, d + .05, .7), .07, -.25, .6)
    for b in range(64):
        for k, g in ((0, .10), (.5, .04), (.75, .05)):
            F.toca(b + k, caixa(.14, 210), g * (1.5 if b % 4 == 3 else 1), .1, .5)
        if b % 16 == 0: F.toca(b, chiado(2.2, 2.2, 2500, 12000), .13, .2, .6)
    return F, F.seco + F.sala(2.2) * 1.2

def futuro():
    F = Faixa(108, 64)
    ac = acordes('E2,G4,B4,D5,F#5 C2,G4,B4,E5,F#5 A1,G4,C5,E5,B5 D2,F#4,A4,E5,B5') * 4
    ritmo = (0, .75, 1.5, 2.25, 2.75, 3.5)
    for i, a in enumerate(ac):
        F.toca(i * 4, baixo(hz(a[0]) * 2, 1.4, 260), .22, 0, .05); F.toca(i * 4 + 2.5, baixo(hz(a[0]) * 2, .5, 320), .16, 0, .05)
        for k, r in enumerate(ritmo):
            n = a[1 + (k * 3 + i) % 4]; F.toca(i * 4 + r, sino(hz(n), .9, 7, .5 + .25 * (k % 3)), .10, (-1) ** k * .6, .8)
        for j, n in enumerate(a[1:]): F.toca(i * 4 - .3, almofada(hz(n) / 2, 4.8 * F.b, 1500), .045, (j - 1.5) * .6, .5)
        if i >= 8:
            for k in range(16):
                if (k * 5 + i) % 7 < 4: F.toca(i * 4 + k / 4, soma(hz(a[1 + k % 4]) * 2, .09, 1.4, 5000) * env(int(.09 * SR), .002, .05, .1, .02), .035, np.sin(k * 1.7), .6)
    for b in range(64):
        if b % 4 in (0, ) or (b % 8 == 6): F.toca(b, bumbo(.3, 110, 48), .30, 0, .03)
        if b % 4 == 2: F.toca(b, chiado(.12, 32, 1800, 9000), .16, 0, .6)
        for k in range(4):
            if rnd.random() < .6: F.toca(b + k / 4, chiado(.025, 150, 7000), .05, rnd.uniform(-.8, .8), .2)
    return F, F.seco + F.sala(2.8, 7000) + F.repete(.75, .5, 5) * .3

def bits():
    F = Faixa(144, 96)
    ac = acordes('C3,E4,G4,C5 G2,D4,G4,B4 A2,C4,E4,A4 F2,C4,F4,A4 C3,E4,G4,C5 E3,E4,G#4,B4 F3,C4,F4,A4 G2,D4,F4,B4') * 3
    for i, a in enumerate(ac):
        for k in range(8): F.toca(i * 4 + k / 2, triangulo(hz(a[0]) * (2 if k % 2 else 1), .19), .20, 0, .05)
        for k in range(16): F.toca(i * 4 + k / 4, quadrada(hz(a[1 + k % 3]), .09, .25), .028, -.5, .3)
    A = 'G5:.5 E5:.5 C5:.5 E5:.5 G5:1 C6:1 B5:.5 G5:.5 D5:1 G5:2 A5:.5 C6:.5 A5:.5 E5:.5 C5:1 E5:1 F5:.5 A5:.5 G5:.5 F5:.5 E5:1 D5:1 ' \
        'E5:.5 G5:.5 C6:1 D6:.5 C6:.5 G5:1 B5:1 G#5:.5 B5:.5 E6:2 C6:.5 A5:.5 F5:.5 A5:.5 C6:1 A5:1 B5:.5 A5:.5 G5:.5 F5:.5 D5:1 G5:1'
    B = 'E5:3 G5:1 D5:3 B4:1 C5:2 E5:2 A5:3 F5:1 G5:3 C6:1 B5:2 G#5:2 A5:1.5 G5:.5 F5:1 A5:1 G5:4'
    def lead(l): return lambda f, d: quadrada(f, d * .92, l, .012)
    melodia(F, 0, A, lead(.5), .085, .25, .4); melodia(F, 32, B, lead(.25), .10, .25, .5); melodia(F, 64, A, lead(.5), .085, .25, .4)
    melodia(F, 64, B, lambda f, d: quadrada(f / 2, d * .9, .125), .05, -.3, .3)
    for b in range(96):
        if b % 2 == 0: F.toca(b, bumbo(.13, 200, 60), .28, 0, 0)
        else: F.toca(b, chiado(.12, 26, 800, 7000), .20, 0, .1)
        for k in (0, .5): F.toca(b + k, chiado(.03, 100, 5000), .05, .2, 0)
        if b % 16 == 15: [F.toca(b + k / 4, quadrada(hz(72 + 4 * k), .07, .5), .05, 0, .2) for k in range(4)]
    return F, np.round((F.seco + F.repete(.75, .3, 3) * .35) * 160) / 160

def pop():
    F = Faixa(118, 64)
    ac = acordes('F2,A3,C4,E4 G2,B3,D4,F4 E2,G3,B3,D4 A2,G3,C4,E4 D3,F3,A3,C4 G2,F3,A3,B3 C3,G3,B3,E4 C3,Bb3,C4,E4') * 2
    for i, a in enumerate(ac):
        for t in ((0, .75, 1.5, 2.75, 3.5) if i % 2 == 0 else (0, .75, 1.5, 2.5, 3.25)):
            for j, n in enumerate(a[1:]): F.toca(i * 4 + t, piano(hz(n) * 2, .42, 1.3), .085, (j - 1) * .5, .3)
        r = hz(a[0]) if hz(a[0]) < 130 else hz(a[0]) / 2
        for t, m, d in ((0, 1, .4), (.75, 1, .2), (1.5, 2, .2), (2, 1, .3), (2.75, 1.5, .2), (3.5, 2, .2)): F.toca(i * 4 + t, baixo(r * m, d, 900), .20, 0, .03)
    m = 'C5:.5 E5:.5 G5:.75 E5:.25 -:.5 C5:.5 D5:1 F5:.5 D5:.5 B4:1 -:2 B4:.5 D5:.5 G5:.75 F#5:.25 -:.5 D5:.5 B4:1 C5:.5 E5:.5 A4:1 -:2 ' \
        'F5:.5 E5:.5 D5:.75 A5:.25 -:.5 F5:.5 D5:1 G5:.5 F5:.5 D5:1 B4:2 C5:.5 D5:.5 E5:.75 G5:.25 -:.5 E5:.5 C5:1 Bb4:1 C5:1 E5:2'
    melodia(F, 32, m, lambda f, d: vibrafone(f * 2, .7) + .4 * piano(f, .7, 1.2), .10, .3, .5)
    for b in range(64):
        F.toca(b, bumbo(.26, 160, 50), .36 if b % 32 < 30 else .12, 0, .02)
        if b % 2: F.toca(b, palma(), .34, 0, .5)
        F.toca(b + .5, chiado(.09, 34, 6000), .10, .25, .1)
        for k in (.25, .75): F.toca(b + k, chiado(.03, 90, 8000), .035, -.3, .05)
    return F, F.seco + F.sala(1.0) * .8

TEMAS = dict(cinema=cinema, jornal=jornal, cosmos=cosmos, oitenta=oitenta, tv=tv, herois=herois, futuro=futuro, bits=bits, pop=pop)
if __name__ == '__main__':
    os.makedirs(SAIDA, exist_ok=True)
    for nome in sys.argv[1:] or TEMAS:
        F, y = TEMAS[nome]()
        y -= y.mean(1, keepdims=True)
        y = np.tanh(y / (np.sqrt((y ** 2).mean()) * 9) * 1.3)        # segura os picos
        y *= .085 / np.sqrt((y ** 2).mean()); y /= max(1, abs(y).max() / .92)
        # A costura fica onde o som está mais baixo.
        nivel = np.convolve(np.abs(y).sum(0), np.ones(400), 'same'); y = np.roll(y, -int(np.argmin(nivel[:F.n // 8])), axis=1)
        wav = os.path.join(SAIDA, nome + '.wav')
        with wave.open(wav, 'wb') as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y.T * 32767).astype('<i2').tobytes())
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', wav, '-map_metadata', '-1', '-c:a', 'libvorbis', '-q:a', '3', wav[:-3] + 'ogg'], check=True)
        os.remove(wav)
        print(nome, f'{F.n / SR:.1f}s pico {abs(y).max():.2f} salto {abs(y[:, 0] - y[:, -1]).max():.4f}', os.path.getsize(wav[:-3] + 'ogg') // 1024, 'KB', flush=True)
