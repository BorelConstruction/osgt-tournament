# Project intent: Can LLMs use open-source game theory to cooperate?

This brief records the plan's research intent and proposed work. Implementation
choices remain open where the plan leaves them open. Later agreed decisions
should be recorded alongside this brief.

## Research question and motivation

The project asks whether current LLMs can produce programs that cooperate by
conditioning their behavior on an opponent's decision procedure. The intended
setting gives a submitted strategy the ability to simulate its opponent while
withholding the ability to inspect the opponent's source code.

Contracts, reputation, and trusted third parties can support cooperation, but
the infrastructure they require may be absent or too slow for some interactions
between autonomous agents. Open-source game theory could provide an additional
way to obtain cooperation. This project investigates the capability empirically
by asking LLMs to write strategies and running those strategies in a tournament.

Models should receive enough development support to produce high-quality
strategies. The evaluation should help measure present capabilities and provide
a reusable way to examine future model releases.

## Intended outputs

The main outputs are an **open evaluation suite** and a **report** explaining
the results.

The plan provides a minimum deliverable and leaves room for extensions motivated
by interesting findings. Developing the researchers' skills and maintaining
their understanding of the work are also explicit goals.

## Division between repositories

| Repository | Language | Responsibility |
| --- | --- | --- |
| Tournament repository — this repository | Haskell | Validate strategies, support development against baselines, execute the final tournament, and produce results and reports. |
| Strategy-generation repository | Python | Prompt LLMs to produce Haskell strategies, manage development loops and model calls, and record generation settings and outputs. |

The tournament repository should be a contained tool with commands callable from
the command line. The plan gives `validate <file>` and `baselines <file>` as
examples: the former checks that submitted strategies compile and conform to
the specification; the latter runs them against a baseline set. These names
illustrate the intended capabilities; the final command syntax is to be chosen.

The strategy-generation repository uses these capabilities to let models test
their strategies, inspect feedback, and revise their code. The strategy format,
available interface, and command inputs and outputs therefore need a documented
agreement between the repositories.

## Tournament repository responsibilities

Provide a strategy specification and a way to check submissions against it.
Select and implement baseline strategies that can be used during development,
and expose a way to run a submission against them.

Design the execution environment, including simulation support, resource
limits, and sandboxing. Enforce the intended restriction on opponent access.
Investigate whether and how to pass random numbers to strategies, drawing on
*Characterising Simulation-Based Program Equilibria*.

Choose how the final tournament is run and how its results are logged and
reported. The recorded results should support the planned analysis of successful
strategies, model differences, and failure modes. The plan leaves the concrete
log format and tournament configuration to be designed.

## Strategy generation and experimental workflow

The Python repository will choose prompts and an agent scaffold. The plan names
mini-SWE-agent as a likely candidate. It should let a model generate Haskell
strategy code, use the tournament tools to test it, receive feedback, and iterate.

The generation setup should pin configurations and keep useful logs. Each
coding agent should have an environment granting the access it needs; the plan
suggests pre-installing dependencies and then disabling further installation as
one possible approach.

A small trial should estimate generation costs and reveal practical problems
before larger runs. The team will decide how many strategies to sample per
model and record relevant generation settings, including temperature, seeds,
and sample count.

## Decisions and remaining questions

The plan explicitly calls for design work on simulation versus time budgets,
sandboxing, randomness, and tournament execution. Implementing these goals also
requires settling the precise interface between the repositories.

| Area | Questions to resolve during design |
| --- | --- |
| Strategy interface | What does a submission contain? How are games, opponents, simulation requests, and returned actions represented? |
| Execution limits | A geometrically sampled nesting-depth cap is adopted below; general CPU, memory, wall-clock, and total-call limits remain open. |
| Sandboxing | How is the intended access restriction enforced for submitted strategies? [AK: since bots are passed as compiled programs, this is up to the strategy-generating library.] |
| Randomness | Depth sampling and per-bot streams are fixed below; any additional random inputs remain open. |
| Tournament and feedback | Which baselines, pairing rules, repetitions, scoring rules, and result formats are used? |

This table distinguishes adopted choices from the remaining design work. The
presence of a method in the reading list does not by itself establish that
method as the tournament's execution semantics.

## Current implementation decisions

The current tournament core uses an abstract `Bot` whose submitted strategy is
an ordinary Haskell function returning an abstract `StrategyM Action`.
`StrategyM` operations execute directly in a trusted runtime context; there is
no public instruction tree or separate plan interpreter. The approved public
operations are documented in `README.md`.

Each `runMatch` invocation samples one shared maximum simulation-nesting depth
`D` before executing either bot. Researchers configure an exact `Rational` stop
probability `p`, with `0 < p <= 1`, and the runner samples the untruncated
`Integer` distribution
`P(D = k) = p * (1 - p)^k` for non-negative integers `k`. The two top-level
executions receive the same sampled depth. A child receives one less depth while
its caller later resumes at its original depth, so sequential sibling
simulations do not consume a total-call budget.

Depth sampling has a dedicated configured seed, separate from the independently
configured bot seeds. Reusing an identical match configuration deterministically
replays the sampled depth and bot behavior; tournament orchestration uses a
distinct depth seed for each independent match. `MatchResult` records the
sampled depth. Within each top-level execution, one runner-owned SplitMix64
stream is threaded depth-first through simulations. Runtime failures propagate
rather than becoming actions or scores, and payoffs use only the two top-level
returned actions.

Example submissions are compiled in Safe Haskell mode in a component that can
depend only on the public API. This demonstrates the intended compile-and-link
boundary, but controlled admission, hostile-code sandboxing, and general
CPU, memory, and wall-clock limits are still unimplemented research decisions.

## Analysis questions

The report should investigate why particular strategies succeed and identify
interesting failure modes. It should examine the tendencies of different
models, including attempts at exploitation, and whether a model's strategies
perform better against strategies generated by the same model.

It should also examine whether generated strategies reproduce known mechanisms
from the literature or produce different constructions. Tournament outcomes
and inspection of the submitted programs should together inform these findings.

## Working approach and possible extensions

Researchers should direct their coding assistants and understand the resulting
code well enough to explain any function in the repository.

Possible extensions include a public tournament with human submissions,
additional games such as Chicken or the Trust Game, games with more than two
players, iterated games, and reinforcement learning to improve model capability.
These are optional directions beyond the initial evaluation.

## Reading identified in the project plan

The plan's suggested reading is:

1. Caspar Oesterheld, [*Robust program equilibrium*](https://doi.org/10.1007/s11238-018-9679-3).
2. Emery Cooper, Caspar Oesterheld, and Vincent Conitzer, [*Characterising Simulation-Based Program Equilibria*](https://arxiv.org/abs/2412.14570).
3. Swadesh Sistla and Max Kleiman-Weiner, [*Evaluating LLMs in Open-Source Games*](https://arxiv.org/abs/2512.00371).
4. [*2014 iterated prisoner's dilemma tournament results*](https://www.lesswrong.com/posts/Q8NHPhhELtMecRLQF/2014-iterated-prisoner-s-dilemma-tournament-results) and the associated [tournament repository](https://github.com/pdtournament/pdtournament).
