#!/usr/bin/env python3
"""Convert a JaCoCo XML report into Soot method signatures for covered methods.

Emits one signature per line in Doop's format, e.g.:
    <net.sourceforge.pmd.PMD: void main(java.lang.String[])>
A method counts as covered (dynamically executed) iff its METHOD counter has
covered>=1 (fallback: INSTRUCTION covered>0). The XML is assumed already scoped
to application classes (jacococli report --classfiles <app jars>).

Usage: jacoco_to_soot.py <report.xml> > methods.txt
"""
import sys
import xml.etree.ElementTree as ET

PRIM = {'B': 'byte', 'C': 'char', 'D': 'double', 'F': 'float', 'I': 'int',
        'J': 'long', 'S': 'short', 'Z': 'boolean', 'V': 'void'}


def parse_type(desc, i):
    """Parse one field/return type starting at desc[i]; return (java_type, next_i)."""
    dims = 0
    while desc[i] == '[':
        dims += 1
        i += 1
    c = desc[i]
    if c == 'L':
        end = desc.index(';', i)
        t = desc[i + 1:end].replace('/', '.')
        i = end + 1
    else:
        t = PRIM[c]
        i += 1
    return t + '[]' * dims, i


def parse_params(desc):
    """desc like '(Ljava/lang/String;I)V' -> (['java.lang.String','int'], 'void')."""
    assert desc[0] == '('
    i = 1
    params = []
    while desc[i] != ')':
        t, i = parse_type(desc, i)
        params.append(t)
    ret, _ = parse_type(desc, i + 1)
    return params, ret


def main():
    tree = ET.parse(sys.argv[1])
    root = tree.getroot()
    out = []
    for pkg in root.iter('package'):
        for cls in pkg.iter('class'):
            cname = cls.get('name').replace('/', '.')
            for m in cls.iter('method'):
                covered = False
                for ctr in m.findall('counter'):
                    if ctr.get('type') == 'METHOD' and int(ctr.get('covered')) >= 1:
                        covered = True
                    if ctr.get('type') == 'INSTRUCTION' and int(ctr.get('covered')) > 0:
                        covered = True
                if not covered:
                    continue
                name = m.get('name')
                params, ret = parse_params(m.get('desc'))
                out.append(f"<{cname}: {ret} {name}({','.join(params)})>")
    for sig in sorted(set(out)):
        print(sig)


if __name__ == '__main__':
    main()
