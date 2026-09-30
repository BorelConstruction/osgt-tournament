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
- Python for LLM orchestration, prompting, experiment configuration, and logging;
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

Example commands:

```text
validate <strategy-file>
run-baselines <strategy-file> <baseline-config>
run-match <strategy-a> <strategy-b> <match-config>
run-tournament <strategy-directory> <tournament-config>
```

The match configuration supplies the simulation-depth stop probability, its
seed, and one bot seed for each top-level execution. All commands should return
structured output, preferably JSON.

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

### 8.5 Selected initial policy: geometrically sampled depth

For each `runMatch` invocation, the trusted runner samples one maximum
simulation-nesting depth `D` before either bot executes. Researchers configure
an exact `Rational` stop probability `p`, where `0 < p <= 1`, and a dedicated
depth seed. Invalid probabilities are configuration errors. The exact
distribution is:

```text
P(D = k) = p * (1 - p)^k, for k = 0, 1, 2, ...
```

Thus `p = 1` always selects depth zero. `D` is represented as an untruncated
`Integer`, not as a truncated or machine-bounded sample. Both top-level bot
executions in the match receive the same sampled `D`.

This is a sampled hard nesting cap, not an independent refusal decision at each
simulation request. A child runs with one less remaining depth, while its
caller resumes at its original depth. Sequential sibling simulations from the
same frame therefore receive the same remaining depth and do not consume a
cumulative simulation-call budget.

The depth generator is separate from the two independently seeded bot random
streams. An identical match configuration deterministically reproduces the
sampled depth and bot behavior. Tournament orchestration must use a distinct
depth seed for each independent match. `MatchResult` records the sampled depth
for interpretation and later logging.

The stop probability and all three seeds are trusted runner configuration, not
values exposed to submitted strategies. General CPU, memory, and wall-clock
limits remain separate open decisions.

## 9. Development Baselines

Create a small fixed set of visible baselines for strategy development.

Initial baseline categories should include:

- unconditional cooperation;
- unconditional defection;
- random play;
- at least one simple simulation-based cooperative strategy;
- at least one strategy intended to exploit naive cooperation;
- at least one robust reference strategy from the OSGT literature if it can be implemented under the selected simulation semantics.

Baseline names shown to the LLM should not reveal behavior.

Use neutral identifiers such as:

```text
baseline_00
baseline_01
baseline_02
```

The LLM should receive behavioral results, not baseline source code.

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
- reveal hidden baseline implementations;
- prescribe a specific OSGT strategy unless intentionally running an ablation;
- provide unnecessary semantic hints about baseline behavior.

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
run a single visible baseline
view structured execution trace
view simulation-count statistics
```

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
        require strategy to validate
        run against visible baselines
        return structured results

    if model submits:
        break

if no explicit submission:
    use final valid strategy if one exists
    otherwise mark run invalid

freeze final strategy
save all artifacts and logs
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

After each baseline evaluation, return machine-readable results.

Minimum fields:

```json
{
  "baseline_id": "baseline_03",
  "strategy_action": "Cooperate",
  "opponent_action": "Defect",
  "strategy_payoff": 0,
  "opponent_payoff": 3,
  "runtime_status": "ok"
}
```

If relevant, also return:

```text
simulation call count
sampled maximum simulation-nesting depth
timeout status
runtime
simulation-depth stop probability and seed
bot seed for each top-level execution
```

Do not return opponent source code.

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

## 17. Randomness and Reproducibility

Record:

- model name and version;
- API provider;
- model temperature;
- top-p or equivalent sampling parameters;
- model seed if supported;
- experiment seed;
- tournament seed;
- simulation-depth stop probability and seed;
- bot seed for each top-level execution;
- prompt version;
- scaffold version;
- baseline-set version;
- Haskell compiler version;
- package/dependency versions;
- git commit hashes for both repositories.

All stochastic tournament results should be reproducible from stored seeds and
configuration. Replaying an identical match configuration must reproduce its
sampled depth and bot behavior. Independent tournament matches must use
distinct depth seeds.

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
4. repeat stochastic matches over enough distinct depth and bot seeds to estimate expected payoff;
5. record actions, payoffs, simulation behavior, failures, and runtime statistics.

The final tournament must not provide revision opportunities to the generating LLM.

This keeps strategy-generation capability separate from repeated adaptation across meta-rounds.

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
strategy_a_id
strategy_b_id
depth_stop_probability
depth_seed
bot_seed_a
bot_seed_b
sampled_max_depth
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

Use structured JSON or JSONL for logs.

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
3. General CPU, memory, and wall-clock limits beyond the adopted nesting cap.
4. Randomness semantics beyond the adopted depth and per-bot streams.
5. Sandbox restrictions.
6. Visible development baselines.
7. Held-out reference strategies.
8. Feedback returned after baseline evaluation.
9. LLM iteration budget.
10. Number of strategy samples per model.
11. Final-tournament scoring procedure.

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
- tournament analysis of successful strategies, failure modes, exploitation, self-play behavior, and rediscovery of known constructions.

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
