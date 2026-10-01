# Instructions for coding agents

## Read the project context

Read [PROJECT_INTENT.md](PROJECT_INTENT.md) before starting work. It summarizes
the source project plan, including the division between the two repositories
and the questions that remain open. Read the README and relevant design notes
when those files exist. Use the current task and recorded project decisions to
determine what to implement.

When editing, 
do not contaminate PROJECT_INTENT.md with details. Those go to the specification \
file.

## Repository scope

This is the **Haskell tournament repository** for the SPAR project on whether
LLMs can use open-source game theory to cooperate. It supports strategy
validation, development against baselines, tournament execution, and reporting.
The separate **Python strategy-generation repository** prompts models and
manages their strategy-development loops.

The experimental setting permits submitted strategies to simulate opponents
through the provided interface, while preventing those strategies from
inspecting opponents' source code. Preserve this restriction when designing
and implementing the strategy interface and execution environment.

## Make deliberate, understandable changes

Keep changes focused and small enough for the researcher to review and explain.
Prefer explicit types, clear names, and straightforward functions. Explain
non-obvious behavior and its research purpose.

The project plan leaves important choices unresolved. In particular, it does
not settle execution limits, sandboxing, the randomness model, or the complete
strategy API. Identify choices that affect the experiment's meaning, explain
the relevant tradeoffs, and raise a blocking research decision with the user.
Use judgment for routine implementation choices and state material assumptions.
Record adopted design choices and their reasons in the project documentation.

Treat suggested tools, example commands, and possible extensions in the plan
according to their stated status. A cited paper supplies background; using its
specific mechanism requires an explicit project decision.

## Build, verify, and report

Discover build and test commands from the repository's actual configuration and
documentation. If setup is missing, establish only what the current task needs
and document the commands that work.

Run relevant checks for the behavior changed. Keep compilation errors, runtime
failures, and resource exhaustion distinguishable from successful game actions;
any mapping from failures to actions or scores should follow the agreed design.
Preserve enough configuration and logging to interpret and reproduce experiments.

When finishing a task, explain what changed, which checks ran, their results,
and any remaining limitations or unresolved decisions. Keep documentation
consistent with the implemented behavior.
