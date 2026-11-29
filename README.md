# doop-benchmarks

Platforms and benchmarks for [Doop](https://github.com/plast-lab/doop). Point Doop at
this directory with `DOOP_PLATFORMS_LIB=/path/to/doop-benchmarks`.

## After cloning

Two steps complete the checkout (the repository uses no Git LFS):

    ./merge-split-files.sh                 # rebuild the files stored in parts
    ./Android/fetch-android-platforms.sh   # download the Android platforms (~2 GB)

`merge-split-files.sh` joins every `FILE.part-NN` into `FILE` and checks it against
`FILE.sha256`. Files larger than GitHub allows are stored this way (today only
`dacapo-bach/dacapo-9.12-bach.jar`, the DaCapo 9.12 distribution, which Doop does not
analyze). `fetch-android-platforms.sh` is described below.

## Java platforms: `JREs/`

`JREs/jre1.N/lib/` holds the platform of `--platform java_N` (`rt.jar`, plus `jce.jar`
and `jsse.jar` up to Java 8 and `tools.jar` for Java 7), for N = 1 to 27, and the
variants `jre1.8_mini` and `jre1.8_sound-modulo` (`java_8_mini`, `java_8_sound-modulo`).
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

Three suites, each with a `doop-args.sh` that prints the Doop arguments analyzing a
benchmark the way DaCapo runs it:

    ./doop -a context-insensitive $(../doop-benchmarks/dacapo-bach/doop-args.sh avrora)

| Suite | Benchmarks | Platform |
|---|---|---|
| `dacapo-2006` | antlr bloat chart eclipse fop hsqldb jython luindex lusearch pmd xalan | `java_7` |
| `dacapo-bach` (9.12) | avrora batik eclipse h2 jython luindex lusearch pmd sunflow tradebeans xalan | `java_8` |
| `dacapo-chopin` (23.11) | the 22 benchmarks of `dacapo-chopin/` | the JDK its TamiFlex log was recorded on (25; 11 for cassandra; 17 for h2o, tradebeans, tradesoap) |

The arguments are the same for every benchmark:

- **Entry point: the DaCapo harness** (`--main Harness`), as DaCapo runs the benchmark
  (and as its TamiFlex log and, for Chopin, its JaCoCo reachability lists were
  recorded), plus **every `main()` of the program** (`--discover-main-methods`).
- **The TamiFlex log.** The harness creates the benchmark's driver (e.g.
  `org.dacapo.harness.Avrora`) reflectively, from the class name in the benchmark's
  config; the log resolves that and the program's other reflection.
- **The driver's entry points** (`--entry-points <bench>-entry-points.txt`): its
  constructors and the methods the harness calls on it, so the benchmark is reached
  from the harness also without the log.
- **The application regex** (`--regex`, from `app-regexes.csv`): the benchmark's own
  code, without the harness and the libraries.

`doop-args.sh BENCHMARK --no-tamiflex` leaves the TamiFlex log out: fewer reflective
calls are resolved, so less of the program is reachable. `PLATFORM=java_N` overrides
the platform; for Bach, `TAMIFLEX_SIZE=small|default|large|huge` picks another log.

Layout:

- `dacapo-2006/`, `dacapo-bach/`: `<bench>.jar` (the benchmark and its harness),
  `<bench>-deps.jar`, `<bench>-tamiflex.log`, `<bench>-entry-points.txt`.
- `dacapo-chopin/<bench>/`: `app/` and `libs/` (jars), `<bench>-tamiflex-*.log`, the
  JaCoCo reachability lists, and `harness/` (the benchmark's driver, built from DaCapo's
  sources, and its entry points); `dacapo-chopin/harness/` holds the common harness and
  its libraries.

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
- `dacapo-chopin/scripts/build-harness.sh DACAPO_CHECKOUT`: rebuilds Chopin's harness
  jars from a [DaCapo](https://github.com/dacapobench/dacapobench) checkout at the
  commit the corpus was captured with (e947cbfc).
- `generate-dacapo-entry-points.py`: rewrites the `<bench>-entry-points.txt` files from
  the harness drivers.
