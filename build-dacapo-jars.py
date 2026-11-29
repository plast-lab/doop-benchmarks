#!/usr/bin/env python3
"""
Builds a DaCapo benchmark's jars from a class-loading log of the benchmark's run:

  <bench>.jar       the benchmark's own code: the classes its app-regexes.csv regex
                    matches
  <bench>-deps.jar  the rest: the harness and the libraries

The program is the code the run loads it from: every class of every jar that the
run loaded a class from, and, of the distribution jar itself (the harness, and for
DaCapo 2006 every benchmark merged into one jar), every class of the benchmark's own
code and of the other packages the run loaded a class from. Where a class is in several of these, the version the run
loaded is kept, else the one of the jar the run used first. A multi-release jar
gives its version for the JDK of the run. META-INF/services files are merged.
Classes the JVM generates (reflection accessors, lambdas, proxies) are not files
and are left out.

The jars are reproducible (sorted entries, fixed times): the same log and inputs
give the same bytes. Every class the run loaded from a jar is checked to be in
the output with the bytes it was loaded with, so JaCoCo coverage of the run matches
the jars.

Usage: build-dacapo-jars.py CLASSLOAD_LOG DIST_JAR JDK_FEATURE APP_REGEX OUT_DIR BENCH [VARIABLE]

  CLASSLOAD_LOG  -verbose:class output (Java 8) or -Xlog:class+load (Java 9+)
  DIST_JAR       the DaCapo distribution jar the run used
  JDK_FEATURE    the Java feature version of the run (8, 21): for multi-release jars
  APP_REGEX      Doop's regex: ':'-separated, "pkg.*" a package and its subpackages
  VARIABLE       a file to write the classes another run may load with other bytes:
                 those the run compiled (JSPs) and those it loaded in several versions
"""

import collections
import io
import os
import re
import sys
import zipfile

FIXED_TIME = (1980, 1, 1, 0, 0, 0)


ARCHIVES = ('.jar', '.war', '.ear', '.rar', '.zip')


def find_file(name, roots, cache={}):
    """The first file called name under the roots (for WildFly's vfs:/content/NAME)."""
    if name not in cache:
        cache[name] = None
        for root in roots:
            for d, _, files in os.walk(root):
                if name in files:
                    cache[name] = os.path.join(d, name)
                    break
            if cache[name]:
                break
    return cache[name]


def parse_log(path, roots):
    """[(class name, source)] in load order; source is a jar or directory path, or
    (archive, path inside it): through nested archives (an ear's war) to a jar or a
    directory such as Spring Boot's BOOT-INF/classes or a war's WEB-INF/classes.
    WildFly's vfs:/content/ARCHIVE/... is the deployed ARCHIVE, found under roots.
    Classes from the JDK and generated classes are left out."""
    java8 = re.compile(r'^\[Loaded (\S+) from (.*)\]$')
    java9 = re.compile(r'\[class,load\] (\S+) source: (.*)$')
    loads = []
    for line in open(path, errors='replace'):
        line = line.rstrip('\n')
        m = java8.match(line) or java9.search(line)
        if not m:
            continue
        cls, src = m.group(1), m.group(2).strip()
        if src.startswith('jar:file:'):
            outer, _, inner = src[len('jar:file:'):].partition('!/')
            inner = '/'.join(p.strip('/') for p in inner.split('!/') if p.strip('/!'))
            loads.append((cls, (os.path.normpath(outer), inner) if inner else os.path.normpath(outer)))
        elif src.startswith('vfs:/content/'):
            name, _, inner = src[len('vfs:/content/'):].partition('/')
            archive = find_file(name, roots)
            if archive is None:
                sys.exit('No deployed %s (%s) under %s' % (name, src, roots))
            inner = inner.strip('/')
            loads.append((cls, (archive, inner) if inner else archive))
        elif src.startswith('file:'):
            loads.append((cls, os.path.normpath(src[len('file:'):])))
        # Anything else is the JDK (a path to its jars without "file:", jrt:/,
        # "shared objects file") or generated (__JVM_DefineClass__, a class name).
    return loads


def open_unit(unit):
    """(zip file, prefix of the unit's entries in it). A path inside an archive
    opens each nested archive on the way (a war in an ear, a jar in a war)."""
    if not isinstance(unit, tuple):
        return zipfile.ZipFile(unit), ''
    outer, inner = unit
    z, rest = zipfile.ZipFile(outer), inner.split('/')
    while rest:
        for k in range(1, len(rest) + 1):
            name = '/'.join(rest[:k])
            if name.endswith(ARCHIVES) and name in z.namelist():
                z, rest = zipfile.ZipFile(io.BytesIO(z.read(name))), rest[k:]
                break
        else:
            return z, '/'.join(rest) + '/'
    return z, ''


def unit_entries(unit, jdk):
    """{class entry name: bytes} and {service file: bytes} of a jar or directory,
    with the multi-release versions for the JDK."""
    classes, services, versioned = {}, {}, {}
    if isinstance(unit, str) and os.path.isdir(unit):
        for d, _, files in os.walk(unit):
            for f in files:
                p = os.path.join(d, f)
                n = os.path.relpath(p, unit).replace(os.sep, '/')
                if n.endswith('.class'):
                    classes[n] = open(p, 'rb').read()
        return classes, services
    z, prefix = open_unit(unit)
    names = {}                                  # entry name in the unit -> name in the zip
    for full in z.namelist():
        if full.startswith(prefix) and not full.endswith('/'):
            names[full[len(prefix):]] = full
    for n in names:
        if n.startswith('META-INF/versions/'):
            parts = n.split('/', 3)
            if len(parts) == 4 and parts[2].isdigit() and int(parts[2]) <= jdk and parts[3].endswith('.class'):
                v = int(parts[2])
                if parts[3] not in versioned or versioned[parts[3]][0] < v:
                    versioned[parts[3]] = (v, n)
        elif n.endswith('.class'):
            if not n.endswith('module-info.class'):
                classes[n] = None
        elif n.startswith('META-INF/services/'):
            services[n] = z.read(names[n])
    for n in classes:
        classes[n] = z.read(names[versioned[n][1] if n in versioned else n])
    for n, (_, vn) in versioned.items():
        if n not in classes and not n.endswith('module-info.class'):
            classes[n] = z.read(names[vn])
    return classes, services


def app_matcher(regex):
    parts = regex.split(':')
    prefixes = tuple(p[:-1] for p in parts if p.endswith('.*'))
    exact = {p for p in parts if not p.endswith('.*')}
    return lambda cls: cls.startswith(prefixes) or cls in exact


def write_jar(path, entries):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        manifest = zipfile.ZipInfo('META-INF/MANIFEST.MF', FIXED_TIME)
        manifest.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(manifest, 'Manifest-Version: 1.0\r\n\r\n')
        for n in sorted(entries):
            info = zipfile.ZipInfo(n, FIXED_TIME)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            z.writestr(info, entries[n])


def main():
    if len(sys.argv) not in (7, 8):
        sys.exit(__doc__)
    log, dist, jdk, regex, out, bench = sys.argv[1:7]
    variable_out = sys.argv[7] if len(sys.argv) == 8 else None
    jdk = int(jdk)
    dist = os.path.normpath(os.path.abspath(dist))
    loads = parse_log(log, [os.path.dirname(os.path.abspath(log)), os.path.dirname(dist)])

    units = []                                  # in order of first use
    loaded_from = {}                            # class entry -> unit it was loaded from
    dist_packages = set()
    sources = collections.defaultdict(set)      # class entry -> every unit it was loaded from
    for cls, unit in loads:
        sources[cls.replace('.', '/') + '.class'].add(unit)
        if unit not in units:
            units.append(unit)
        entry = cls.replace('.', '/') + '.class'
        loaded_from.setdefault(entry, unit)
        if unit == dist:
            dist_packages.add(entry.rsplit('/', 1)[0] if '/' in entry else '')

    is_app = app_matcher(regex)
    chosen, origin, services = {}, {}, collections.OrderedDict()
    contents = {}                               # unit -> its class entries
    for unit in units:
        classes, svc = unit_entries(unit, jdk)
        contents[unit] = set(classes)
        for n, data in classes.items():
            if unit == dist and (n.rsplit('/', 1)[0] if '/' in n else '') not in dist_packages \
                    and not is_app(n[:-len('.class')].replace('/', '.')):
                continue
            want = loaded_from.get(n)
            if n not in chosen or (want == unit and origin[n] != unit):
                chosen[n], origin[n] = data, unit
        for n, data in svc.items():
            lines = services.setdefault(n, [])
            for l in data.decode('utf-8', 'replace').splitlines():
                if l.strip() and l not in lines:
                    lines.append(l)

    # Every class the run loaded from a jar is in the output, with its bytes. A class
    # its jar does not have was generated at run time (jython's compiled Python,
    # proxies), with the jar of the code that generated it as its source.
    generated = [n for n, u in loaded_from.items() if n not in contents[u]]
    missing = [n for n, u in loaded_from.items() if n in contents[u] and origin.get(n) != u]
    if missing:
        sys.exit('%s: %d loaded classes not taken from their jar, e.g. %s' % (bench, len(missing), missing[:3]))

    if variable_out:
        run_dir = os.path.dirname(os.path.abspath(log)) + os.sep
        variable = sorted(n[:-len('.class')] for n, us in sources.items()
                          if len(us) > 1 or any(isinstance(u, str) and os.path.isdir(u) and u.startswith(run_dir) for u in us))
        with open(variable_out, 'w') as f:
            f.writelines(v + '\n' for v in variable)

    app, deps = {}, {}
    for n, data in chosen.items():
        (app if is_app(n[:-len('.class')].replace('/', '.')) else deps)[n] = data
    for n, lines in services.items():
        deps[n] = ('\n'.join(lines) + '\n').encode()
    if not app:
        sys.exit('%s: no class matches %s' % (bench, regex))
    write_jar(os.path.join(out, bench + '.jar'), app)
    write_jar(os.path.join(out, bench + '-deps.jar'), deps)
    print('%-10s %6d app classes, %6d other, from %d jars (%d classes loaded from them, %d generated at run time)'
          % (bench, len(app), len(deps) - len(services), len(units), len(loaded_from) - len(generated), len(generated)))


if __name__ == '__main__':
    main()
