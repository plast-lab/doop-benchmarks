#!/usr/bin/env python3
"""
Writes, for every DaCapo benchmark of this repository, a file with the entry
points of its harness driver (for Doop's --entry-points):

  dacapo-2006/<bench>-entry-points.txt              (dacapo.<bench>.<Bench>Harness)
  dacapo-bach/<bench>-entry-points.txt              (org.dacapo.harness.<Bench>)
  dacapo-chopin/<bench>/harness/<bench>-entry-points.txt   (org.dacapo.harness.<Bench>)

The harness creates the driver reflectively, from the class name in the
benchmark's configuration file. With the benchmark's TamiFlex log the analysis
resolves that; without it, these entry points (the driver's constructors and
the instance methods the harness calls on it) keep the benchmark reachable from
the harness. The files are committed; rerun this only after changing a harness.

Needs a JDK (javap). Usage: generate-dacapo-entry-points.py
"""

import os
import re
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))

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


def write(path, bench, cls, jar, entries):
    with open(path, 'w') as f:
        f.write('# Entry points of %s\'s DaCapo harness driver %s (from %s),\n' % (bench, cls, os.path.relpath(jar, ROOT)))
        f.write('# for Doop\'s --entry-points. Written by generate-dacapo-entry-points.py.\n')
        for e in entries:
            f.write(e + '\n')
    print('%-55s %d entry points' % (os.path.relpath(path, ROOT), len(entries)))


def class_in(jar, cls):
    with zipfile.ZipFile(jar) as z:
        return cls.replace('.', '/') + '.class' in z.namelist()


def main():
    status = 0
    suites = [
        ('dacapo-2006', lambda b: 'dacapo.%s.%sHarness' % (b, b.capitalize()),
         lambda b: os.path.join(ROOT, 'dacapo-2006', b + '.jar'),
         lambda b: os.path.join(ROOT, 'dacapo-2006', b + '-entry-points.txt')),
        ('dacapo-bach', lambda b: 'org.dacapo.harness.' + b.capitalize(),
         lambda b: os.path.join(ROOT, 'dacapo-bach', b + '.jar'),
         lambda b: os.path.join(ROOT, 'dacapo-bach', b + '-entry-points.txt')),
        ('dacapo-chopin', None,
         lambda b: os.path.join(ROOT, 'dacapo-chopin', b, 'harness', b + '-harness.jar'),
         lambda b: os.path.join(ROOT, 'dacapo-chopin', b, 'harness', b + '-entry-points.txt')),
    ]
    for suite, cls_of, jar_of, out_of in suites:
        csv = os.path.join(ROOT, suite, 'app-regexes.csv')
        benches = [l.split(',')[0] for l in open(csv).read().splitlines()[1:] if l.strip()]
        for b in benches:
            jar = jar_of(b)
            if cls_of is None:
                # Chopin: the driver named in the benchmark's config.
                with zipfile.ZipFile(jar) as z:
                    cnf = z.read('META-INF/cnf/%s.cnf' % b).decode()
                cls = re.search(r'class\s+([\w.$]+)', cnf).group(1)
            else:
                cls = cls_of(b)
            if not class_in(jar, cls):
                print('ERROR: %s: no driver %s in %s' % (b, cls, jar), file=sys.stderr)
                status = 1
                continue
            write(out_of(b), b, cls, jar, driver_entry_points(jar, cls))
    return status


if __name__ == '__main__':
    sys.exit(main())
