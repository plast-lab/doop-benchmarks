# doop-benchmarks

Platforms and benchmarks for [Doop](https://github.com/plast-lab/doop). Point Doop at
this directory with `DOOP_PLATFORMS_LIB=/path/to/doop-benchmarks`.

## After cloning

The repository uses no Git LFS. One step completes the checkout:

    ./Android/fetch-android-platforms.sh   # download the Android platforms (~2 GB)

described below. Files larger than GitHub allows are stored in parts
(`split-large-files.sh`); `./merge-split-files.sh` joins every `FILE.part-NN` into
`FILE` and checks it against `FILE.sha256` (today no file needs it).

## Java platforms: `JREs/`

`JREs/jre1.N/lib/` holds the platform of `--platform java_N` (`rt.jar`, plus `jce.jar`
and `jsse.jar` up to Java 8 and `tools.jar` for Java 7), for N = 1 to 27, and the
variants `jre1.8_mini`, `jre1.8_sound-modulo` and `jre1.8_oracle` (`java_8_mini`,
`java_8_sound-modulo`, `java_8_oracle`).
`java_7_debug` and `java_8_debug` are `jre1.7` and `jre1.8`.

Each `jre1.N/release` records the exact version and where the classes came from
(`JAVA_VERSION`, `IMPLEMENTOR`, `SOURCE`), in the format of a JDK's own `release`
file.

| Java | Version | Debug information |
|---|---|---|
| 1.1 | 1.1.8_16 (last update) | none |
| 1.2-1.6 | 1.2.2_017, 1.3.1_29, 1.4.2_30, 1.5.0_22, 1.6.0_119 (last updates) | line numbers |
| 7 | 1.7.0_95 | line numbers and local variables |
| 8 | 1.8.0_121 | line numbers and local variables |
| 8 (`java_8_oracle`) | Oracle's 1.8.0_202, with its Oracle-only classes (`com.sun.image.codec.jpeg`, ...) | line numbers |
| 9-27 | the last update of each (Azul Zulu; Ubuntu 19.0.2, Oracle 23.0.2) | line numbers and local variables |

Java 7 and 8 are the builds with local variable tables, not the last updates: no
public build of Java 7 or 8 has them (the last updates, 7u352 and 8u514, do not).

`JREs/generate-platform-jar.sh JMODS OUTPUT_JAR [SOURCE]` builds the `rt.jar` of a
Java 9+ JDK from its `jmods` and writes its `release` file.

## Android platforms: `Android/`

`--platform android_N_fulljars`, for N = 23 to 37 (Android 6.0 to 17), is the full
Android framework of API level N: Robolectric's `android-all`, the framework built from
AOSP sources for the JVM (real method bodies and internals, not the SDK's stubs), in
`Android/fulljars/Android/Sdk/platforms/android-N/`:

- `android.jar`: the framework;
- `jdk-classes-not-in-android.jar`: the classes of the Java platform the release was
  built against (Java 7 for API 23, 8 for 24-29, 11 for 30-33, 17 for 34-35, 21 for
  36-37) that `android.jar` does not define. Where both have a class, Android's is the
  one a device runs, so the platform has each class once;
- `release`: the `android-all` version, its Maven Central URL and SHA-1, and the Java
  platform.

The jars are not in the repository: `Android/fetch-android-platforms.sh [N...]`
downloads them from Maven Central, checks them against the SHA-1s it pins, and writes
the rest.

## DaCapo

Three suites, each benchmark built from the suite's distribution as the code DaCapo
runs, with what a run of its default workload does recorded on the Java build of its
Doop platform:

| Suite | Distribution | Benchmarks | Platform |
|---|---|---|---|
| `dacapo-2006` | DaCapo 2006-10-MR2 | antlr bloat chart eclipse fop hsqldb jython luindex lusearch pmd xalan | `java_8` |
| `dacapo-bach` | DaCapo 9.12-MR1 (Bach) | avrora batik eclipse h2 jython luindex lusearch lusearch-fix pmd sunflow tradebeans xalan | `java_8` (batik: `java_8_oracle`) |
| `dacapo-chopin` | DaCapo 23.11-MR2 (Chopin) | avrora batik biojava cassandra eclipse fop graphchi h2 h2o jme jython kafka luindex lusearch pmd spring sunflow tomcat tradebeans tradesoap xalan zxing | `java_21` |

For each benchmark, in the suite's directory:

- `<bench>.jar`: the benchmark's own code, the classes its `app-regexes.csv` regex
  matches; `<bench>-deps.jar`: the harness and the libraries. Together they are the
  code the run loads: every class of every jar the run loaded a class from (of DaCapo
  2006's single jar, the benchmark's own code and the other packages the run loaded
  from), in the version the run loaded.
- `<bench>-tamiflex.log`: the run's reflection, by TamiFlex.
- `<bench>-jacoco-dynamic-reachable-app-libs.txt`: the methods the run executes, by
  JaCoCo, one Doop signature per line; `<bench>-jacoco-dynamic-reachable-app.txt`: those
  of `<bench>.jar`. They measure how much of what runs an analysis reaches.
- `<bench>-entry-points.txt`: the entry points of the benchmark's harness driver.

Each suite's `doop-args.sh` prints the Doop arguments that analyze a benchmark the way
DaCapo runs it:

    ./doop -a context-insensitive $(../doop-benchmarks/dacapo-bach/doop-args.sh avrora)

- **Entry point: the DaCapo harness** (`--main Harness`), as DaCapo runs the benchmark,
  plus **every `main()` of the program** (`--discover-main-methods`).
- **The TamiFlex log.** The harness creates the benchmark's driver (e.g.
  `org.dacapo.harness.Avrora`) reflectively, from the class name in the benchmark's
  configuration; the log resolves that and the program's other reflection.
- **The driver's entry points** (`--entry-points`): its constructors and the methods the
  harness calls on it, so the benchmark is reached from the harness also without the log.
- **The application regex** (`--regex`): the benchmark's own code.

`doop-args.sh BENCHMARK --no-tamiflex` leaves the TamiFlex log out: fewer reflective
calls are resolved, so less of the program is reachable. `PLATFORM=java_N` overrides the
platform.

Bach is 9.12-MR1, DaCapo's rebuild of 9.12 for Java 8 (9.12's eclipse fails on Java 8),
and adds lusearch-fix (lusearch with Lucene's LUCENE-1800 fix, which DaCapo recommends
using in its place). Bach's batik needs Oracle's `com.sun.image.codec.jpeg`: it is
recorded on Oracle's JDK 8 and analyzed on its platform, `java_8_oracle`
(`app-regexes.csv` gives a benchmark's platform where it is not the suite's).
DaCapo 2006's eclipse points `java.home` at a placeholder JRE of its own
(`dummyjre/` in `data/eclipse.zip`), which holds the time-zone data of the JVMs of 2006
but not Java 8's `lib/tzdb.dat`; `capture-dacapo.sh` adds that file, from the JDK that
runs it, to a copy of the distribution (nothing else changes; its run then passes
DaCapo's validation).

The distributions:

| Suite | Distribution | SHA-256 |
|---|---|---|
| 2006 | [`dacapo-2006-10-MR2.jar`](https://sourceforge.net/projects/dacapobench/files/archive/2006-10-MR2/) | `0fde3d8ccabdd9da791612ee2c1adcd7efec524ac154c3c705467cfae294a8bd` |
| Bach | [`dacapo-9.12-MR1-bach.jar`](https://sourceforge.net/projects/dacapobench/files/9.12-bach-MR1/) | `be3db084adcb2867760e1197b3ccf541c3213d918daa19386d8e236648d24be8` |
| Chopin | [`dacapo-23.11-MR2-chopin.zip`](https://download.dacapobench.org/chopin/dacapo-23.11-MR2-chopin.zip) | `70a1fd4ed959f09053bb7ef8b2745a19d6f28dd8a7d0b350362039d89b49eb26` |

### Rebuilding: `capture-dacapo.sh`

`capture-dacapo.sh SUITE [BENCHMARK...]` builds a suite's benchmarks from its
distribution and records them, with three runs of each benchmark's default workload: one
logging class loading (`build-dacapo-jars.py` builds the jars from it, reproducibly), one
under TamiFlex's Play-Out agent, one under JaCoCo, whose data must match the built jars.
Its header lists what it needs: the distribution, the platform's JDK build (Azul's
1.8.0_121 or 21.0.13.1, and Oracle's 1.8.0_202 for batik: the builds in `JREs/`),
TamiFlex (github.com/plast-lab/tamiflex, branch `modern-jdk`) and JaCoCo. A few benchmarks need options, which the script gives:
Chopin's cassandra (`-Djava.security.manager=allow`, 32 threads: with very many, its
output depends on timing and fails validation) and h2o (allowing Java 21), and a longer
watchdog for Chopin under the agents. TamiFlex logs of multithreaded benchmarks vary a
little between runs.

## Test programs

- `doop-tests/`: the programs of Doop's server-analysis tests (sources and built jars;
  Doop's tests read them from `SERVER_ANALYSIS_TESTS_DIR`). `009-native` keeps its
  prebuilt `libhello.so` libraries but not the Android NDK toolchain that built them.
- `android-benchmarks/`: the APKs and heap dump of Doop's Android tests, and scripts
  for preparing and profiling APKs.

## Maintainer scripts

- `split-large-files.sh [FILE...]`: stores files larger than GitHub allows as parts
  (with a checksum and a `.gitignore` entry for the whole file).
- `JREs/generate-platform-jar.sh`: see above.
- `capture-dacapo.sh`, `build-dacapo-jars.py`, `generate-dacapo-entry-points.py`,
  `jacoco_to_soot.py`: see "Rebuilding" above.
