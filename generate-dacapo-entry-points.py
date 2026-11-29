#!/usr/bin/env python3
"""
Writes the entry points of a DaCapo benchmark's harness driver, for Doop's
--entry-points: the driver's constructors and the instance methods the harness
calls on it (non-static, non-private).

The harness creates the driver reflectively, from the class name in the
benchmark's configuration. With the benchmark's TamiFlex log the analysis
resolves that; without it, these entry points keep the benchmark reachable from
the harness. capture-dacapo.sh runs this for every benchmark it builds.

Needs a JDK (javap). Usage: generate-dacapo-entry-points.py JAR DRIVER_CLASS OUT BENCH
"""

import os
import re
import subprocess
import sys
import zipfile

PRIMITIVES = {'B': 'byte', 'C': 'char', 'D': 'double', 'F': 'float', 'I': 'int',
              'J': 'long', 'S': 'short', 'Z': 'boolean', 'V': 'void'}


def parse_type(desc, i):
    """Parses one JVM type descriptor at desc[i:]; returns (type name, next index)."""
    dims = 0
    while desc[i] == '[':
        dims += 1
        i += 1
    if desc[i] == 'L':
        j = desc.index(';', i)
        name = desc[i + 1:j].replace('/', '.')
        i = j + 1
    else:
        name = PRIMITIVES[desc[i]]
        i += 1
    return name + '[]' * dims, i


def signature(cls, name, desc):
    """The Doop signature of a method: <Class: ret name(params)>."""
    params, i = [], 1
    while desc[i] != ')':
        t, i = parse_type(desc, i)
        params.append(t)
    ret, _ = parse_type(desc, i + 1)
    return '<%s: %s %s(%s)>' % (cls, ret, name, ','.join(params))


def driver_entry_points(jar, cls):
    """Constructors and non-static, non-private methods declared by cls."""
    out = subprocess.run(['javap', '-p', '-s', '-cp', jar, cls], capture_output=True, text=True, check=True).stdout
    lines = out.splitlines()
    result = []
    for k, line in enumerate(lines):
        if not line.strip().startswith('descriptor:') or k == 0:
            continue
        member = lines[k - 1].strip()
        desc = line.strip()[len('descriptor:'):].strip()
        if '(' not in member or not desc.startswith('('):
            continue                                  # a field
        if re.search(r'\b(private|static)\b', member) or 'bridge' in member or 'synthetic' in member:
            continue
        head = member.split('(')[0].split()
        name = head[-1]
        if name == cls:
            name = '<init>'
        elif '.' in name:
            name = name.split('.')[-1]
        result.append(signature(cls, name, desc))
    return sorted(set(result))


def write(path, bench, cls, entries):
    with open(path, 'w') as f:
        f.write('# Entry points of %s\'s DaCapo harness driver %s,\n' % (bench, cls))
        f.write('# for Doop\'s --entry-points. Written by generate-dacapo-entry-points.py.\n')
        for e in entries:
            f.write(e + '\n')


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    jar, cls, out, bench = sys.argv[1:]
    with zipfile.ZipFile(jar) as z:
        if cls.replace('.', '/') + '.class' not in z.namelist():
            sys.exit('%s: no driver %s in %s' % (bench, cls, jar))
    entries = driver_entry_points(jar, cls)
    if not entries:
        sys.exit('%s: driver %s has no entry points' % (bench, cls))
    write(out, bench, cls, entries)


if __name__ == '__main__':
    main()
