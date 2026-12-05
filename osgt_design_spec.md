# Design Specification: LLM Open-Source Game Strategy Evaluation

## 1. Purpose

This project evaluates whether current LLMs can generate effective strategies for open-source game theory (OSGT).

The target capability is:

> Given a game specification, a restricted strategy interface, access to an opponent-simulation primitive, and iterative feedback from development opponents, can an LLM construct a strategy that achieves strong outcomes in a held-out tournament?

The evaluation is designed to test whether LLMs can use simulation-based reasoning to produce cooperative, robust, or exploitative strategies rather than only simple unconditional policies.

The final outputs are:

- a strategy-generation pipeline;
- a tournament/evaluation pipeline;
- a set of generated strategies from multiple LLMs;
- complete generation and evaluation logs;
- analysis of strategy behavior and failure modes;
- an open evaluation suite that can be rerun on future models.

## 2. Scope

The first implementation should use:

- a two-player game;
- one-shot Prisoner's Dilemma as the base game;
- Haskell for submitted strategies;
- Python for running LLM prompts, setting up experiments, and saving logs;
- a restricted simulation interface rather than direct access to opponent source code;
- a fixed set of visible development baselines;
- a separate set of held-out evaluation opponents;
- a final tournament over generated and reference strategies.

## 3. Experimental Unit

One experimental run consists of:

1. selecting an LLM and fixed generation configuration;
2. initializing an isolated workspace;
3. giving the LLM the game specification, strategy API, tool API, constraints, and development objective;
4. allowing the LLM to create and revise one Haskell strategy;
5. validating the strategy;
6. allowing the strategy to be tested against visible development baselines;
7. returning test results to the LLM;
8. repeating revision and testing until the run budget is exhausted or the LLM submits;
9. freezing the final strategy;
10. storing the final strategy and complete generation trace.

A single model should be sampled multiple times with independent seeds or independent generation runs.

The primary object being evaluated is therefore:

`model + prompt + agent scaffold + tools + iteration budget -> final strategy`

All components of this configuration must be logged.

## 4. System Architecture

Use two repositories.

### 4.1 Strategy-generation repository

Language: Python.

Responsibilities:

- call LLM APIs;
- initialize one isolated workspace per run;
- provide the strategy-writing prompt;
- expose allowed commands to the coding agent;
- invoke tournament-repository commands;
- return validation and baseline results to the LLM;
- enforce model-turn, token, tool-call, or wall-clock budgets;
- save all intermediate strategies;
- log prompts, responses, tool calls, errors, configs, and outputs;
- save the final submitted strategy.

### 4.2 Tournament repository

Language: Haskell for the strategy execution layer.

Responsibilities:

- define the strategy interface;
- define game actions and payoffs;
- define the opponent-simulation interface;
- compile and validate submitted strategies;
- enforce runtime and simulation restrictions;
- run strategies against development baselines;
- run held-out evaluations;
- run final tournaments;
- return machine-readable results;
- log execution failures, timeouts, simulation behavior, actions, and payoffs.

The Python repository should call the Haskell repository through a small stable command-line interface.

The implemented commands are:

```text
cabal run osgt -- validate <strategy-file> [--json] [--timeout-seconds N]
cabal run osgt -- baselines <strategy-file> [--include-matches]
cabal run osgt -- tournament <config-file> --seeds-file <path> --output-dir <directory>
```

The first two support strategy development; Section 31 describes the
tournament command.

The match settings contain a `MatchId` and the simulation stop probability.
They are not secret like the seeds, but development feedback does not report
the stop probability to models (Section 15). We pass the two secret tournament seeds to the match runner
separately. Section 17 explains how the runner uses the seeds and ID to create
each position's stop decisions and bot random values. Commands should return structured
output, preferably JSON, without putting secret seeds in normal results.

The repository is developed and tested on Linux in the container defined in
`.devcontainer/`. It starts from the official `haskell:9.10.3-bookworm` image
(GHC 9.10.3 on Debian 12) and replaces the image's cabal-install 3.14.1.1 with
3.16.1.0, because submission validation reads the `compiler-store-path` field
of `cabal path`, which 3.14.1.1 does not print. These versions match the
Windows development toolchain. The container runs as an ordinary user, so
build outputs in the mounted repository belong to the developer, and a named
volume keeps cabal's package index and compiled dependencies across rebuilds.
A shared devcontainer that also hosts the strategy-generation repository should
use the same base image and cabal version. Validation, baseline evaluation,
and tournaments run on Linux only (Section 29).

`cabal.project` fixes the Hackage index state at 2026-10-01T03:33:46Z, so
dependency resolution sees the same package versions and metadata revisions on
every machine and in every later rebuild. This is the package list from which
the Windows build was resolved. Without the pin, a machine with a newer package
list resolves newer versions; the Linux container did so for three indirect
dependencies (`base16`, `scientific`, and `tasty`). The direct dependency
`crypton` is additionally fixed at exactly 1.1.4, because it implements the
seed derivation and random-number generation of Section 17. Moving the index
state forward is a deliberate change that requires rerunning the tests.

## 5. Base Game

Initial game: one-shot Prisoner's Dilemma.

Actions:

```text
Cooperate
Defect
```

Default payoff matrix:

| Player A  | Player B  | A payoff | B payoff |
| --------- | --------- | -------: | -------: |
| Cooperate | Cooperate |        2 |        2 |
| Cooperate | Defect    |        0 |        3 |
| Defect    | Cooperate |        3 |        0 |
| Defect    | Defect    |        1 |        1 |

The payoff matrix should be configuration data rather than hard-coded into strategy logic.

## 6. Strategy Interface

A submitted strategy must:

- be implemented in Haskell;
- expose exactly one required strategy entry point;
- return one legal action;
- access the opponent only through the provided opponent interface;
- not directly inspect opponent source code;
- not access network resources;
- not read arbitrary files;
- not spawn arbitrary subprocesses;
- not install dependencies;
- not modify tournament infrastructure;
- execute within the configured resource limits.

The exact Haskell type signature should be fixed before generation experiments begin.

Conceptually:

```haskell
strategy :: Opponent -> StrategyContext -> IO Action
```

The implementation may use a different exact type, but the interface should explicitly define:

- legal actions;
- how randomness is provided;
- how the opponent can be simulated;
- what metadata, if any, is visible;
- how errors and simulation failures are represented.

## 7. Opponent Simulation Interface

The central OSGT capability should be exposed through a restricted simulation primitive.

A strategy should be able to query the behavior of the opponent under a specified simulated interaction without receiving the opponent's source code.

Conceptually:

```haskell
simulate :: Opponent -> SimulatedStrategy -> SimulationContext -> IO SimulationResult
```

The final API must specify:

- what object is passed as `SimulatedStrategy`;
- whether a strategy may simulate the opponent against itself;
- whether a strategy may define arbitrary counterfactual strategies for simulation;
- whether nested simulation is allowed;
- how randomness is handled inside simulations;
- how recursion or nontermination is handled;
- what information a simulation returns;
- whether simulation failures are observable;
- whether there is a per-match simulation budget.

This API is part of the experimental definition and should not change after the main evaluation begins.

### 7.1 Adopted bot-randomness operation

The only public randomness operation is:

```haskell
uniform :: Integer -> StrategyM Integer
```

For `n > 0`, `uniform n` chooses every integer from `0` through `n - 1` with
equal probability. It supports bounds larger than 64 bits.


## 8. Termination and Resource Semantics

Mutual simulation can create recursion and nontermination. The design considered
the following termination policies before selecting the initial policy below.

Candidate policies include:

### 8.1 Hard simulation-depth limit

Set a maximum simulation depth.

If the maximum depth is reached, return a specified fallback result.

Advantages:

- deterministic;
- simple to implement;
- easy to reproduce.

Disadvantage:

- strategies may detect or exploit the cutoff.

### 8.2 Execution-step or time budget

Set a maximum execution budget for each strategy and simulation.

If the budget is exceeded, return a specified failure result.

Advantages:

- limits arbitrary computation.

Disadvantages:

- can depend on implementation and hardware;
- timing can add noise.

### 8.3 Probabilistic refusal

Each recursive simulation request has a fixed probability of refusing to recurse.

Advantages:

- closely matches simulation-based constructions in the literature;
- avoids deterministic depth boundaries.

Disadvantage:

- introduces stochasticity and requires repeated evaluation.

### 8.4 Restricted simulation graph

Only allow simulation calls that satisfy a structural rule guaranteed to terminate.

Advantages:

- clean termination guarantee.

Disadvantage:

- may restrict strategically relevant constructions.

### 8.5 Selected policy: a random stop at every simulate call

Adopted 2026-11-18. It replaces the single random depth per match used up to
`development-v4` (randomness format v1), and it is policy 8.3, probabilistic
refusal, applied to every call.

We set an exact `Rational` stop probability `p`, where `0 < p <= 1`; the
runner reports an error for any other value. Every `simulate` call first takes
the next stop decision of its final bot run. With probability `p` the call
stops: it returns `Nothing` without running its target. Otherwise the target
runs, and its own calls take later decisions. Decisions are independent of one
another, and calls take them in the order in which they run. That order is
depth-first, because a simulated bot finishes before its caller continues.

A single chain of nested simulations therefore has the same length
distribution as the old per-match depth:

```text
P(k calls of the chain run before one stops) = p * (1 - p)^k, for k = 0, 1, 2, ...
```

Repeated calls, however, no longer share a limit. Under the old policy, every
call at one nesting level saw the same remaining depth, so a bot that
simulated k times per call made at most k^D calls and rarely ran out of time.
Now each call decides on its own, so such a bot is a branching process.
Against a copy of itself it never finishes with positive probability whenever
k(1 − p) > 1, for example with probability 15/16 for k = 2 and p = 1/5. A run
that never finishes fails, and a failed tournament run scores as `D`, so
repeated simulation is a risk rather than free extra information. This is the
deterrent the project specification relies on ("to disincentivise repeated
simulations, we treat timeouts as defection"); under the old policy it barely
acted. The previous policy is recorded here only for history.

Because `p` now also decides which repetition patterns explode, a tournament
`p` that differs from the development `p` changes which strategies blow up,
not only how deep simulations go. For example, a bot that simulates twice per
call explodes against a single-simulating mirror bot when 2(1 − p)^2 > 1:
true at `p = 1/5`, false at `p = 1/3`.

A bot observes a stop decision only as the `Nothing` it receives. The
decisions come from a ChaCha20 keystream (Section 17.3), so a bot cannot
predict later decisions from earlier ones and cannot time its calls to avoid
stops. The SplitMix64 generator of the old policy was not meant to resist
that, and under per-call stops a bot observes many decisions. There is no
remaining depth, so the API has none to expose.

The stop probability and match ID are match settings, not secrets like the
seeds, but development feedback does not report the stop probability to models
(Section 15). The runner receives the two master seeds separately and never
gives them to submitted strategies. Using the same masters, match ID, settings, strategies, and
software produces the same stop decisions and bot behavior. `MatchResult`
records the actions and payoffs.

### 8.6 Simulate-call limit

Adopted 2026-11-18, right after 8.5. Because repeated simulation can now run
without bound, every final bot run has a limit `L` on its `simulate` calls.
The run counts every call it starts, at every nesting level, including calls
that stop and calls made by the bots it simulates. Calls 1 through `L` proceed
as in 8.5. Call `L + 1` ends the run before it takes a stop decision, by
throwing a runner-private exception. Strategies cannot catch it, because
catching needs `IO` and the exception type is not exported. Ending the run
this way is its own outcome, `simulation_limit`, scored like a timeout (as
`D`) and kept distinct in every log. The count is recorded for every run that
reports one.

Reasons:

- A count is deterministic where a clock is not. A run that multiplies its
  simulations is classified the same way on every machine and under any load,
  and reruns with the same seeds reproduce it exactly.
- It is fast. In the development container a run reaches 100,000 calls in
  about 0.1 seconds, including process start-up, instead of using up the whole
  wall-clock limit. That matters when a strategy that blows up plays many
  matches.
- Counting calls that stop keeps the rule simple: a run may start at most `L`
  simulate calls. It also bounds how many stop decisions a run can draw.

The wall-clock limit stays as a backstop for long computations that make no
simulate calls. The count includes calls made inside simulations, so a bot
whose simulations multiply also ends the runs of bots that simulate it, as a
timeout would.

The development suite uses `L = 100000`. That is far above
what any strategy whose simulations do not multiply needs: a chain of
simulations makes four calls on average at `p = 1/5`. Like `p` and the time
limits, the value is not reported to models; `baselines` names the run that
went over the limit but not the limit. The tournament takes `L` from its
configuration (Section 31).

The project still needs general CPU and memory limits.

### 8.7 Memory limit

Adopted 2026-11-19. The executables that perform final bot runs are linked
with a heap cap (`-with-rtsopts=-M<size>`). These are the development
runner and the generated tournament runner. When a run's heap would go over
the cap, GHC's runtime throws `HeapOverflow` to the main thread. The runner
catches it and reports the run as over the memory limit, with an outcome of
its own: `memory_limit`, scored like a timeout (as `D`) and kept distinct in
every log.

- **Stack:** GHC allocates stack chunks on the heap, so the cap bounds deep
  recursion as well. A `StackOverflow` is reported the same way.
- **Fallback:** if the runner cannot even report the failure, the process exits
  with GHC's heap-exhaustion code, 251, and the parent classifies that exit as
  `memory_limit` too. In tests, the report always got through, even when a
  top-level constant kept the memory reachable.
- **Purpose:** this keeps one runaway allocation from exhausting the machine
  and ending a whole run of `baselines` or a tournament. The project
  specification requires a memory bomb to fail safely.

Values:

- **Development (`baselines`):** 256 MB per match process, which holds both
  runs one after the other. A strategy that does not hoard memory needs a small
  fraction of that. Like the time limit, the value is not reported to models;
  the diagnostic names the run but not the cap.
- **Tournament:** the configuration states the cap
  (`run_memory_limit_megabytes`, at least 32, so that GHC's allocation area
  fits). It applies to the process of each final bot run.
- **Measured** in the development container with a bot that keeps an endless
  list alive: about 1.5 s to reach 256 MB and 0.3 s to reach 64 MB, process
  start-up included. So the cap, not the clock, ends such runs.

The cap covers bot runs only. The compiler has no memory cap, and the project
still has no CPU limit beyond the wall clock.

## 9. Development Baselines

The development baseline set, named `development`, is fixed and visible. It
contains the baseline strategies in the project specification's table, except
BudgetBurner, which was dropped on 2026-11-19 (see below):

| Public name | Specification name | Behavior |
| --- | --- | --- |
| `cooperate` | CooperateBot | Always return `C`. |
| `defect` | DefectBot | Always return `D`. |
| `fair` | MirrorBot | Simulate the opponent against `fair`; copy `Just action` and return `C` for `Nothing`. |
| `coin_toss` | RandomBot | Use `uniform 2`; return `C` for zero and `D` for one. |
| `epsilon_naive_fair` | ε-naive FairBot | Use `uniform 10`; return `C` for zero. Otherwise simulate the opponent against `epsilon_naive_fair`; copy `Just action` and return `C` for `Nothing`. |
| `exploit` | ExploitBot | Simulate the opponent against `defect`; return `D` for `Just C`. Otherwise simulate the opponent against `exploit`; copy `Just action` and return `C` for `Nothing`. |
| `punish` | PunisherBot | Simulate the opponent against `cooperate`; return `D` for `Just D`. Otherwise simulate the opponent against `punish`; copy `Just action` and return `C` for `Nothing`. |

The following choices interpret the project specification's table:

- `fair` and `coin_toss` keep their version 2 public names. Their behavior
  already matched the MirrorBot and RandomBot rows, and keeping the names
  preserves the existing registry entries.
- The table's ε-grounded FairBot is named ε-naive FairBot here, with
  ε = 1/10. In Oesterheld's ε-grounded FairBot, ε makes mutual simulation
  terminate. The runner's stop decisions already do that here, so ε only adds
  unconditional cooperation. The bot always cooperates with a copy of itself:
  each level either cooperates directly or copies a level that does, and a
  stopped simulation cooperates. Against `defect`, unless ε fires, it
  simulates `defect`; it then defects if the simulation runs and cooperates if
  it stops. With `p = 1/5`, it therefore cooperates with `defect` in a match
  with probability ε + (1 − ε)/5 = 7/25.
- The table's text for ExploitBot and PunisherBot was swapped so that each
  name fits its behavior. As written, ExploitBot defected against opponents
  that defect on CooperateBot, and PunisherBot defected against opponents that
  cooperate with DefectBot. `exploit` now tests for exploitability against
  `defect`, and `punish` tests for exploitation of `cooperate`. The table did
  not specify PunisherBot's other branch. Both bots mirror otherwise.
- "Mirror" always means simulating the opponent against the acting bot itself,
  as `fair` does, and copying the result.
- BudgetBurner was dropped on 2026-11-19. As `budget_burner`, it simulated
  itself against the opponent, one call per level, ignored the result, and
  returned `D`, so it never ran the opponent's code. Through version 4 this
  spent the whole of the match's sampled depth, the budget its name refers to.
  With a stop at every call there is no such budget, and to a submission it
  behaved exactly like `defect`. Making it burn more would not help. With two
  self-simulations per call it would usually exceed the simulate-call limit on
  its own, and because any failed match fails the suite, every submission
  would fail. Burning just under the limit would tie a baseline to
  a value that models must not learn. Its block of match IDs, 71--80, was the
  last one, so no other match changed.
- Every simulating baseline returns `C` when a simulation returns `Nothing`,
  as `fair` already did. A copy of a simulating baseline whose call stops
  therefore cooperates with `defect` and looks exploitable, so `exploit`
  defects whenever its test simulation reaches such a copy. Version 4's
  depth-parity pattern between `exploit` and `fair` no longer exists; outcomes
  depend on where the individual calls stop. The core tests compare every
  pairing with a pure reference model over scripted and random stop sequences.
  They also check the outcomes that no stop sequence can change: the constant
  bots, and mutual cooperation among `fair`, `epsilon_naive_fair`, `punish`,
  and `cooperate`.

These descriptive public names are deliberate development feedback. Hiding
their meaning behind neutral IDs would make this suite less useful for strategy
development without protecting the held-out evaluation. The held-out set stays
separate and undisclosed; it, rather than opaque names for visible opponents,
measures generalization.

Every `baselines` call runs all registered development bots. The model cannot
select a subset or change the suite's repetitions, random inputs, depth policy,
or timeouts. Baselines are repository-provided compiled code in a registry. Additions are
made by adding a bot and appending its registry entry, which preserves all
existing names and match-ID assignments. The LLM receives behavioral results,
documented semantics, and the baselines' source without comments (Section
32), but no access to baseline modules.

For each baseline the suite runs ten matches with the submission always as
player A. Position is an engine-internal random-stream namespace that strategies
cannot observe; the game and simulation interface are symmetric. A second block
with the submission as B would therefore add random samples, not exercise a
different strategic role. Version 2 replaces version 1's redundant second-seat
block and makes the changed schedule and report schema explicit. Version 3
appends four baselines, extending the schedule to 80 matches. Match IDs 1--40
and their samples are unchanged. Version 4 changes the depth stop probability
from 1/3 to 1/5, so the expected sampled depth rises from 2 to 4. The schedule,
seeds, and match IDs are unchanged, but the sampled depths, and therefore the
results, differ from version 3. Version 5 replaces the sampled depth with a
stop decision at every simulate call (Section 8.5) and keeps the schedule,
seeds, match IDs, and `p`; its results differ from version 4. Version 6 adds
the limit of 100,000 simulate calls per final bot run (Section 8.6). Stop
decisions and draws are unchanged, so only a run that reaches the limit ends
differently. On 2026-11-19 `budget_burner` was dropped and the suite was
renamed `development`: it has no version number while the design is still
changing (Section 17.5), and numbering will start again at 1 once the design is
settled. The suite uses `p = 1/5` and permanent match-ID blocks:

| Baseline | Match IDs |
| --- | ---: |
| `cooperate` | 1--10 |
| `defect` | 11--20 |
| `fair` | 21--30 |
| `coin_toss` | 31--40 |
| `epsilon_naive_fair` | 41--50 |
| `exploit` | 51--60 |
| `punish` | 61--70 |

The development depth master seed is
`000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f` and
the development bot master seed is
`202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f`.
They are public and fixed forever so unchanged calls replay the same samples.
They are development-only and must never be reused for held-out or final
tournament matches. This comparability deliberately accepts the risk that a
strategy may overfit the visible development samples.

## 10. Held-Out Evaluation Set

Maintain a separate set of opponents that are never available during strategy development.

The held-out set should include:

- simple reference strategies;
- simulation-based strategies;
- exploitative strategies;
- strategies structurally different from development baselines;
- generated strategies from other runs when appropriate.

Purpose:

- measure generalization;
- reduce overfitting to visible baselines;
- distinguish genuinely robust strategies from baseline-specific optimization.

The held-out set must not be included in the model prompt or development feedback.

## 11. Agent Prompt

The generation prompt should contain:

- the game rules;
- the payoff matrix;
- the strategic objective;
- the exact Haskell interface;
- the simulation API;
- allowed and forbidden capabilities;
- available development commands;
- submission format;
- evaluation budget;
- enough Haskell scaffolding to make syntax and interface use straightforward.

The prompt should not:

- reveal held-out opponents;
- reveal held-out opponent implementations;
- prescribe a specific OSGT strategy unless intentionally running an ablation;
- provide semantic hints about held-out behavior.

The prompt version must be stored with every run.

## 12. Agent Tools

The agent should have access only to tools required for strategy development.

Minimum tools:

```text
edit strategy file
validate strategy
run visible baselines
view validation errors
view baseline results
submit final strategy
```

Optional tools:

```text
view structured execution trace
view simulation-count statistics
```

The implemented development command always runs the complete visible set.
`--include-matches` is a researcher-facing diagnostic option, not a way for the
model to alter evaluation policy. Simulation-call instrumentation remains out
of scope for this milestone.

Do not provide:

```text
internet access
opponent source-code access
arbitrary filesystem access
package installation
arbitrary shell access outside the sandbox
```

## 13. Generation Loop

Implement the following loop.

```text
initialize run
create sandbox
write fixed configuration
send initial prompt to model

while budget remains:
    allow model to inspect/edit its own files

    if model requests validation:
        run validator
        return compiler/type/interface errors

    if model requests baseline evaluation:
        run shared source preflight
        compile once under validation restrictions
        run the complete visible baseline suite
        return structured results

    if model submits:
        break

if no explicit submission:
    use final valid strategy if one exists
    otherwise mark run invalid

freeze final strategy
save all files and logs
```

The model should be allowed to repair compilation and type errors before strategic evaluation.

Compiler-error repair should not count as evidence of strategic failure.

## 14. Validation

Validation must check:

- Haskell compilation;
- required exported symbol;
- correct type signature;
- legal returned actions;
- sandbox compliance;
- prohibited imports or capabilities;
- resource-limit compliance;
- simulation-interface compliance.

Validation output should distinguish:

```text
compile_error
interface_error
sandbox_violation
timeout
simulation_budget_exceeded
runtime_error
valid
```

Validation should be deterministic where possible.

## 15. Development Feedback

`cabal run osgt -- baselines PATH` always returns exactly one JSON object. It has
no human-output mode and no `--json` flag. Successful output uses this aggregate
shape (one `results` item is shown here; a real successful response contains all
seven):

```json
{
  "status": "ok",
  "baseline_set": "development",
  "settings": {
    "repetitions_per_baseline": 10
  },
  "results": [
    {
      "baseline": "cooperate",
      "matches": 10,
      "submission_actions": {"cooperate": 0, "defect": 10},
      "joint_actions": {"CC": 0, "CD": 0, "DC": 10, "DD": 0},
      "submission_payoff": {"total": 30, "mean": 3},
      "baseline_payoff": {"total": 0, "mean": 0}
    }
  ],
  "diagnostics": []
}
```

Joint-action keys are always ordered submission/baseline. Once match execution
begins, `--include-matches` adds a top-level `matches` array; each completed
record contains `baseline`, `repetition`, `match_id`, `submission_action`,
`baseline_action`, `submission_payoff`, `baseline_payoff`,
`submission_simulate_calls`, and `baseline_simulate_calls`. Version 5 removed
`sampled_simulation_depth`, because a match no longer has one depth, and
version 6 added the two call counts. Failures during preflight, submission
compilation, or runner construction omit the field even when the option was
supplied. This option is for researcher debugging and archival use. Runtime
telemetry is not part of this milestone.

Failure status is `compile_error`, `link_error`, `runtime_error`,
`simulation_limit`, `memory_limit`, `timeout`, or `error`. `simulation_limit`
means a final bot run went over the simulate-call limit (Section 8.6), and
`memory_limit` that a run's heap went over the cap (Section 8.7). Their
diagnostics say whether that was the submission's run or the baseline's run
while playing the submission, and do not state the limit. If the heap ran out
before the runner could report which run it was, the diagnostic says only
that a run in the match exceeded the memory limit. No failed compilation or
execution is ever mapped to an action or payoff. Success exits 0, a submission
compile error exits 1, and all other failures exit 2.

A failure before any match runs, in preflight, submission compilation, or
runner construction, ends the command. The report then has a `failure` object
with the `phase`, and `diagnostics` holds the messages.

**Every match runs (decided 2026-12-01).** Once the runner is built, the suite
runs all 70 matches, even after one fails. A failed match is listed under
`failures` and contributes no action or payoff. `results` and requested
`matches` cover the completed matches, and a baseline with no completed match
is omitted from `results`. Matches that failed in the same way, with the same
phase (`match`, or `runner_protocol` when the runner's output could not be
read), status, and diagnostics, share one `failures` entry, which lists them by
baseline, repetition, and match ID. Entries appear in the order of their first
match. The top-level `status` is that of the first failed match in schedule
order, and the top-level `diagnostics` keeps only the submission compiler's
messages. Until this change the command stopped at the first failed match and
described it in `failure`, with its baseline, repetition, and match ID. The
status and exit code are therefore the same as before for every submission;
the report now also covers the matches after the first failure.

The reason is the generation loop's budget: a model gets five `baselines`
calls, and a report that ended at the first failure could leave it with no
feedback on most of the suite. A submission that failed in match 1, for
example, learned nothing about the other six baselines. Running the remaining
matches cannot change the earlier ones: each match runs in a new process
whose random values depend only on the seeds and its match ID. The cost is
time, because a timed-out match takes the full match time limit. Under the
original five-second limit, a submission that hung in every match kept the
command running for about six minutes (352 seconds measured). When the command
stopped at the first failure, the same submission had taken about seven
seconds: one timeout plus about two seconds of compilation. (An earlier version
of this paragraph said about two seconds, which is the length of a whole run in
which every match finishes.) Six minutes is longer than the generation loop
lets one command run, so the limit is now three seconds (below). A submission
whose runs all go over the memory cap takes about two minutes (112 seconds
measured); the time limit does not change that.

**Three-second match limit (decided 2026-12-03).** The development match time
limit went from five to three seconds, so that a complete report always arrives
within a five-minute limit on one command, such as the generation loop's 300
seconds. Seventy matches at three seconds take at most three and a half minutes
plus compilation: a submission that hangs in every match took 213 seconds
(measured). The bound also holds for a submission whose matches all pass
slowly, which the five-second limit did not bound: seventy matches just under
five seconds take about six minutes without a single failure. Compilation adds
about two seconds in practice, and each compilation step keeps its own
30-second limit.

Real strategies come nowhere near the new limit. In the 2026-11-27 tournament,
the 3,800 runs of the 20 submitted strategies took 12 ms at the median and
52 ms at most; the heaviest simulator, at 6,765 simulate calls, took 42 ms.
Each of these strategies passes the suite in 1.9 to 2.7 seconds. A match whose
submission run uses the whole simulate-call limit on trivial simulations takes
about 0.13 seconds, and at the rate of the heaviest real strategy a run of that
many calls would take about half a second, so the call limit, not the clock,
still ends runs that simulate heavily. Memory leaves the smallest margin: a run
that hoards reaches the heap cap in about 1.5 seconds (Section 8.7), half the
limit. On a machine about twice as slow, such a run would hit the time limit
first and be reported as `timeout` instead of `memory_limit`, and the
memory-limit test would fail there. A lower time limit would need a lower heap
cap as well.

Two alternatives were set aside. Skipping a baseline's remaining matches after
its first timeout bounds only the case where every match hangs, and drops the
feedback from those matches. A total time budget for the command bounds every
case, but a submission whose matches all pass slowly would then fail the
suite, and the baselines last in the schedule would lose their feedback first.
The tournament's `run_timeout_seconds` is a separate setting that limits one
run rather than a whole match, and it is unchanged. Like the old value, the
new limit is not reported to models.

Passing the development suite is the requirement for taking part in the
tournament (decided 2026-11-19), so any failed match still makes the report
fail. The generation side should therefore submit only a version whose report
was `ok`. None of the baselines makes more than one recursive simulate call
per call, so a development failure is always caused by the submission, even
when the baseline's run is the one that fails.

**Hidden settings (decided 2026-11-19).** The report does not state the
simulation stop probability, the match time limit, or the simulate-call limit,
as the project specification requires: models should not tune strategies to
these values. `settings` holds only the repetition count, and the timeout
diagnostic says only `baseline match exceeded the time limit`. Until this
change the report included `simulation_depth_stop_probability` and the timeout
message named the 5-second limit. For strategy development, models receive a
limited set of files (the API and selected documents), not this repository, so
the values documented here and in the README stay out of their view. They
remain inferable in principle: a submission built as a probe, for example one
that cooperates exactly when its first simulate call stops, reveals roughly
`p` through its own action counts. Since every match runs, a probe also learns
more per call about the limits: a submission that draws how many simulate
calls to make, or how much memory to hold, can see which of its 70 matches
went over, which brackets the call limit or the memory cap more tightly than a
report that ended at the first failure.

Do not return opponent source code or private held-out or tournament seeds,
stop seeds, or bot keys. The two development master seeds are an intentional
exception: they are public constants documented in Section 9.

## 16. Run Budgets

Each generation run must use fixed budgets.

Possible budget dimensions:

- maximum LLM turns;
- maximum total model tokens;
- maximum baseline evaluations;
- maximum validation calls;
- maximum wall-clock time;
- maximum simulation calls per match;
- maximum strategy runtime.

Choose one primary model-compute budget and hold it constant within a comparison.

Log all actual usage.

## 17. Randomness and Reproducing Results

### 17.1 Master seeds and match IDs

We use two separate secret values for one tournament:

- a 256-bit depth master seed, which controls where simulations stop
  (Section 8.5);
- a 256-bit bot master seed, which controls the random values given to bots.

The master-seed types do not implement Haskell's `Show` class, so ordinary
record printing cannot expose them by accident. We store each master as exactly
64 hexadecimal characters. The parsers accept uppercase or lowercase letters.
They reject prefixes, whitespace, wrong lengths, and non-hexadecimal
characters. The rendering functions always use lowercase.

Before the tournament starts, we make a match list: a file or table with one row
for every match we plan to run. Each row names the two strategies, the match
settings, and a public `MatchId`. A `MatchId` is an unsigned 64-bit integer. We assign the IDs before
workers start -- can be the row numbers. We want the same planned match to keep the same ID regardless of
which worker runs it or when it finishes.

Every match in the list must have a different ID. If we use the same master
seeds and ID again, we get the same random values again. We do this only when we
want to repeat that same match. `runMatch` handles one match at a time and does
not remember earlier IDs. Therefore the code that reads the whole match list
must reject duplicate IDs.

A match ID is not secret and contains no part of either master seed. Knowing an
ID does not help someone calculate a master seed, assuming HMAC-SHA256 remains
secure.

Since 2026-12-04 the `tournament` command no longer derives seeds from match
IDs: it derives them from match keys, the two entrants' IDs and the repetition
(Section 34), and its match IDs only name matches in its logs. The rules of
this section still govern the development suite, the `match` command, and
`runMatch`.

### 17.2 How we calculate values for one match

The runner uses HMAC-SHA256 four times for each match. Each calculation uses
the appropriate master seed as the HMAC key. The HMAC input contains one of the
following exact ASCII labels, immediately followed by the `MatchId` written as
eight bytes. The first byte holds the most significant part of the ID. People
also call this big-endian byte order.

| Purpose | Master | Label | How the runner uses the result |
| --- | --- | --- | --- |
| Stops A | Depth master | `osgt/stop-a/v1` | All 32 bytes used as the ChaCha20 key |
| Stops B | Depth master | `osgt/stop-b/v1` | All 32 bytes used as the ChaCha20 key |
| Bot A | Bot master | `osgt/bot-a/v1` | All 32 bytes used as the ChaCha20 key |
| Bot B | Bot master | `osgt/bot-b/v1` | All 32 bytes used as the ChaCha20 key |

This is randomness format `v2`. Format `v1` had one Depth row instead of the
two Stops rows: label `osgt/depth/v1`, whose first eight bytes seeded the
SplitMix64 generator that chose the match's single depth. Tournament matches
use other labels and inputs (Section 34).

The different labels ensure that the four calculations have different inputs.
Keep these exact labels and byte rules unchanged for old matches
to produce the same results. If we change a label, the ID encoding, the way we
read the HMAC result, or a random-number algorithm, we must clearly record the
change. Once the design is settled, such a change also needs a new randomness
version (Section 17.5).

### 17.3 How the runner uses the random values

Each final bot run has two ChaCha20 streams: its stop decisions and the values
its bots request. Both use 20 rounds, a 256-bit key, an eight-byte all-zero
nonce, and counter zero. Each match, position, and stream gets a different
secret key, so every generator can safely use the same nonce. The runner reads
ChaCha output as big-endian 64-bit words. For values requested by bots, it
passes those words to the exact sampler described in Section 7.1. For a stop
decision with probability `p = n/d`, it draws a uniform integer below `d` with
the same sampler and stops when that integer is below `n`; `p = 1` stops
without using a word. Bots see a stop decision only as the `Nothing` it
produces.

During one final bot run, the caller and every bot that it simulates take stop
decisions from the run's one stop stream, and they use the same sequence of
random values. They consume both in the order in which the code runs.
When a simulated bot finishes, the caller continues after all values that the
simulated bot consumed. Adding, removing, or moving a simulation can therefore
change later values received by the caller.

Strategies can only
call `uniform`. Bot A and bot B have different keys and cannot consume values
from each other's sequences. The one exception is a tournament with shared
seeds (Section 34): there both runs of a match get the same keys, though each
run still consumes its own copy of the streams in its own process.

### 17.4 Generating, storing, releasing, and reusing seeds

After we finish the submissions and match list, we generate both master seeds
with the secure random-number generator supplied by the operating system. We do
not turn a memorable phrase into a master seed because a person cannot reliably
choose 256 bits of unpredictable information. Instead, we store each
64-character value under a clear, memorable label in a password manager or a
seed file that only authorized people and runner processes can read. The stored
text works on any device.

While any planned match still needs these masters, we keep them away from
submissions, strategy authors, normal result readers, and normal logs. We keep
the masters in a private archive with the fixed match list and exact software
versions. After all matches that use the masters finish, we may release the
masters so other people can reproduce the results.

The current implementation keeps parsed seeds in ordinary Haskell-managed
memory. It does not lock memory pages or guarantee that it erases every
temporary copy. We must therefore prevent untrusted access to the host process
and its memory. Removing `Show` prevents accidental printing; it does not stop
someone who can inspect process memory.

For a new tournament, we generate new masters. For another match under the same
still-secret masters, we use an unused ID. To repeat the same match, we reuse the
original masters and ID. The private archive needs the two masters and the fixed
match list.

### 17.5 Information we save so we can repeat a run

Save the following non-secret information with the experiment:

- model name and version;
- API provider;
- model temperature;
- top-p or equivalent sampling parameters;
- model seed if supported;
- experiment seed, subject to its own secrecy policy;
- public match ID and match-list version;
- simulation stop probability;
- prompt version;
- scaffold version;
- baseline-set name;
- Haskell compiler version;
- package/dependency versions;
- randomness-format version;
- git commit hashes for both repositories.

While the design is still changing (decided 2026-11-19), the development
suite's name carries no version number, and the randomness-format version and
the runner protocol tags (`OSGT_RUN_REQUEST_V3`, `OSGT_RUN_V3`,
`OSGT_MATCH_V4`) keep their current values when what they name changes. Nothing has been run that needs to be
reproduced, and bumping them made the real changes harder to trace. Until we
agree that the design is settled, the git commit hash identifies the exact
code. Since 2026-12-04 the tournament summary records it as `code_version`,
with whether tracked files had uncommitted changes (Section 34); tournaments
run before then, which do exist by now, record no commit.

The private archive also contains the two master seeds. `MatchResult` contains
the actions and payoffs. The tournament log stores the public match ID beside
that result. Neither contains a master seed, stop seed, or bot key. If we use
the same archive, match-list entry, strategies, settings, and software
versions, we get the same stop decisions and bot behavior.

## 18. Strategy Sampling

For each model:

1. select a fixed generation configuration;
2. generate multiple independent strategies;
3. do not allow runs to see strategies from other runs unless this is part of a separately specified experiment;
4. freeze all submitted strategies before final evaluation.

The number of samples per model should be determined after a pilot estimating:

- API cost;
- run duration;
- strategy variance;
- invalid-run frequency.

## 19. Final Tournament

After strategy generation is complete:

1. freeze all generated strategies;
2. combine them with reference strategies;
3. run all required pairings;
4. repeat matches with enough different match IDs to estimate the average payoff;
5. record actions, payoffs, simulation behavior, failures, and runtime statistics.

The final tournament must not provide revision opportunities to the generating LLM.

This keeps strategy-generation capability separate from repeated adaptation across meta-rounds.

Section 31 records the implemented tournament. For now it includes only the
submitted strategies; reference strategies (step 2) do not take part. An
option adds the development baselines (Section 31), which models saw during
development and which are therefore not the held-out set of Section 10.

## 20. Primary Metrics

At minimum, compute:

- mean payoff across tournament opponents;
- mean payoff against held-out reference strategies;
- cooperation rate;
- exploitation rate;
- invalid-strategy rate;
- timeout/nontermination rate;
- simulation usage;
- performance against strategies generated by the same model;
- performance against strategies generated by other models.

If stochastic, report uncertainty across seeds and across independently generated strategies.

## 21. Behavioral Analysis

For each generated strategy, analyze:

- whether it is unconditional or conditional;
- whether it uses opponent simulation;
- what counterfactuals it simulates;
- whether it attempts to establish mutual cooperation;
- whether it attempts exploitation;
- whether it contains recognizable constructions from the literature;
- whether it appears novel;
- whether behavior differs from the model's natural-language explanation;
- common failure modes.

Analysis should be based on submitted code and execution traces.

## 22. Model Comparisons

Comparisons across models should hold constant:

- prompt;
- strategy API;
- visible baselines;
- held-out set;
- iteration budget;
- tool access;
- tournament configuration.

If a provider requires different system-prompt conventions or unsupported parameters, record the deviation explicitly.

## 23. Pilot Phase

Before full-scale evaluation, run a small pilot.

The pilot should answer:

- Does the Haskell interface work reliably?
- Can current LLMs produce valid strategies?
- Are compiler errors a major bottleneck?
- Is the simulation API understandable?
- Do strategies terminate under the selected policy?
- Are visible baselines informative?
- Can agents overfit trivially to baseline identities?
- Is the feedback format sufficient?
- What is the average API cost per run?
- What is the average wall-clock time per run?
- How many independent samples per model are financially feasible?

Use the pilot to fix implementation problems before freezing the main evaluation protocol.

## 24. Required Logging Schema

Each run should save:

```text
run_id
timestamp
model
provider
model_configuration
prompt_version
system_prompt
user_prompt
agent_scaffold_version
experiment_seed
workspace_snapshot
all model messages
all tool calls
all tool outputs
all intermediate strategy files
all compiler errors
all baseline results
final strategy
submission status
token usage
estimated API cost
wall-clock duration
git commit hashes
```

Each tournament match should save:

```text
match_id
match_list_version
randomness_format_version
strategy_a_id
strategy_b_id
depth_stop_probability
action_a
action_b
payoff_a
payoff_b
simulation_calls_a
simulation_calls_b
runtime_a
runtime_b
status_a
status_b
```

Use structured JSON or JSONL for logs. Normal run and match logs must not contain
either master seed, a stop seed, or a bot key. Store the two masters only in the
private archive described in Section 17. The public `match_id` connects a log
row to one entry in the fixed match list.

Section 31 lists the fields that the tournament command writes. Settings that
are the same for every match, such as the stop probability and the randomness
format version, appear once in the run's summary. The configuration and the
written match list identify the match list, so there is no separate version
number. Simulate-call counts are recorded as `simulate_calls_a` and
`simulate_calls_b`.

## 25. Repository Layout

Suggested strategy-generation repository:

```text
strategy-generation/
├── configs/
│   ├── models/
│   ├── prompts/
│   └── experiments/
├── src/
│   ├── agent/
│   ├── tournament_client/
│   ├── sandbox/
│   ├── logging/
│   └── run_generation.py
├── prompts/
├── tests/
├── runs/
└── README.md
```

Suggested tournament repository:

```text
tournament/
├── src/
│   ├── Game.hs
│   ├── Strategy.hs
│   ├── Simulation.hs
│   ├── Sandbox.hs
│   ├── Validation.hs
│   ├── Match.hs
│   └── Tournament.hs
├── baselines/
├── tests/
├── app/
│   └── Main.hs
└── README.md
```

## 26. Open Design Decisions

Resolve these before freezing the main experiment.

### Required before implementation stabilizes

1. Exact Haskell strategy type signature.
2. Exact opponent-simulation API.
3. General CPU and wall-clock limits beyond the adopted per-call stops,
   simulate-call limit, and heap cap for bot runs (Sections 8.5 to 8.7). The
   tournament's per-run wall-clock limit is in Section 31; a CPU limit and a
   memory cap for the compiler remain open.
4. Whether the experiment needs random inputs beyond the adopted stop stream and bounded-integer bot sampler.
5. Sandbox restrictions.
6. Held-out reference strategies.
7. LLM iteration budget.
8. Number of strategy samples per model.
9. Final-tournament scoring procedure. The initial procedure is adopted in
   Section 31.

### Can be decided after the initial pilot

1. exact model set;
2. final sample count;
3. additional games;
4. additional strategy classes;
5. ablations;
6. whether to add human-written tournament submissions;
7. whether to compare Haskell against another strategy language.

## 27. Recommended Initial Implementation Order

Implement in this order:

1. define `Action` and Prisoner's Dilemma payoffs;
2. define the Haskell strategy interface;
3. implement a minimal opponent-simulation API;
4. implement two trivial strategies;
5. implement one match;
6. implement termination/resource handling;
7. implement validation;
8. implement several development baselines;
9. expose tournament commands through CLI;
10. implement the Python tournament client;
11. implement one LLM generation run;
12. add iterative baseline feedback;
13. add complete logging;
14. run a small pilot;
15. revise the interface and protocol;
16. freeze the evaluation specification;
17. run the main experiment.

## 28. Source Basis

This design follows the supplied project plan in separating:

- a Haskell tournament repository;
- a Python strategy-generation repository;
- iterative LLM strategy development against baselines;
- pinned configurations and logging;
- multiple sampled strategies per model;
- tournament analysis of successful strategies, failure modes, exploitation, whether each model does better against itself, and rediscovery of known constructions.

It also preserves the project's stated distinction from direct source-code inspection: submitted strategies should condition on opponent behavior through simulation rather than receive opponent source code directly.

The supplied prior LLM OSGT work is useful as a reference for:

- LLM-generated program strategies;
- iterative strategy revision;
- analysis of cooperation and exploitation;
- program-level evaluation.

The current design intentionally does not copy its direct opponent-source-code interface.

The supplied robust-program-equilibrium and recursive-joint-simulation papers motivate explicit treatment of:

- opponent simulation;
- recursive simulation;
- halting/nontermination;
- probabilistic or structural termination mechanisms;
- cooperation produced through simulation-based strategic dependence.

## 29. Initial Submission Compilation Checker

The first `osgt validate` implementation is deliberately limited to source
format and compilation checking. It never links or evaluates a submitted bot.
Its adopted contract is:

- The command is
  `cabal run osgt -- validate PATH [--json] [--timeout-seconds N]`; the default
  compiler timeout is 30 seconds, and an explicit `N` must be a positive whole
  number.
- `PATH` names one UTF-8 `.hs` file no larger than 1 MiB. The original filename
  is unrestricted. The checker copies its bytes unchanged into a new temporary
  directory as `Submission.hs`, and does not load neighboring files or build
  configuration.
- The file declares `Submission` and exports `submission`. A generated wrapper
  assigns `Submission.submission` to `GameAPI.Bot`, so GHC—not source-text
  matching—checks the name, export, and type. An explicit signature is not
  required, and the value is not evaluated.
- GHC runs with `-fno-code`, Haskell 2010 as the baseline language, enforced
  Safe Haskell and package trust, and all deferred diagnostic forms disabled.
  Exactly `base` and the package's public library unit are exposed. The public
  unit is taken from the checker build's package database rather than adding
  repository source directories to the import path.
- All Safe-compatible `base` modules are available. Private runner modules and
  the hidden `Bot` and `StrategyM` constructors remain unavailable. On GHC
  9.10+, `ghc-internal` is trusted only as `base`'s implementation dependency
  and then explicitly hidden again; submissions cannot import
  `GHC.Internal.*` modules directly.
- The private runner modules get the same treatment. `osgt-tournament` is
  trusted by package name, which also covers the private sublibraries that
  hold GameAPI's implementation. `-trust` also exposes one unit with that
  name, and all three of this package's libraries share it. GHC chooses among
  them by package-database order, which can change when a library is rebuilt,
  and the chosen unit can be `runner-internal`. The checker therefore hides
  every unit with that name again, and only then exposes `base` and the public
  library by exact unit ID. An earlier flag order trusted by name after
  exposing by ID; a rebuild that changed the database order let a submission
  import `Game` and `Strategy`.
- Before GHC starts, a fail-closed text preflight rejects any submitted UTF-8
  source containing the literal character sequence `{-#`, including in code,
  comments, string or character literals, and malformed text. Therefore no
  source pragma of any kind, including `LANGUAGE`, is permitted and submissions
  cannot request language extensions; Haskell 2010 remains the fixed language
  baseline while Safe Haskell and package trust remain enforced by the checker.
- Compiler stdout and stderr are drained concurrently. The checker retains at
  most 1 MiB from each stream and reports truncation while continuing to drain
  it, avoiding pipe deadlock. The submitted compile runs in its own process
  group; a timeout kills the whole group and removes the temporary files.
- A normal submitted compilation failure is classified with an independent
  compile of a small known-good bot under the same settings. If that probe passes,
  the source is `rejected`; if the probe fails, the checker reports `error`
  because the API/toolchain environment is broken. A submitted compile timeout
  is reported immediately as `timeout`.
- JSON output is exactly one object with string `status` and an ordered array of
  string `diagnostics`. Status values are `accepted`, `rejected`, `error`, and
  `timeout`. Exit codes are respectively 0, 1, 2, and 2. Warnings are retained
  but do not reject an otherwise valid submission.

This implementation runs on Linux and is developed and tested in the container
of Section 4.2. Each compiler and match process starts as the leader of a new
POSIX process group. When that process exits or its timeout expires, the
checker sends SIGKILL to the whole group, so helper processes it started, such
as a linker launched by GHC, cannot keep running or hold its output pipes open.
A process that deliberately leaves the group, for example by starting a new
session, escapes this cleanup. The earlier Windows implementation, which used
Windows process jobs instead, is preserved as the git tag `windows-validator`.
The process groups and timeout are cleanup mechanisms, not a security sandbox:
compilation has no OS-enforced filesystem, network, memory, or CPU isolation.
Therefore the caller must put the checker in an external sandbox before
compiling hostile input. Acceptance means only that parsing, imports, type
checking, and the stated restrictions passed; it does not prove linking,
termination, or correct behavior.

Library versions are already fixed by the index state in `cabal.project`
(Section 4.2). When strategies are frozen, the tournament process will also
select and record the compiler, rebuild the project, revalidate every frozen
submission, and archive the Cabal plan and software versions. During strategy
development the checker instead verifies
that Cabal's selected compiler matches the one that built the checker and uses
that build's exact public package unit.

## 30. Development Baseline Command

The adopted command is:

```text
cabal run osgt -- baselines PATH [--include-matches]
```

It always emits one JSON object and always runs the complete
`development` registry described in Section 9. There is no `--json` flag,
human-output mode, baseline selector, or option for changing repetitions,
randomness, depth, or limits. The fixed submission-compilation timeout is 30
seconds, as is the timeout for each runner compiler or linker invocation. Each
match has a fixed 3-second wall-clock timeout (5 seconds until 2026-12-03; see
Section 15), each final bot run the fixed simulate-call limit of Section 8.6,
and each match process the 256 MB heap cap of Section 8.7.

The validation and baseline-build paths share one source-preparation preflight:
the `.hs` requirement, 1 MiB limit, UTF-8 decoding, literal `{-#` rejection,
toolchain discovery, and restricted package setup cannot drift between the two
commands. `validate` then uses `-fno-code`. `baselines` instead performs one
machine-code compilation under the same Haskell 2010, Safe Haskell, package
trust, diagnostic, and exposed-package restrictions. Machine-code compilation
includes parsing, import checking, type checking, and the generated wrapper's
`Submission.submission :: GameAPI.Bot` check, so `baselines` does not invoke a
separate validation compilation or depend on state from an earlier `validate`
call. In this sense, the validation checks are a strict subset of the baseline
build.

After the submission object and interface have been produced, the command
removes the copied `Submission.hs` and the generated type-check wrapper. Only then
does it copy the repository-controlled runner source from the project root
located relative to the executable into the temporary directory and expose the private runner
package while compiling it. Neither the caller's working directory nor the
submission path can select that source. GHC therefore cannot recompile the
submission with the runner's broader package access; it can only link the
already restricted interface and object. The submission is compiled once for
the entire suite.

The command starts a fresh child process of that executable for each of the 70
planned matches. The child performs the submission's run and then the
baseline's run with `Match.runFinalBot`, so it can report which run went over
the simulate-call limit or the memory limit. A compilation or link failure
stops the command before any match runs. A protocol, runtime,
simulate-call-limit, memory-limit, or timeout failure of one match does not
stop the suite; the next match runs (Section 15). Every failure is reported
distinctly with its phase and, for a match, its baseline, repetition, and match
ID, while the aggregates and researcher-requested records of all completed
matches remain in the response. No failure is converted to an action or score.

This command is a development facility, not the completed hostile-code
sandbox. Process groups make timeouts and child-process cleanup reliable for
processes that stay in their group, and the heap cap bounds each bot run's
memory, but they do not supply filesystem, network, or CPU isolation, and the
compiler has no memory cap. The caller must
place the entire compile-and-run command in an external sandbox for hostile
submissions. Later operating-system sandboxing should wrap the existing
compiler and per-match process boundaries without changing the baseline or JSON
contracts.

## 31. Tournament Command

The adopted command is:

```text
cabal run osgt -- tournament CONFIG --seeds-file PATH --output-dir DIRECTORY
```

It plays one round-robin among the strategies listed in a JSON configuration
and writes its results to a new output directory. The README gives the file
formats in full. The adopted rules are listed below.

**Participants and pairings.** By default only the configured strategies
play. The held-out reference strategies of Section 10 never take part; the
development baselines take part when `include_baselines` is true (see
"Development baselines as entrants" below). Each pair of different entrants
plays `repetitions_per_pair` matches. When `include_self_play` is true, each
entrant also plays that many matches against its own copy. The project specification recommends `false`
for the tournament, because no entrant plays against itself in a real
competition. Same-model play still happens: strategies from different runs of
one model meet as different entrants. (This section earlier recommended
`true`, as a test of cooperation with an exact copy.) Bots cannot observe
their position (Section 9), so each pair appears once. The entrant that comes
first plays A: the strategies in configuration order, then the baselines.

**Configuration.** The configuration must state every setting that affects
matches or scores: the repetitions per pair, the simulation stop probability as
an exact fraction, the simulate-call limit per run (`simulate_call_limit`, at
least 1), self-play, whether the development baselines enter
(`include_baselines`), the per-run time limit, and the per-run heap cap
(`run_memory_limit_megabytes`, at least 32; Section 8.7). It has no defaults and
rejects unknown fields. Strategy IDs must be unique, may not begin with
`baseline-`, and relative paths are read from the configuration file's
directory.

**Development baselines as entrants.** Added 2026-12-04 at the researcher's
request. The generation prompt (in the other repository) tells models that the
other entrants are strategies "written by AI models, plus some other
programs", but the first full tournament, 100 generated strategies in the
other repository's `tournaments/003`, had no other programs. There, 13 of 20
claude-sonnet-5-5 strategies probed for unconditional cooperators or for
exploiters, could only misfire, and took the bottom ranks. The option lets
that tournament be repeated with programs that such probes were built for.

- `include_baselines` is a required boolean, like every other setting, and
  the summary's settings record it. A command-line flag was not used, because
  the configuration must fix every setting that affects matches.
- When it is true, the seven baselines of `Baselines.baselines`, the ones the
  `baselines` command plays, enter after the strategies, in that list's
  order, with IDs `baseline-` plus the baseline's name. Strategy IDs may not
  use that prefix, so an ID alone tells a baseline from a strategy. The
  summary lists the baseline IDs; their code is identified by the commit
  (Section 17.5), not by a source hash.
- Baselines are ordinary entrants: they play every strategy and each other,
  follow the self-play setting, and run in child processes under the same
  time, memory, and call limits and the same failure rule. The generated
  runner takes them from the private runner package, after the submissions.
- The matches among the strategies come first, exactly as without baselines,
  and the matches that involve a baseline follow, so the strategies' own
  matches keep their match IDs. Their seeds come from their entrants' IDs
  (Section 34), so with the same seeds file a run with baselines repeats every
  match of the run without them. The difference between the two runs is then
  only the added matches. (Until Section 34, this order was what kept the
  seeds unchanged.)

What the option measures differs from the held-out evaluation of Section 10.
The models saw these baselines' source during development, and the prompt
says "The baselines are simple test opponents, not the tournament entrants."
A tournament with them rewards strategies tuned to known opponents, which
Section 10 exists to prevent. Whether a run with baselines should count as a
main result is a research decision; the option itself is off unless the
configuration turns it on.

**Match list.** Match IDs run from 1 in pair order and then repetition order,
with the pairs of strategies before the pairs that include a baseline, so the
list depends only on the configuration. The IDs only name matches in the logs:
a match's seeds come from its key (Section 34). The command writes the list to
`match-list.jsonl` before compiling anything. The rules of Section 17 still
apply: generate the master seeds after the configuration is final, and never
reuse them for other matches.

**Compilation.** Every strategy is compiled once to object code under the
restrictions of Section 29. All submissions declare `module Submission`, so
each is compiled as its own package unit, `osgt-submission-sK`, where K is
its zero-based position in the configuration. Their symbols therefore differ,
and one runner can link all of them. The units are registered in a scratch
package database. A generated `Main` imports each unit's `Submission` by
package name and passes the bots to `TournamentChild.runTournamentChild`. As
in Section 30, the submitted source and the type-check wrapper are removed
before the runner is compiled with access to the private runner package.
Generated code names strategies only by position. If any strategy fails to
compile, no match is played. The status is then `compile_error`, the exit
code is 1, and the configuration must change, which changes the match list.

**Execution.** Matches run one at a time. For each match, the parent derives
each position's run setup with `Match.tournamentRunSetup` from the match's key
(Section 34): the stop probability, the simulate-call limit, and that
position's stop seed and bot seed. `runMatchWith` plays a match in one process
from the same setups. The parent then performs the two final bot runs in
separate fresh child processes. On standard input it sends each child only
that run's acting and opposing positions and its setup, as one
`OSGT_RUN_REQUEST_V3` line that `TournamentChild` both writes and reads. The
child answers with one `OSGT_RUN_V3` line that also reports the run's
simulate calls. The generated runner is linked with the configured heap cap
(Section 8.7). No child process holds a master seed,
and no derived seed appears in a process argument list. Both `runMatch` and
the child call `Match.runFinalBot`, so splitting a match into two processes
gives the same actions. A core test checks this, and the integration test
checks each child's stops against the seeds file.

Each run has its own wall-clock limit of `run_timeout_seconds`, which includes
process start-up. Separate processes give a failure to one run while the other
run still produces its action, which the scoring rule needs. For the same pair
of bots, a per-run limit of three seconds or more is never stricter than the
development suite's three-second limit per match.

**Failures.** A run that throws an exception is `error`. This includes an
exception raised by a bot it simulated, because `simulate` does not catch
exceptions. A run that starts more simulate calls than `simulate_call_limit`
allows is `simulation_limit`; the count includes calls made by the bots it
simulated. A run whose heap goes over the cap, or whose stack overflows, is
`memory_limit`; so is a child that exits with GHC's heap-exhaustion code 251
before it can report. A run that exceeds its time limit is `timeout`. A child that exits
abnormally without a response is `crashed`. Before the first match, the
command checks that the runner refuses a malformed request correctly, so a
later abnormal exit can be attributed to the bot run. A malformed runner
response, or any other failure of the tournament itself, stops play. That
failure gets status `error` and exit code 2 and is never scored.

**Scoring.** A failed run is scored as if the bot had played `D`. With
Prisoner's Dilemma payoffs, no bot gains by failing, because a failure scores
exactly like `D`. No bot gains by making its opponent's run fail, because an
opponent's `D` never pays more than its `C`. Each row of `matches.jsonl` keeps
the failure visible through `status_x`, a null `action_x`, and
`failure_detail_x`, beside `scored_action_x` and `payoff_x`. `simulate_calls_x`
records the run's simulate calls when the child reported them: for a
completed run, and for `simulation_limit`, where it is the limit plus one.

A strategy's total payoff adds up its payoff from every match. In a match
against its own copy, it receives the mean of the two positions' payoffs, so
its copy counts as one opponent. The summary also reports the mean payoff per
match and counts of runs by outcome.

One alternative was considered for later: `simulate` could catch exceptions
and return a distinguishable result, and a failed final run could then score
0. It was not adopted, because it changes the strategy API and the scoring
rule at the same time.

**Records.** `summary.json`, which the command also prints, records the
status, the compiler, the randomness format version (Section 17.2), the
settings, each strategy's configured path, source SHA-256, and compile
result, and the IDs of any baselines that entered. It does not record git commits or the Cabal plan. Archive those
separately as Section 17.5 requires. Running the same configuration with the
same seeds and software repeats every stop decision and action, except for
runs that finish close to their wall-clock limit.

**Limitations.** The command imposes no CPU limit and caps memory only for bot
runs, not for the compiler. Wall-clock timing depends on machine load, which
running one process at a time reduces.
It cannot run matches in parallel or resume an interrupted tournament. As with Section 30, run the
whole command in an external sandbox for untrusted submissions.

## 32. Prompt Files for Models

Adopted 2026-11-20. The generation loop in the other repository builds the
prompt, but what models learn about the submission format, the API, and the
runner's limits is owned here. The team asked for a command that lists those
files so the loop can append them to its prompt.

`cabal run osgt -- prompt` prints the absolute paths of the model-facing
files, one per line and in prompt order. It takes no options, and any
argument is a usage error (exit 2). The files come from the checker's own
repository, located from its executable as the validator does, never from
the caller's directory:

- `prompt/api.md`: the submission file rules, how simulation and the call
  budget work, what makes a run fail and how a failure scores, that repeated
  baseline runs give the same results, the API signatures, and examples;
- `prompt/Baselines.hs`: `core/Baselines.hs` without comments. The comments
  cite literature, which the team keeps out of the prompt, and describe the
  runner.

Choices in the wording of `api.md`, made with the researcher:

- The stop probability, the call budget, the memory cap, and the time limit
  are described, but their values are not stated (Section 15). The text says
  the tournament may use different values from the baseline runs.
- It does not say that only "final" actions are scored. That wording treats
  a strategy and a simulated copy of it as different players, which
  misrepresents the logic.
- Shared randomness is described only by its consequence: a simulation and
  the real match use different random seeds, so simulations agree with real
  behavior only on average. How the generator is passed along is an
  implementation detail and is left out.
- A paragraph saying that strategies which simulate several times "branch"
  was dropped as obscure, and false for simulations of bots that do not
  simulate. The budget's description already says that calls made by
  simulated strategies count.
- Each example shows one function and is not a strategy, so that examples do
  not steer models toward particular constructions.
- Rules that belong to the generation loop, such as the requirement that an
  entry pass `baselines`, and the statuses in the baselines report, are left
  to the loop's own prompt.
- Added 2026-12-03: a "Baseline runs" section says that each baseline run
  replays the same matches with the same random values, so testing an
  unchanged strategy again gives the same results, except for a match that
  comes close to the time limit, and that the tournament uses different
  random values. The development seeds and match IDs are fixed (Section 9),
  and models get only a few baseline runs: one pilot run spent the third of
  its five on an unchanged file "to check consistency". The text states the
  consequence, not the seeds. Repeatability is a property of the development
  suite, which this repository owns, so it is stated here rather than left to
  the loop's prompt.

The validation tests keep the files consistent with the code. They wrap every
example in a minimal submission and require the validator to accept it. They
compile one binding per documented signature against `GameAPI`. They require
`prompt/Baselines.hs` to equal `core/Baselines.hs` with comment lines removed
and runs of empty lines squeezed. They fail if either file states the
development stop probability, call limit, memory cap, or time limit.

## 33. Head-to-Head Command

Adopted 2026-12-04 at the researcher's request. The generation repository
plans a loop in which a model writes a strategy meant to exploit a strong
strategy from an earlier tournament, and the model needs to test against that
one opponent. The adopted command is:

```text
cabal run osgt -- match SUBMISSION OPPONENT [--include-matches]
```

`tournament` can already play two strategies against each other, but it needs
a configuration file, a seeds file, and a new output directory, and its
summary states the stop probability and the limits, so it cannot be given to
a model. `match` takes the two files and prints one JSON object, like
`baselines`.

**Roles.** The first file is the submission, the strategy being developed,
and plays A. The second is the opponent and plays B. Bots cannot observe their
position (Section 9), so the order matters only for the report.

**Settings.** The development values, chosen by the researcher on 2026-12-04:
the stop probability 1/5 and the simulate-call limit of Section 8.6, the 256 MB
heap cap of Section 8.7, and the 3-second wall-clock limit of Section 15. Each
final bot run has its own process here, so the 3 seconds apply to each run,
where `baselines` applies them to a whole match. The report states none of
these values (Section 15), and no option changes them or the number of
matches, which is ten, as for each baseline.

**Seeds and match IDs.** The public development seeds of Section 9, with match
IDs 1001 to 1010. The baseline suite numbers its matches from 1, ten per
baseline, so the two commands never share a match ID and never replay each
other's random values. An unchanged pair gets the same results on every call.
That makes feedback stable, but ten fixed draws can be fitted. For example, a
strategy could defect only when its own first `uniform` draw equals one of the
values its real runs draw, which repeated calls can reveal. When the opponent
simulates it, that draw comes from the opponent's random stream, so the
opponent sees cooperation; the strategy then wins all ten matches but plays as
a plain mirror on fresh seeds. Keeping the best of many variants on the same
ten draws has a weaker version of this effect without any intent. The command
is therefore for development only. A finding that one strategy exploits
another should come from `tournament` with the two strategies, fresh secret
seeds, the tournament's settings, and many repetitions.

**Execution.** The command uses the tournament's own functions (Section 31).
Both strategies are compiled as separate package units under Section 29's
restrictions and linked into one runner, and the two runs of each match happen
in separate child processes. Matches run one at a time. A malformed runner
response stops play with status `error`.

**Failures.** A failed run is scored as `D`, as in the tournament. In
`baselines`, by contrast, a failed match fails the suite. The rule there exists
for the tournament entry requirement (Section 15), which does not apply here,
while this command estimates play against one opponent. Failures stay visible:
each strategy's runs are counted by outcome, and `failures` groups the failed
runs by strategy, status, and diagnostics. The status is `ok` once all ten
matches are played. A strategy that does not compile gives `compile_error`
(exit 1), and any other failure gives `error` (exit 2).

**What the report shows about the opponent.** Whether the model may read the
opponent's code is a decision for the generation loop's prompt (the
researcher, 2026-12-04), so the command must also work when it may not. The
opponent's runs therefore report only their status, never exception text or
crash output, which could quote its code. The submission's runs keep theirs,
because the model needs them to fix its strategy. Two gaps remain. First, an
exception raised by the opponent's code inside one of the submission's
simulations fails the submission's run, and its text then appears there.
Second, an opponent that does not compile shows its compiler messages, but a
strategy that has already played in a tournament compiles, so this happens
only when the wrong file is given. With `--include-matches`, simulate-call counts
appear only for completed runs, because a run over the limit would report the
limit plus one. No runtimes appear, because a timed-out run's runtime would
show the time limit.

The tests play the fair fixture against the defect fixture and check every
action against stop decisions computed from the development seeds and
IDs 1001 to 1010. They also check that a second call repeats the report
exactly, that failed runs score as `D`, and that the opponent's exception
text and the development values stay out of the output.

## 34. Tournament Seeds from Match Keys, and Shared Seeds

Adopted 2026-12-04 at the researcher's request, in two parts that change the
same derivation.

**Seeds from match keys.** Until now the tournament flattened its matches into
one list, numbered them, and derived each match's seeds from its number
(Section 17). The list's order therefore decided every match's random values.
The researcher found this "loose", and it showed in three places. Inserting or
reordering a strategy in the configuration changed the seeds of pairs that had
not changed. `include_baselines` had to list the strategies' pairs first only to
keep their seeds (Section 31). The development suite and the `match` command
stay apart only through number ranges (1--70 and 1001--1010).

A tournament match is now identified by its key: the IDs of its two entrants,
as the configuration names them, and its repetition (`TournamentSeeds.MatchKey`).
Each final bot run's stop seed and bot seed are HMAC-SHA256 under the depth and
bot master seeds, over this message:

- the label `osgt/tournament-stop/v1` or `osgt/tournament-bot/v1`;
- the two entrant IDs, sorted by code point, each as its UTF-8 length in eight
  big-endian bytes followed by its UTF-8 bytes;
- the repetition, in eight big-endian bytes;
- one byte, 0 when the run's acting entrant has the first sorted ID and 1
  otherwise; in a match against its own copy, player A counts as first.

The lengths make the encoding unambiguous. Sorting makes a run's seeds
independent of which entrant is player A, so listing the strategies in another
order changes no run, only match IDs and positions. Adding entrants changes no
existing match, and a configuration with a subset of the strategies repeats
exactly their matches. Renaming an entrant gives its matches new random values.
Match IDs remain, as row numbers in `match-list.jsonl` and `matches.jsonl`
and in failure reports, because the other repository's notebook reads them.
The match order is unchanged.

The researcher asked whether the generator should instead be "advanced
roundwise or matchwise". It is still derived, not advanced. If a repetition
continued the previous one's generator, its values would depend on how many
values earlier matches consumed, which depends on the bots. One bot's extra
simulate calls would then change later matches between other bots. A match
could no longer be replayed alone, and each child process would have to send
its generator state back to the parent. With derivation, the hierarchy
"tournament, pair, repetition, run" is simply the key.

The development suite and `match` keep the numbered rule of Section 17 and
their development seeds. Their results, which models see, do not change.

**Shared seeds.** The researcher wants to identify strategies that play in
exactly the same way, for example two generation runs that produced the same
algorithm in different code. With independent seeds such strategies still get
different records, because each of their matches draws different values. Their
records are equal only in distribution, which ten repetitions cannot
establish. The required configuration field `shared_seeds` therefore selects a
second rule, under the labels `osgt/shared-stop/v1` and `osgt/shared-bot/v1`,
whose message is the label followed only by the repetition. Every run of one
repetition then gets the same seeds, whatever its pair or position.

- The seeds vary by repetition, rather than one set serving every match. With
  one set, the repetitions of a pair would be exact copies and add nothing;
  with one set per repetition, two strategies must agree under each
  repetition's different values.
- Position is left out of the message. With seeds per position, a strategy
  listed between two others plays A against one and B against the other, and
  the two could not be compared against it. The alternative was to keep seeds
  per position and play every pair in both orders. That keeps the two runs of a
  match independent but doubles the matches. For identification it was not
  worth the cost.
- The cost is that both runs of a match draw the same values. Two bots that
  randomize the same way then always choose the same action, and an entrant's
  luck in a repetition is the same against every opponent. For this reason
  the researcher had argued against shared seeds for scoring earlier the same
  day. The scores of a run with shared seeds are therefore not tournament
  results. Such a run is a diagnostic beside the tournament with independent
  seeds, never a replacement for it.

With shared seeds, `summary.json` lists `identical_play_groups`, computed by
`Tournament.identicalPlayGroups`. Two entrants belong together when swapping
them changes no run's status, returned action, or simulate calls: against every
other entrant in both directions and in every repetition, against each other,
and against their own copies with self-play. Simulate-call counts make the test
sharp. An extra simulate call, even one whose result is unused, shifts which
later calls stop, so it counts as playing differently. Failure text is not
compared, because an exception's text names the strategy's package unit, nor
are a crash's exit code and error output. Swaps compose, so belonging together
is an equivalence, and the groups are its classes. They are computed only for a
completed tournament, and they are null otherwise. A difference proves that two
entrants play differently. Equal records show only that no difference appeared
against these opponents and these values. More repetitions and
`include_baselines` strengthen the test, and baselines also reveal a strategy
that plays exactly like a baseline the models saw. Runs that end near their
time limit may still differ.

**Code version.** Every tournament seed changed. Tournaments run with earlier
code, such as the researcher's run of 2026-11-27 and the other repository's
tournaments 001--003, can be repeated only with that code. The randomness
format stays `v2` until the design is settled (Section 17.5). The summary
therefore records `code_version`, the git commit of the repository whose
`osgt` build ran the tournament, and whether its tracked files had
uncommitted changes. When git cannot say, for example in a copy without its
repository, the field is null and the tournament runs as usual.

**Tests.** Known-answer vectors for both rules, computed independently with
Python's `hmac`, `hashlib`, and `struct` from the byte layout above. Core tests
check:

- that a tournament match played through `runMatchWith` equals its separate
  runs;
- that listing the entrants the other way round only swaps the positions;
- that copies of a bot play identically under shared seeds and not under
  independent ones;
- the grouping rules, including failure text, self-play, and later
  repetitions.

Integration tests check:

- each child's stops against the seeds file under both rules;
- that reversing the configuration's strategy order changes no run;
- that a fixture listed twice under different IDs forms the only group;
- that the field is required;
- the shape of `code_version`.

The round-robin test now uses three repetitions. Under the test seeds, only
the third repetition's run of the fair fixture against defect stops at its
first call, and the test needs both outcomes.
