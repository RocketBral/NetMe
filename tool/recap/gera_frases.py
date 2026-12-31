# Junta frases1.txt e frases2.txt em lib/core/recap_lines.dart.
# Cada linha: português|inglês|espanhol. São 20 por situação; a troca é anual.
import re, os
aqui = os.path.dirname(os.path.abspath(__file__))
grupos, atual = {}, None
for nome in ('frases1.txt', 'frases2.txt'):
    for l in open(os.path.join(aqui, nome), encoding='utf-8'):
        l = l.strip()
        if not l: continue
        if l.startswith('# '): atual = grupos.setdefault(l[2:], []); continue
        p = l.split('|')
        assert len(p) == 3, l
        s = [sorted(set(re.findall(r'\{\d\}', x))) for x in p]
        assert s[0] == s[1] == s[2], l
        atual.append(p)
q = lambda s: "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"
out = ["// Gerado por tool/recap/gera_frases.py. Mude os textos em tool/recap/frases*.txt.\n",
       "import 'recap.dart';\n\n",
       "/// Vinte frases por situação: (português, inglês, espanhol).\n",
       "const recapLines = <Moment, List<(String, String, String)>>{\n"]
for g, f in grupos.items():
    assert len(f) == 20 and len({x[0] for x in f}) == 20, (g, len(f))
    out.append(f'  Moment.{g}: [\n')
    out += [f'    ({q(a)}, {q(b)}, {q(c)}),\n' for a, b, c in f]
    out.append('  ],\n')
out.append('};\n')
open(os.path.join(aqui, '..', '..', 'lib', 'core', 'recap_lines.dart'), 'w', encoding='utf-8', newline='\n').writelines(out)
print(len(grupos), 'situações;', sum(map(len, grupos.values())), 'frases')
