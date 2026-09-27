# OSGT Tournament Core

This repository contains the first executable Haskell core for the SPAR
open-source game theory tournament. It currently implements one-shot Prisoner's
Dilemma actions and payoffs, the request-based strategy API, deterministic
rational coin sampling, and a fixed-depth simulation interpreter.

Run the example and focused checks with Cabal:

```text
cabal v2-run osgt-example
cabal v2-test
```

## Strategy import boundary

Submitted strategies import `GameAPI`, which exposes `Action(..)`, the opaque
`Bot` and `Plan` types, and only the `bot`, `finish`, `coin`, and `simulate`
constructors. The Cabal package's public library exposes only `GameAPI`.
`Game`, `Strategy`, `Randomness`, and `Simulation` live in the private
`runner-internal` sublibrary, which only trusted components in this package can
depend on.

An eventual admission tool must compile each submission as a separate,
controlled package or component that depends only on the public library and has
no internal source directories or submitter-controlled Cabal configuration.
This package boundary hides constructors and the interpreter during ordinary
compilation; it is not a complete sandbox. By itself it does not prevent source
file access, unsafe features, arbitrary I/O, subprocesses, network access, or
resource exhaustion.

## Provisional execution choices

- The trusted runner supplies a non-negative simulation-depth cap.
- A `Simulate` request at depth zero receives `Nothing` without running its
  target. Otherwise its child runs at one less depth, and its continuation
  resumes at the caller's original depth.
- One runner-owned generator is threaded depth-first through child simulations
  and continuations. SplitMix64 supplies stable seeded words, and rejection
  sampling implements exact `Rational` Bernoulli probabilities without modulo
  bias. Probabilities zero and one do not advance the generator.
- Final actions and operation results are evaluated in request order. Runtime
  errors propagate rather than being converted into game actions.

The fixed cap is an interpreter convention, not part of `Bot` or `Plan`.
Geometric cap sampling, general computation/time limits, admission sandboxing,
the tournament CLI, and generation-pipeline integration remain future work.
