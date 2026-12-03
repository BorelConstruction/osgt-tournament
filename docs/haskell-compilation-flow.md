# Haskell compilation data flow

This is a companion to [`execution-flow.md`](execution-flow.md). It assumes the
reader already understands the order of the validation and baseline stages. Its
focus is the Cabal and GHC machinery hidden behind those stages: where package
identifiers come from, how functions transform them into compiler arguments,
and which files those arguments let GHC find.

The concrete values below come from a Windows checkout made before the Linux
port (git tag `windows-validator`). They are examples, not stable protocol
values: rebuilding with another compiler, package version, directory, operating
system, or Cabal plan can change them. On Linux the paths are Linux paths, and
executables such as the baseline runner have no `.exe` suffix.

## Filesystem map

[![Persistent build files and per-submission temporary workspaces](diagrams/compilation-filesystem-map.svg)](diagrams/compilation-filesystem-map.svg)

[Open the full-size filesystem SVG](diagrams/compilation-filesystem-map.svg) |
[Edit the filesystem DOT source](diagrams/compilation-filesystem-map.dot)

Read this from top to bottom. The blue tables are persistent files that already
exist when the command starts. The purple input is the submitter's file, which
is read but never compiled in place. The lower half shows the temporary tree as
a sequence of complete snapshots: `validate` and `baselines` are alternative
paths, not consecutive stages.

Every file row says who creates the file, why the next stage needs it, and what
is likely inside. The main boundary to notice is on the `baselines` path:
`Submission.hs`, `CheckSubmission.hs`, `CheckSubmission.hi`, and
`CheckSubmission.o` are removed before the repository-controlled `Main.hs` is
compiled with access to the private runner package. Only the checked
`Submission.hi` and compiled `Submission.o` cross that boundary. Match
output is captured from the child process; no result or report file is created
inside the temporary tree.

The relevant lifecycle is implemented by
[`validateSubmission`](../validator/SubmissionValidation.hs#L150-L173),
[`classifyCompilation`](../validator/SubmissionValidation.hs#L262-L318), and
[`compileAndRun`](../validator/SubmissionBenchmarks.hs#L184-L261). The generated
wrapper and probe contents are defined in
[`SubmissionValidation.hs`](../validator/SubmissionValidation.hs#L958-L983),
while [`buildRunner`](../validator/SubmissionBenchmarks.hs#L274-L376)
creates `Main.hi`, `Main.o`, and the child executable.

## The five objects to keep separate

| Term | Meaning here | Current example |
| --- | --- | --- |
| Cabal package | The source distribution described by one `.cabal` file. A package can contain several independently built components. | `osgt-tournament-0.1.0.0` |
| Component | One library, named sublibrary, executable, or test target within that package. | Public library, named library `runner-internal`, executable `osgt` |
| Unit ID | GHC's opaque identity for one particular compiled component. It selects an exact registration, not merely a package with a matching name. | `osgt-tournament-0.1.0.0-inplace-runner-internal` |
| Package database | A directory of package-registration records. Each `.conf` maps a unit ID to modules, interfaces, libraries, and dependencies. | `dist-newstyle\packagedb\ghc-9.10.3` |
| Build artifact | A compiler output named by, or reached through, a registration. | `.hi` interface, `.o` object, `.a` library archive |

An **ID** in this code is therefore not a match ID, module name, source path, or
value chosen by a submission. Cabal creates the unit ID when it builds and
registers a component. The validator rediscovers that string, passes it to GHC,
and otherwise treats it as opaque.

**Short answer for `readRunnerInternalUnitId`:** it reads Cabal's address for
the already-built private runner library. Submission compilation does not pass
that address as a direct `-package-id`. After only `Submission.hi` and
`Submission.o` remain, `runnerCompilerArguments` passes it to GHC so the
repository-controlled `Main.hs` can import and link the runner modules. It never
becomes a bot or runtime value.

The current toolchain snapshot is:

```text
checker executable:
  C:\Users\Vadim\Downloads\OSGT Tournament\dist-newstyle\build\
    x86_64-windows\ghc-9.10.3\osgt-tournament-0.1.0.0\x\osgt\build\osgt\osgt.exe

project root:
  C:\Users\Vadim\Downloads\OSGT Tournament

requested compiler:
  C:\Users\Vadim\ghcup\bin\ghc-9.10.3.exe

Cabal-selected compiler:
  C:\Users\Vadim\ghcup\bin\ghc-9.10.3.exe

store package database:
  C:\Users\Vadim\cabal\store\ghc-9.10.3-b42a\package.db

local package database:
  C:\Users\Vadim\Downloads\OSGT Tournament\dist-newstyle\packagedb\ghc-9.10.3

base unit ID:   base-4.20.2.0-39f9
public unit ID: osgt-tournament-0.1.0.0-inplace
runner unit ID: osgt-tournament-0.1.0.0-inplace-runner-internal
```

## 1. Cabal's build world

[![Cabal components, registrations, package databases, and build artifacts](diagrams/haskell-build-world.svg)](diagrams/haskell-build-world.svg)

[Open the full-size build-world SVG](diagrams/haskell-build-world.svg) |
[Edit the build-world DOT source](diagrams/haskell-build-world.dot)

The package declares two relevant library components. The unnamed public
library compiles `api/GameAPI.hs`; the named `runner-internal` library compiles
the modules under `core/`. Cabal gives each compiled component its own unit ID
and registration ([`osgt-tournament.cabal`](../osgt-tournament.cabal#L28-L55)).

The current generated tree can be read as follows:

```text
C:\Users\Vadim\Downloads\OSGT Tournament\
+-- osgt-tournament.cabal
+-- api\GameAPI.hs
+-- core\{Baselines, DevelopmentSuite, Match, ...}.hs
+-- validator\runner\Main.hs
+-- dist-newstyle\
    +-- packagedb\ghc-9.10.3\
    |   +-- osgt-tournament-0.1.0.0-inplace.conf
    |   +-- osgt-tournament-0.1.0.0-inplace-runner-internal.conf
    +-- build\x86_64-windows\ghc-9.10.3\osgt-tournament-0.1.0.0\
        +-- build\
        |   +-- GameAPI.hi
        |   +-- GameAPI.o
        |   +-- libHSosgt-tournament-0.1.0.0-inplace.a
        +-- l\runner-internal\build\runner-internal\
        |   +-- Baselines.hi, DevelopmentSuite.hi, Match.hi, ...
        |   +-- Baselines.o, DevelopmentSuite.o, Match.o, ...
        |   +-- libHSosgt-tournament-0.1.0.0-inplace-runner-internal.a
        +-- x\osgt\build\osgt\osgt.exe
```

The `.conf` files are indexes, not libraries. A registration says, in effect:

```text
unit ID -> exposed modules
        -> import-dirs containing .hi files
        -> library-dirs and hs-libraries naming the .a archive
        -> exact dependency unit IDs
```

During compilation, GHC primarily needs `.hi` files for imported modules. A
`.hi` file describes exported names and types, allowing an importing module to
compile without the dependency's source. An `.o` contains machine code for one
compiled module. Cabal groups a component's object code into a `.a` archive;
the GHC driver selects that archive during linking using the registration's
`library-dirs` and `hs-libraries` fields.

The public registration depends on the private runner unit because `GameAPI`
re-exports types and functions implemented in `core/`
([`GameAPI.hs`](../api/GameAPI.hs#L3-L15)). That dependency lets GHC follow the
public interface's internal references. It does **not** make the private unit an
explicitly exposed package for submitted source.

## 2. Values becoming compiler arguments

[![Toolchain discovery values flowing into submission and runner GHC argument lists](diagrams/toolchain-command-assembly.svg)](diagrams/toolchain-command-assembly.svg)

[Open the full-size command-assembly SVG](diagrams/toolchain-command-assembly.svg) |
[Edit the command-assembly DOT source](diagrams/toolchain-command-assembly.dot)

All external commands receive an executable plus a Haskell `[String]` argument
list through `System.Process.proc`; the code does not construct a shell command
that is parsed a second time
([`runCapturedProcess`](../validator/SubmissionValidation.hs#L707-L773)). The
command lines below are displayed as text only to make those argument lists
readable.

### Discovery, with current strings

`findProjectRoot` starts from the built `osgt.exe`, walks through its ancestor
directories, and accepts the nearest one containing `osgt-tournament.cabal`.
It deliberately does not trust the caller's working directory
([`findProjectRoot`](../validator/SubmissionValidation.hs#L328-L347)).

`findBuildCompiler` derives the required version from the compiler that built
the checker. In this checkout it finds `ghc-9.10.3.exe`. `discoverToolchain`
then effectively invokes:

```text
C:\Users\Vadim\ghcup\bin\cabal.exe
  -v0
  path
  --with-compiler=C:\Users\Vadim\ghcup\bin\ghc-9.10.3.exe
  --output-format=key-value
```

A typical portion of stdout is:

```text
compiler-id: ghc-9.10.3
compiler-path: C:\Users\Vadim\ghcup\bin\ghc-9.10.3.exe
compiler-store-path: C:\Users\Vadim\cabal\store\ghc-9.10.3-b42a
```

`parseKeyValueLines` turns those lines into name/value pairs. It is not choosing
the compiler or inventing a path; it only decodes Cabal's report. The selected
GHC is independently run with `--numeric-version`, and `discoverToolchain`
requires the result to equal `9.10.3`
([`discoverToolchain`](../validator/SubmissionValidation.hs#L349-L433),
[`findBuildCompiler`](../validator/SubmissionValidation.hs#L921-L940)).

Cabal reports the store database, but not this project's local in-place
database. The validator derives local database candidates from the checker
executable's ancestors and the checker-relative project root. `findPublicPackage` picks
the first candidate containing exactly one exposed `GameAPI` registration.
The same database is then given to `findRunnerInternalPackage`; this prevents
mixing the public component from one build with the private component from
another.

### Typical package-registration parsing

For the current runner component, `readRunnerInternalUnitId` receives this path:

```text
C:\Users\Vadim\Downloads\OSGT Tournament\dist-newstyle\packagedb\ghc-9.10.3\
  osgt-tournament-0.1.0.0-inplace-runner-internal.conf
```

The relevant input fields are:

```text
package-name: osgt-tournament
lib-name:     runner-internal
id:           osgt-tournament-0.1.0.0-inplace-runner-internal
```

The smooth-path output is:

```haskell
Just "osgt-tournament-0.1.0.0-inplace-runner-internal"
```

For an unrelated `.conf`, including the public library registration, the output
is `Nothing`. `findRunnerInternalPackage` removes those `Nothing` values and
requires exactly one remaining ID. No match, more than one match, an unreadable
file, or a matching registration without an `id` is an error; no default is
guessed
([`findRunnerInternalPackage`](../validator/SubmissionValidation.hs#L470-L492),
[`readRunnerInternalUnitId`](../validator/SubmissionValidation.hs#L494-L504)).

`readPublicDescription` performs the parallel operation for `GameAPI`. Its
current representative transformation is:

```text
id:      osgt-tournament-0.1.0.0-inplace
depends: base-4.20.2.0-39f9 osgt-tournament-...-runner-internal

-> PackageDescription
     { packageUnitId = "osgt-tournament-0.1.0.0-inplace"
     , packageBaseUnitId = "base-4.20.2.0-39f9"
     }
```

Only the one dependency beginning with `base-` is selected for
`packageBaseUnitId`. `parseCabalFields` merely joins continued `.conf` lines
before these higher-level functions inspect their fields
([`readPublicDescription`](../validator/SubmissionValidation.hs#L506-L535),
[`parseCabalFields`](../validator/SubmissionValidation.hs#L537-L577)).

Together these values become:

```haskell
Toolchain
  { toolchainCompiler = "C:\\Users\\Vadim\\ghcup\\bin\\ghc-9.10.3.exe"
  , toolchainStorePackageDb = "C:\\Users\\Vadim\\cabal\\store\\ghc-9.10.3-b42a\\package.db"
  , toolchainLocalPackageDb = "C:\\Users\\Vadim\\Downloads\\OSGT Tournament\\dist-newstyle\\packagedb\\ghc-9.10.3"
  , toolchainApiUnitId = "osgt-tournament-0.1.0.0-inplace"
  , toolchainRunnerUnitId = "osgt-tournament-0.1.0.0-inplace-runner-internal"
  , toolchainBaseUnitId = "base-4.20.2.0-39f9"
  }
```

### Why the runner ID is needed

The runner ID is stored during shared preflight, so both commands discover it.
Only the `baselines` path later consumes it.

`runCompiler` deliberately pattern-matches a `Toolchain` **without**
`toolchainRunnerUnitId`. Both its `TypecheckOnly` and `ObjectCode` calls expose
only these exact units:

```text
-package-id base-4.20.2.0-39f9
-package-id osgt-tournament-0.1.0.0-inplace
```

By contrast, `runnerCompilerArguments` adds:

```text
-package-id osgt-tournament-0.1.0.0-inplace-runner-internal
```

That extra argument has two consumers:

1. While compiling the repository-controlled `Main.hs`, GHC resolves imports
   such as `Baselines`, `DevelopmentSuite`, and `Match` through the selected
   registration's `exposed-modules` and `import-dirs`, then reads their `.hi`
   files.
2. While linking, the GHC driver uses the same registration's `library-dirs`,
   `hs-libraries`, and `depends` fields to select the runner archive and its
   dependencies.

Thus the chain of suppliers and consumers is:

```text
Cabal build writes id field
  -> readRunnerInternalUnitId reads it
  -> findRunnerInternalPackage requires one match
  -> discoverToolchain stores it in Toolchain
  -> runnerCompilerArguments emits -package-id <that exact value>
  -> GHC consumes it during runner compile and link
```

`runCompiler` does not expose the runner package directly, so submission source
cannot import its modules. GHC may still load it as a dependency of `GameAPI`.
Neither the submission nor the finished executable receives the ID as a value.

## 3. Files through the two command paths

[![Validation and baseline temporary directories changing across compiler stages](diagrams/submission-workspace-timeline.svg)](diagrams/submission-workspace-timeline.svg)

[Open the full-size workspace-timeline SVG](diagrams/submission-workspace-timeline.svg) |
[Edit the workspace-timeline DOT source](diagrams/submission-workspace-timeline.dot)

Temporary directories currently live below
`C:\Users\Vadim\AppData\Local\Temp`. Their random suffixes vary. The important
property is the contents at each transition, not the exact directory name.

### `validate`

`validateSubmission` creates an `osgt-submission-*` directory containing copied
`Submission.hs` and generated `CheckSubmission.hs`. `runCompiler TypecheckOnly`
uses `--make` so GHC follows the wrapper's import of `Submission`, but appends:

```text
-fno-code -fno-write-interface
```

GHC parses, renames, typechecks, and applies the Safe Haskell/package rules, but
writes no `.o` or `.hi`. The temporary directory is then deleted
([`validateSubmission`](../validator/SubmissionValidation.hs#L150-L173),
[`compilerModeArguments`](../validator/SubmissionValidation.hs#L650-L657)).

### `baselines`

`compileAndRun` starts with the same two source files, but
`runCompiler ObjectCode` appends:

```text
-fobject-code -no-link
```

That single `--make` invocation both checks the source and produces:

```text
Submission.hi       interface later read while compiling Main.hs
Submission.o        machine code later consumed by the linker
CheckSubmission.hi  disposable wrapper interface
CheckSubmission.o   disposable wrapper object
```

After `requireObjectFile` confirms the two submission artifacts, the program
deletes both copied source files and both wrapper artifacts. It then copies the
repository-controlled `validator\runner\Main.hs` into the temporary
directory. Only at this point is the private runner unit added to GHC's package
arguments
([`compileAndRun`](../validator/SubmissionBenchmarks.hs#L198-L255)).

`buildRunner` performs two separate GHC invocations:

```text
runner compile inputs:
  Main.hs + Submission.hi + registered package .hi files
output:
  Main.hi + Main.o

link inputs:
  Main.o + Submission.o + registered package archives
output:
  osgt-baseline-runner.exe
```

The finished child process receives only a typical runtime argument list such
as `["cooperate", "1"]`: the baseline name and public match ID. It receives no
unit ID, package database path, GHC argument, or source path
([`buildRunner`](../validator/SubmissionBenchmarks.hs#L274-L376),
[`runnerArguments`](../validator/SubmissionBenchmarks.hs#L490-L494)).

The `tournament` command (design specification, Section 31) follows the same
two-stage pattern for many submissions at once. It compiles each one with
`ObjectCodeForUnit`, which adds `-this-unit-id osgt-submission-sK`. It then
registers those units in a scratch package database, so a generated `Main.hs`
can import every `Submission` module by package name and link all of their
objects.

If the submission compile exits nonzero, `classifyCompilation` creates a
`trusted-probe` subdirectory, writes the same wrapper plus a known-good
always-cooperate `Submission.hs`, and repeats the **same compiler mode**. Probe
success attributes the first failure to submitted source; probe failure means
the toolchain itself is broken. A primary timeout does not run the probe
([`classifyCompilation`](../validator/SubmissionValidation.hs#L262-L318)).

## Function ledger

The ledger includes functions whose behavior expresses or enforces the
Haskell/Cabal compilation model. Byte decoding, whitespace trimming, pipe
draining, and similar mechanics are kept under their owning stage rather than
drawn as separate compilation concepts.

### Toolchain discovery and registration

| Function | Typical input -> output | Why the compilation workflow needs it / next consumer |
| --- | --- | --- |
| [`prepareSubmission`](../validator/SubmissionValidation.hs#L175-L222) | Submission path -> failure or `PreparedSubmission` containing bytes, project root, and `Toolchain` | Makes validation and baseline compilation use the same source checks and exact toolchain. The tournament calls its two halves, `checkSubmissionSource` and `discoverBuildToolchain`, separately, so it discovers the toolchain only once. |
| [`findProjectRoot`](../validator/SubmissionValidation.hs#L328-L347) | Running `...\osgt.exe` -> `C:\Users\Vadim\Downloads\OSGT Tournament` | Anchors project metadata and runner source to the checker build, not the caller's directory. |
| [`checkerCompilerVersion`, `findBuildCompiler`](../validator/SubmissionValidation.hs#L921-L940) | Checker built by GHC 9.10.3 -> `...\ghc-9.10.3.exe` | Requests a compiler compatible with the checker's package databases. |
| [`discoverToolchain`](../validator/SubmissionValidation.hs#L349-L433) | Checker-relative project root -> populated `Toolchain` | Coordinates Cabal discovery, version verification, and exact package selection. |
| [`sanitizedEnvironment`](../validator/SubmissionValidation.hs#L901-L910) | Parent environment -> environment without `GHC_ENVIRONMENT`, `GHC_PACKAGE_PATH`, or `GHCRTS` | Prevents ambient settings from changing package lookup or compiler behavior. |
| [`runCapturedProcess`](../validator/SubmissionValidation.hs#L707-L773) | Timeout, working directory, executable, `[String]` -> `ProcessResult` | Runs Cabal/GHC without shell parsing, captures bounded output, and enforces the stage timeout by killing the command's process group. |
| [`requireSuccessfulEnvironmentCommand`](../validator/SubmissionValidation.hs#L840-L860) | Cabal/GHC version-check `ProcessResult` -> stdout bytes or exception | Toolchain setup cannot continue from partial or failed discovery output. |
| [`parseKeyValueLines`](../validator/SubmissionValidation.hs#L547-L555) | `"compiler-id: ghc-9.10.3"` -> `("compiler-id", "ghc-9.10.3")` | Decodes `cabal path`; it does not interpret package registrations. |
| [`findPublicPackage`, `readPublicDescriptions`](../validator/SubmissionValidation.hs#L435-L468) | Candidate local databases -> one `(database, PackageDescription)` | Chooses the database containing the exact public API build. |
| [`readPublicDescription`](../validator/SubmissionValidation.hs#L506-L535) | Public `.conf` -> API and base unit IDs | Supplies the exact units that submitted compilation may expose. |
| [`parseCabalFields`, `requireConfigurationField`](../validator/SubmissionValidation.hs#L537-L577) | Continued `.conf` text -> field/value pairs; required name -> nonempty value | Mechanical registration parsing used by both component readers. |
| [`findRunnerInternalPackage`](../validator/SubmissionValidation.hs#L470-L492) | Selected local database -> exactly one runner unit ID | Keeps public and private units from the same Cabal build. |
| [`readRunnerInternalUnitId`](../validator/SubmissionValidation.hs#L494-L504) | One `.conf` path -> `Nothing` or `Just currentRunnerId` | Recognizes the named private component; its output later enters runner arguments only. |

### Submission compilation

| Function/value | Typical input -> output | Compilation meaning / next consumer |
| --- | --- | --- |
| [`submissionWrapperSource`](../validator/SubmissionValidation.hs#L958-L970) | Constant text -> generated `CheckSubmission.hs` | Forces `Submission.submission` to exist at public type `GameAPI.Bot` without evaluating it. |
| [`validateSubmission`](../validator/SubmissionValidation.hs#L150-L173) | Timeout + submission path -> `ValidationResult` | Runs shared preparation, creates the validation workspace, and selects `TypecheckOnly`; it never links or runs the bot. |
| [`runCompiler`](../validator/SubmissionValidation.hs#L579-L648) | Mode, workspace, `Toolchain`, `CheckSubmission.hs` -> `ProcessResult` | Builds the restricted submission GHC argument list. It intentionally omits `toolchainRunnerUnitId`. |
| [`compilerModeArguments`](../validator/SubmissionValidation.hs#L650-L657) | `TypecheckOnly` -> no code/interfaces; `ObjectCode` -> objects/interfaces but no link; `ObjectCodeForUnit` -> the same as a named package unit | Selects how far the same restricted `--make` compilation proceeds. |
| [`ghcInternalPackageArguments`](../validator/SubmissionValidation.hs#L694-L705) | Current GHC 9.10.3 -> trust then hide `ghc-internal` | Lets Safe Haskell trust `base`'s implementation dependency without making `GHC.Internal.*` importable. |
| [`classifyCompilation`](../validator/SubmissionValidation.hs#L262-L318) | Submission `ProcessResult` -> `ValidationResult`, possibly after probe | Distinguishes rejected source from a broken compiler/package environment. |
| [`trustedProbeSource`](../validator/SubmissionValidation.hs#L972-L983) | Constant text -> known-good `Submission.hs` | Gives the diagnostic probe a source known to satisfy the public interface. |

### Runner compilation, linking, and handoff

| Function | Typical input -> output | Compilation meaning / next consumer |
| --- | --- | --- |
| [`runBaselines`](../validator/SubmissionBenchmarks.hs#L181-L196) | Submission path -> `BaselineReport` | Shares preflight, then owns the lifetime of one `osgt-baselines-*` directory. |
| [`compileAndRun`](../validator/SubmissionBenchmarks.hs#L198-L261) | `PreparedSubmission` + workspace -> report | Orchestrates object generation, source removal, repository-controlled source copy, runner build, and match handoff. |
| [`requireObjectFile`](../validator/SubmissionBenchmarks.hs#L266-L272) | Expected `Submission.hi`/`.o` path -> `()` or exception | Refuses to cross the trust boundary unless GHC actually produced both required artifacts. |
| [`runnerCompilerArguments`](../validator/SubmissionValidation.hs#L659-L692) | Full `Toolchain` -> package-selection `[String]` | Adds the runner ID to base and public IDs; reused by runner compile and link, including the tournament runner. |
| [`buildRunner`](../validator/SubmissionBenchmarks.hs#L274-L376) | Workspace + `Toolchain` -> executable path or failure report | Compiles the repository-controlled `Main.hs` to `Main.o`, then separately links it with `Submission.o`. |
| [`runnerArguments`](../validator/SubmissionBenchmarks.hs#L490-L494) | `DevelopmentMatch Cooperate 1 (MatchId 1)` -> `["cooperate", "1"]` | Demonstrates the runtime boundary: compile-time unit IDs are gone once the executable exists. |
