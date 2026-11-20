# Submission execution flow

## Overview

The submitted-file CLI is `osgt`. This document covers its two development
command paths: `validate`, which only checks source and types, and
`baselines`, which compiles and runs the bot in the fixed `development-v6`
suite. The third command, `tournament`, applies the same preflight and
restricted compilation to many strategies; the README and Section 31 of the
design specification describe it. The separate `osgt-example` executable runs the two
repository examples and does not accept a submission path. These entry points
are defined in [`osgt-tournament.cabal`](../osgt-tournament.cabal#L70-L99) and
their `main` functions in
[`validator/Main.hs`](../validator/Main.hs#L43-L148) and
[`app/Main.hs`](../app/Main.hs#L15-L29).

Both submitted-file commands first read the single source file and run the same
preflight. After that they deliberately diverge: `validate` asks GHC only to
typecheck, while `baselines` creates object files, builds a runner executable,
and starts a fresh copy of that executable for every match.

[![Execution flow from the two osgt commands through preflight, compilation, match execution, failures, and final output](diagrams/execution-flow.svg)](diagrams/execution-flow.svg)

[Open the full-size execution-flow SVG](diagrams/execution-flow.svg) |
[Edit the execution-flow DOT source](diagrams/execution-flow.dot)

For the concrete persistent and temporary files behind these stages, see the
[filesystem map](haskell-compilation-flow.md#filesystem-map), its
[full-size SVG](diagrams/compilation-filesystem-map.svg), or its editable
[DOT source](diagrams/compilation-filesystem-map.dot).

The merged preflight node above represents the same function being called from
the two paths, not state shared between two CLI invocations. Invalid arguments
and unexpected orchestration exceptions are caught at the CLI boundary and
rendered as command-appropriate error output
([`validator/Main.hs`](../validator/Main.hs#L51-L91)).

### Shared preflight

`prepareSubmission` requires a `.hs` path, accepts at most 1 MiB
(reading one extra byte to detect oversize input), requires UTF-8, and rejects
the literal sequence `{-#` anywhere in the text. It then locates this project
from the checker executable rather than the caller's directory, selects the
matching GHC, and identifies the exact public API and private runner package
units. Its successful result is a `PreparedSubmission` containing the original
bytes, checker-relative project root, and `Toolchain`; it does
not yet compile or execute the bot. See
[`SubmissionValidation.hs`](../validator/SubmissionValidation.hs#L102-L115),
[`prepareSubmission`](../validator/SubmissionValidation.hs#L175-L260), and the
literal pragma scan in
[`SubmissionPragmas.hs`](../validator/SubmissionPragmas.hs#L7-L33).

## Compilation stages

Every submission compilation performed by `runCompiler` uses a fresh temporary
directory, a sanitized environment, Haskell 2010, Safe Haskell with package
trust, no deferred type errors, and only `base` plus the public `GameAPI`
package. The generated `CheckSubmission.hs` imports the copied `Submission.hs`
and binds `Submission.submission` at type `GameAPI.Bot`. That makes GHC check the
module name, export, and type without evaluating the value
([`submissionWrapperSource`](../validator/SubmissionValidation.hs#L956-L968),
[`runCompiler`](../validator/SubmissionValidation.hs#L579-L655)).

| Stage | `validate` | `baselines` |
| --- | --- | --- |
| Shared source/toolchain preflight | Yes | Yes |
| Submission GHC mode | `TypecheckOnly` | `ObjectCode` |
| Known-good probe | Only after a nonzero submission compile, in the same mode | Only after a nonzero submission compile, in the same mode |
| Compile runner | No | Yes |
| Link executable | No | Yes |
| Execute submitted bot | Never | In up to 80 match children: one final player-A call per match, plus any calls made by nested simulations |

The individual tool and compiler invocations are:

1. **Toolchain verification, both commands.** During preflight,
   `discoverToolchain` runs `cabal path` and then the selected GHC with
   `--numeric-version`. The latter is a compiler executable invocation, but it
   only verifies the version; it reads no submission source and produces no
   build artifact. Package registration files supply the exact unit IDs used by
   later stages
   ([`SubmissionValidation.hs`](../validator/SubmissionValidation.hs#L349-L433)).

2. **Validation typecheck.** `validateSubmission` writes the submitted bytes as
   temporary `Submission.hs`, writes generated `CheckSubmission.hs`, and runs
   GHC `--make CheckSubmission.hs` with `TypecheckOnly`. That mode adds
   `-fno-code -fno-write-interface`, so GHC reads and checks both source files
   and their allowed package interfaces but produces neither `.hi` nor `.o`
   files. Diagnostics feed the final `ValidationResult`; there is no later
   consumer and the temporary directory is removed. This is the end of a
   successful `validate` path
   ([`validateSubmission`](../validator/SubmissionValidation.hs#L150-L173)).

3. **Conditional known-good probe.** If either primary submission compilation
   exits nonzero, `classifyCompilation` creates a separate `trusted-probe`
   directory containing the same wrapper and a generated, known-good
   always-cooperate `Submission.hs`, then invokes `runCompiler` again in the
   same mode. Probe success means the user's source was rejected; probe failure
   or timeout means the compiler/package environment is broken. A timeout in
   the primary compile is reported immediately and does not run the probe. Any
   probe artifacts are disposable and never enter a runner
   ([`classifyCompilation`](../validator/SubmissionValidation.hs#L262-L318),
   [`trustedProbeSource`](../validator/SubmissionValidation.hs#L970-L981)).

4. **Baseline submission object generation.** `compileAndRun` creates temporary
   `Submission.hs` and `CheckSubmission.hs`, then runs GHC `--make` with
   `ObjectCode`, which adds `-fobject-code -no-link`. This single invocation
   performs the same parsing, import, safety, and type checks as validation and
   produces `Submission.hi`, `Submission.o`, `CheckSubmission.hi`, and
   `CheckSubmission.o`. There is no preceding `TypecheckOnly` call. The wrapper
   artifacts only prove the interface and are never linked; `Submission.hi` is
   needed to compile the runner and `Submission.o` is needed by the linker
   ([`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L171-L245)).

5. **Runner object generation.** After confirming the two submission
   artifacts, `compileAndRun` deletes both copied source files and the wrapper's
   `.hi` and `.o`. Only then does it copy the repository-controlled
   `validator/runner/Main.hs` into the temporary directory as `Main.hs`.
   `buildRunner` invokes GHC with `-c Main.hs`, now exposing the private
   `runner-internal` package. GHC reads `Main.hs`, `Submission.hi`, and package
   interfaces and produces `Main.hi` and `Main.o`. Since `Submission.hs` is
   gone, this broader compiler context cannot recompile the untrusted source
   ([`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L205-L302)).

6. **Linking.** A separate GHC invocation reads `Main.o`, `Submission.o`, and
   the installed libraries and writes `osgt-baseline-runner`. A nonzero
   runner-object compile is reported as `link_error` with phase
   `runner_compile`; a nonzero linker exit is `link_error` with phase
   `link`. Either invocation can instead produce `timeout`. None of these
   stages executes the bot
   ([`buildRunner`](../validator/SubmissionBenchmarks.hs#L303-L349)).

7. **Running the executable.** This is not a compiler stage. For each planned
   match, the parent passes a baseline name and match ID to a fresh runner
   process. The runner builds the fixed `MatchConfig`; the first submitted code
   runs inside `runFinalBot` for player A, when `runBot`/`runAt` makes the
   final call.
   Later simulations can invoke it additional times. Thus object generation and
   linking do not test termination or runtime behavior
   ([`runner/Main.hs`](../validator/runner/Main.hs#L41-L75),
   [`Simulation.hs`](../core/Simulation.hs#L70-L114)).

All GHC compilation and link calls on the baseline path have a fixed 30-second
wall timeout; each match process has five seconds. `runCapturedProcess` drains
bounded stdout/stderr concurrently, starts each command in its own process
group, and kills that group when the command exits or times out
([`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L140-L144),
[`SubmissionValidation.hs`](../validator/SubmissionValidation.hs#L707-L838)).
The toolchain setup commands also have 30-second timeouts, but a setup timeout
is an initialization error, not a submission or match `timeout` status. The
runner is linked with a 256 MB heap cap, so each match process's memory is
bounded. These process boundaries provide timeouts, cleanup, and that memory
bound, not a filesystem, network, or CPU security sandbox.

### What a match does

`developmentMatches` is a fixed list of 80 `DevelopmentMatch` values: ten each
against `cooperate`, `defect`, `fair`, `coin_toss`, `epsilon_naive_fair`,
`exploit`, `punish`, and `budget_burner`, with stable match IDs 1 through 80.
The suite fixes the simulation stop probability at `1/5`, limits each final bot
run to a fixed number of simulate calls, and uses public development seeds
([`DevelopmentSuite.hs`](../core/DevelopmentSuite.hs#L23-L98),
[`Baselines.hs`](../core/Baselines.hs#L23-L152)).

Inside the child, `finalRunSetup` derives a stop seed and a bot seed for each
of the positions A and B from the match ID. The child runs the submission as
player A with `runFinalBot`, then the baseline as player B, each with its own
streams and its own count of simulate calls, and scores only their two final
actions. Every call to `simulate` first counts toward its run's limit and then
takes the run's next stop decision: with probability `1/5` it returns
`Nothing`, and otherwise it runs the target bot, which shares the caller's
count, stop decisions, and random stream. Simulated actions do not receive
payoffs
([`Match.hs`](../core/Match.hs#L86-L190),
[`Simulation.hs`](../core/Simulation.hs#L22-L114),
[`Game.hs`](../core/Game.hs#L10-L15)).

The child prints exactly
`OSGT_MATCH_V4 ok actionA actionB payoffA payoffB callsA callsB`, or
`OSGT_MATCH_V4 simulation_limit submission` (or `baseline`) when that run went
over the simulate-call limit, or `OSGT_MATCH_V4 memory_limit submission` (or
`baseline`) when its heap went over the cap; the parent then reports status
`simulation_limit` or `memory_limit`. An uncaught bot error makes the child
exit nonzero, and an exit with GHC's heap-exhaustion code 251 is also reported
as `memory_limit`; nontermination without simulate calls reaches the
five-second timeout;
and extra protocol tokens, truncated output, or malformed stdout fails parsing.
Each case stops the suite without inventing an action or payoff
([`resultLine` and `limitLine`](../validator/runner/Main.hs#L101-L122),
[`runDevelopmentMatches`](../validator/SubmissionBenchmarks.hs#L351-L499)).

## Report construction

The child uses positional A/B values, while the parent owns the schedule
metadata. `normalizeMatch` is the point where those two sources are joined and
renamed to the semantic roles "submission" and "baseline".

[![Report construction data flow from match and failure values through BaselineReport to JSON output](diagrams/report-construction.svg)](diagrams/report-construction.svg)

[Open the full-size report-construction SVG](diagrams/report-construction.svg) |
[Edit the report-construction DOT source](diagrams/report-construction.dot)

The runner's two `runFinalBot` calls each produce a `FinalRunResult` (an
action and a simulate-call count); they have gameplay values but no baseline
name, repetition, or match ID
([`Match.hs`](../core/Match.hs#L146-L152)). `DevelopmentMatch` supplies those
planned identifiers. The parent-side report types are defined together in
[`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L58-L127):

- `ChildMatchResult` is the validated parent-side decoding of the six protocol
  fields.
- `MatchRecord` combines that decoded result with its planned
  `DevelopmentMatch`, adding the schedule identity and participant roles.
- `BaselineSummary` combines completed records for one baseline into match and
  action counts, joint-action counts, and total/mean payoffs. There is no
  across-baseline grand total.
- `BaselineReport` carries the overall `BenchmarkStatus`, summaries,
  diagnostics, optional `FailureContext`, and optionally the completed
  `MatchRecord` values.

At final construction, `reportStatus` comes from the branch that ended the
run; `reportResults` is derived only from completed records; and
`reportDiagnostics` carries preflight or submission-compiler messages plus any
message/output from the failing build or match stage. `reportFailure` records
that stage and adds the planned `DevelopmentMatch` only for a match-level
failure. `reportMatches` is `Just` the completed records only when match
execution was reached and `--include-matches` was requested; otherwise it is
`Nothing`. Submission object-compile diagnostics are passed into success and
match-failure reports directly. For a runner compile or link failure,
`withCompileDiagnostics` prepends them to that stage's diagnostics; output from
a successful runner compile/link is not carried into a success report.

`runDevelopmentMatches` prepends each successful record to a `completed` list
and reverses the list when it stops, restoring schedule order. `makeReport`
passes those records to `summarizeMatches`, which visits baselines in registry
order, omits any baseline with no completed match, and uses `foldSummary` to
construct counts and totals before calculating means. A partially completed
baseline therefore gets a partial summary
([`makeReport`](../validator/SubmissionBenchmarks.hs#L541-L555),
[`summarizeMatches`](../validator/SubmissionBenchmarks.hs#L593-L654)).

Nothing in this report pipeline is mutated. Haskell record-update syntax in
`addRecord` and `withCompileDiagnostics` constructs a new record; the recursive
loop likewise carries a new list on each call. In particular, "updating a
report" means returning a new `BaselineReport`, not changing an existing value
([`withCompileDiagnostics`](../validator/SubmissionBenchmarks.hs#L561-L566)).

The fixed `baseline_set` and `settings` fields are not stored in
`BaselineReport`. Its `ToJSON` instance adds them from `DevelopmentSuite`
constants during encoding. The same instances omit `failure` when it is
`Nothing` and omit `matches` when it is `Nothing`
([`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L656-L748)).

### Reports when execution stops early

| Stop point | Report contents |
| --- | --- |
| Preflight returns `Left ValidationResult` | `results: []`; source rejection becomes `compile_error`, another returned preparation error becomes `error`; `failure.phase` is `preflight`; `matches` is omitted even if requested. A thrown setup exception instead follows the `infrastructure` row. |
| Submission object compile | `results: []`; status is `compile_error`, `timeout`, or `error`; phase is `compile`; `matches` is omitted. |
| Runner compile or link | `results: []`; status is `link_error` or `timeout`; phase is `runner_compile` or `link`; `matches` is omitted. Submission compiler diagnostics are carried forward. |
| Match child | Status is `runtime_error`, `timeout`, or `error`; `failure` also names the planned baseline, repetition, and match ID. Summaries and requested raw records contain only earlier completed matches. If the first match fails, `results` is empty and requested `matches` is present as `[]`. |
| CLI/orchestration exception | A fresh `error` report with phase `infrastructure`, empty results, diagnostics, and no `matches`. |

`reportFromValidation`, `emptyFailureReport`, and the match-loop calls to
`makeReport` construct these variants
([`SubmissionBenchmarks.hs`](../validator/SubmissionBenchmarks.hs#L351-L591)).
The failed match itself appears only as context and contributes no action or
score. `validate` does not construct a `BaselineReport`; it directly renders a
`ValidationResult { validationStatus, validationDiagnostics }`
([`validator/Main.hs`](../validator/Main.hs#L180-L203)).

## Concrete walkthrough: always cooperate

The existing minimal fixture is:

```haskell
module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
```

Source: [`accept-always-cooperate.hs`](../test/submission-validation/fixtures/accept-always-cooperate.hs#L1-L6).
Run it through the complete submitted-bot path with:

```text
cabal run osgt -- baselines test/submission-validation/fixtures/accept-always-cooperate.hs --include-matches
```

1. `Main.main` selects `runBaselinesCommand`, which calls `runBaselines`. The
   shared preflight returns a `PreparedSubmission` holding the fixture bytes and
   checker-selected toolchain information.
2. A fresh `osgt-baselines-*` directory receives `Submission.hs` and generated
   `CheckSubmission.hs`. The `ObjectCode` invocation accepts them with no
   diagnostics and produces both modules' `.hi` and `.o` files;
   `classifyCompilation` returns `ValidationResult ValidationAccepted []`. At
   this point `submission` still has not run.
3. The command keeps `Submission.hi` and `Submission.o`, deletes both source
   files and both wrapper artifacts, copies the repository-controlled runner
   source as `Main.hs`, compiles it to `Main.o`, and links
   `Main.o + Submission.o` into `osgt-baseline-runner`.
4. The first plan value is `DevelopmentMatch Cooperate 1 (MatchId 1)`, so the
   parent starts the executable with `cooperate 1`. Neither bot simulates, so
   no stop decision is taken. The submission returns `C`, the cooperate
   baseline returns `C`, and the payoff is `(2, 2)`. The child writes
   `OSGT_MATCH_V4 ok C C 2 2 0 0`; `parseChildResult` creates a
   `ChildMatchResult` with those six values, and `normalizeMatch` creates a
   `MatchRecord` for `Cooperate`, repetition 1, ID 1, actions `C/C`, payoffs
   `2/2`, and no simulate calls on either side.
5. The same executable is started afresh for the remaining 79 plan values. With
   the current fixed seeds, the final summaries are:

| Baseline | Completed joint actions | Submission payoff | Baseline payoff |
| --- | --- | --- | --- |
| `cooperate` | `CC = 10` | total 20, mean 2 | total 20, mean 2 |
| `defect` | `CD = 10` | total 0, mean 0 | total 30, mean 3 |
| `fair` | `CC = 10` | total 20, mean 2 | total 20, mean 2 |
| `coin_toss` | `CC = 4`, `CD = 6` | total 8, mean 0.8 | total 26, mean 2.6 |
| `epsilon_naive_fair` | `CC = 10` | total 20, mean 2 | total 20, mean 2 |
| `exploit` | `CC = 2`, `CD = 8` | total 4, mean 0.4 | total 28, mean 2.8 |
| `punish` | `CC = 10` | total 20, mean 2 | total 20, mean 2 |
| `budget_burner` | `CD = 10` | total 0, mean 0 | total 30, mean 3 |

All eight summaries have ten submission cooperations and zero defections.
`fair`, `epsilon_naive_fair`, and `punish` also cooperate because each
simulation either observes this bot's `C` or stops, and a stopped simulation
gives the cooperative fallback. `exploit` defects in the eight matches where
its test simulation runs, because the submission would cooperate with
`defect`; in the two matches where that simulation stops, it mirrors the
submission and cooperates. `budget_burner` always defects. The in-memory
result is a `BaselineReport` with `BenchmarkOk`, eight `BaselineSummary`
values, empty diagnostics, no failure, and `Just` 80 raw records. JSON
encoding adds `development-v6` and the fixed settings, and
`benchmarkExitCode` returns 0.

If the submission instead fails the object-code compile, the ordinary path runs
the known-good `ObjectCode` probe. When that probe succeeds,
`reportFromValidation "compile"` returns `compile_error`, the submitted GHC
diagnostics, `results: []`, and `failure: {"phase":"compile"}`; it omits
`matches` even though `--include-matches` was requested and exits 1. The runner
source is never copied or built, and the bot never executes. A primary compile
timeout stops at the same point with status `timeout` and without running the
probe.
