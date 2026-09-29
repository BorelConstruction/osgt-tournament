# OSGT Tournament Core

This repository contains the first executable Haskell core for the SPAR
open-source game theory tournament. It implements one-shot Prisoner's Dilemma
actions and payoffs, deterministic rational coin sampling, direct strategy
execution, fixed-depth opponent simulation, and a small two-bot match runner.

Run the linked submission example and focused checks with Cabal:

```text
cabal v2-run osgt-example
cabal v2-test
```

## Direct strategy API

Submitted modules import `GameAPI`. It exposes `Action(..)`, the abstract `Bot`
and `StrategyM` types, and the approved `bot`, `coin`, and `simulate`
operations. A strategy is ordinary Haskell written with `pure` and `do`
notation:

```haskell
submission :: Bot
submission = bot $ \opponent -> do
  observed <- simulate opponent submission
  case observed of
    Nothing -> pure C
    Just action -> pure action
```

There is no public instruction tree and no `Return`/`Coin`/`Simulate`
interpreter. `coin` and `simulate` execute through the private runtime when the
enclosing `StrategyM` computation runs. The constructors of `Bot` and
`StrategyM`, the execution environment, and functions that start computations
are not exported by `GameAPI`. There is no conversion from arbitrary `IO` to
`StrategyM`.

## Submission-to-match wiring

`SubmissionA` and `SubmissionB` in `submissions/` are separate Safe Haskell
modules. Each imports only `GameAPI` and exports a value named `submission` of
type `Bot`. The private `example-submissions` Cabal sublibrary compiles them
in `Safe` language mode and depends only on the public `osgt-tournament`
library.

The trusted `osgt-example` executable depends separately on
`example-submissions` and `runner-internal`. Its `Main` module imports the two
opaque `Bot` values and passes them to:

```haskell
runMatch :: MatchConfig -> Bot -> Bot -> IO MatchResult
```

Constructing a `Bot` with `bot` only packages its strategy function. Execution
starts in trusted code when `runMatch` invokes `runBot` for A against B, and
again with a separate seed for B against A. Only those two top-level returned
actions are passed to `Game.payoff`; actions obtained inside `simulate` are
information available to a strategy and are not scored directly.

The public library exposes only `GameAPI`. `Game`, `Strategy`, `Randomness`,
`Simulation`, and `Match` live in the private `runner-internal` sublibrary.
Thus the example submission component cannot import their constructors or
execution functions through its declared package dependencies.

This is a concrete compile-and-link boundary, not a complete hostile-submission
sandbox. A future admission tool still needs to create controlled external
components, reject submitter-controlled build flags and source paths, and
enforce filesystem, process, network, memory, and CPU or wall-clock limits.
Safe Haskell and the abstract API do not prevent pure nontermination, resource
exhaustion, or explicit runtime exceptions. No general submission loader or
admission validator is implemented yet.

## Provisional execution choices

- The trusted runner supplies a non-negative simulation-depth cap.
- A simulation at depth zero returns `Nothing` without running its target.
  Otherwise its child runs at one less depth. When the child finishes, the
  caller resumes with its original depth.
- An operation uses the execution environment in force when it runs. Moving a
  `StrategyM` operation into a counterfactual bot therefore does not retain an
  ancestor's larger simulation allowance.
- One runner-owned generator is threaded depth-first through child simulations
  and the resumed caller. SplitMix64 supplies stable seeded words, and rejection
  sampling implements exact `Rational` Bernoulli probabilities without modulo
  bias. Probabilities zero and one do not advance the generator.
- `runMatch` gives the two top-level executions independent configured seeds.
- Final actions and operation results are evaluated in execution order. Runtime
  errors propagate rather than being converted into game actions or scores.

The fixed depth cap is the only implemented execution limit. Geometric cap
sampling, general computation/time limits, admission sandboxing, the tournament
CLI, structured failure statuses, and generation-pipeline integration remain
future work.
