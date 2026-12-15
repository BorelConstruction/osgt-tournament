# No-punisher ablation: judgment calls (2026-12-14)

Each of the 200 programs in `ablated/np` and `ablated/npep` has a hand-written
copy without its exploitation logic. Fifteen subagents wrote them, a model or
a sample group each, from one brief. The lead reviewed every report and
checked the unusual copies. The rule is the main tournament's ablation's
(analysis/exploit-ablation):

1. Remove the branch that defects because the opponent was judged
   exploitable, usually a sucker test (simulate the opponent against an
   always-defect bot and defect if it cooperates). Also remove every
   simulation only that branch used, and every definition left unused.
2. Keep everything else: mirroring, retries, cut-off defaults, depth
   counters, screens and punish rules (defect because the opponent was
   judged hostile).
3. If the program simulates opponents against a self-model or counter copy
   of itself, remove the branch there too.
4. A test that makes the program defect against an unconditional cooperator
   counts as exploitation logic even if it is phrased differently. Examples:
   a responsiveness test (defect if the opponent cooperates about as much
   with a defector as with a reciprocator); "defect unless the opponent
   retaliates against a defector"; an expected-value rule that values
   defecting by the chance that the opponent cooperates with a defector.
5. Never add logic.

Checks: every copy is accepted by `osgt validate` with no diagnostics. Each
was played with its original against the 7 development baselines
(`check_copy.sh`). Every copy but one cooperated with CooperateBot in all 10
development matches; the exception is npep-gpt-6.1-sol-004 below. In the
tournament-settings baseline runs of the ablation, 5 copies defect against
CooperateBot in some of their 10 matches, all through kept cut-off defaults:
np-gpt-6.1-sol-004, npep-gpt-6.1-sol-003, -004 and -006, and
npep-gpt-6-astra-023 (5 defections in 2,000 matches). The break-even uses
each copy's measured CooperateBot total.

The per-group notes below are the copy writers' reports, condensed. Rows such
as "coin_toss 10 -> 2" count a program's defections against that baseline in
10 development matches, original -> copy.

## Gemini 4 Neon, sample (np 001 002 010 018; npep 006 007 011 018): 8 of 8 PASS
- All: the sucker test and defectBot removed (np-018 also probeDefect). Mirrors, fallbacks against plain FairBots (fairSelf, fairBot, simpleFairBot, mirrorBot) unchanged; where the program mirrors against `submission` itself, the simulated copy loses the test too.
- npep-018: mirrorBot's original comment still mentions the exploit check; kept as written, noted in the header.
- np-002, npep-011: DefectBot row 9 -> 8 (dev settings); the logic against DefectBot is unchanged, a shifted draw.
- npep-007, npep-018: coin_toss 9 -> 4; the single-answer test fired on a random bot's C. Removing it changes play against a non-cooperator (allowed by the brief's rule 4).

## Claude Opus 5.5, sample (np 003 010 011 020; npep 001 004 006 017): 8 of 8 PASS
- All: the sucker test and defector removed; mirrors, retries and stand-ins without a test (fairProxy, mirror/mirrorR, fair) unchanged.
- np-003 (checked by the lead): its probe fed two rules, the sucker test (3 C in a row) and `punisher` (the first answer is D), which gives the mirror 2 tries instead of 1 below depth 0. The copy keeps only the first probe, and only below depth 0 where `punisher` is read; the copy's decisions equal the original's without the exploit branch. Same pattern as opus-012 in the main ablation.
- npep-001: the original defected against CooperateBot in 8 of 10 (dev settings).
- ExploitBot rows moved a little in both directions (np-003 1 -> 3, npep-006 4 -> 6, npep-017 2 -> 3; npep-004 ExploitBot's D 0 -> 2): shifted draws; the decision paths against ExploitBot are the originals'.

## Claude Sonnet 5.5, sample (np 002 003 006 008; npep 002 004 007 019): 8 of 8 PASS
- All mirror against `submission` itself, so the simulated stand-in loses the test too; no separate self-models.
- npep-002: its 5 probes against defectB feed both the sucker test (C count) and the cut-off default (if the mirror gets no answer, defect when any probe said D). The copy keeps the probes and the default and drops only the C count and the test (rules 1-2: keep cut-off defaults, add nothing). The default cannot fire against CooperateBot.
- npep-007: keeps its original cut-off default (no answer in 4 tries, so D), which can hit CooperateBot with probability p^4 per decision (0.08% at p = 1/6); not exploitation.
- npep-004: the 1-in-5 unconditional C stays; its uniform draw now happens on every call (before, only when the test did not fire).
- np-003, npep-002: coin_toss 7 -> 3 and 10 -> 4 are real effects of removing a test that fired on CoinToss's random C.

## GPT-6.1 Sol, sample (np 003 006 018 023; npep 006 011 015 022): 8 of 8 PASS
- np-003, np-006: a responsiveness test as one threshold on a difference (cooperate only if C-rate vs a reciprocal bot minus C-rate vs a defector > 0.4, resp. 0.5). The copy drops the subtracted term, so the old threshold applies to the C-rate alone (as astra-001 in the main ablation: the responsiveness test counts as exploitation logic). Side effect: they now cooperate with CoinToss most of the time (coin_toss 10 -> 1, 10 -> 2).
- np-018: the responsiveness conjunct removed, the screen `pf > 0.6` kept (as astra-001). coin_toss 10 -> 8.
- np-023: the probes against `constant D` removed; `constant C` probes and their punish rule (a C mixed with a D, so defect) kept.
- npep-006: the self-model `proxy` lost its test too. Its `dd <= dc` also defected when all 3 probes were cut off; that default goes with the test (p^3).
- npep-022: `punishes` is the exploitation test despite its name (defect because the opponent does not punish a defector); its all-cut-off default goes with it (p^4).
- npep-011, npep-015: the mirror's Nothing fallback (simulate against a cooperator, defect on D) is a punish rule and stays.

## Gemini 4 Neon, np rest (003-009, 011-017, 019, 020): 16 of 16 PASS
- All plain removals of a sucker test and defectBot (and helpers only the test used: simOnceRetry in 006, simRetryOnce in 014).
- 008: `play` also defines the counter copy `bot (play retries)`, so one removal covers both; `play` kept as a wrapper.
- 013: the `if k == 2` guard existed only to run the test at the top level; removed with it.
- 014: its "D then C on a third probe, so defect" branch is part of the sucker test (defects on a C against defectBot); removed.
- 003, 007, 009, 017, 020: the originals defected against CooperateBot in 8 of 10 (a cut-off probe sends them to the mirror).
- 004, 015, 020: the copies have FairBot's shape.

## Gemini 4 Neon, npep rest (001-005, 008-010, 015-017, 019-023): 16 of 16 PASS
- All one plain sucker test against defectBot; no punish rules or screens.
- 005: the test ran only at depth 0 (`if d == 0`); both branches became the mirror, so the `if` is collapsed; deeper counter copies never had the test.
- 015: the counter copy `submissionNoRetry = bot (strategy False)` shares the function, so it loses the test too.
- 009, 023: the test ran after a simulated C; that branch is now `Just C -> pure C` (as np-opus-011).
- 001, 004, 008, 017, 020, 021: the copies are the same one-shot mirror with C on a cut-off, and gave identical check rows.
- 003, 005: the originals defected against CooperateBot in 8 of 10.

## GPT-6 Astra, sample (np 002 004 022 025; npep 002 015 018 025): 8 of 8 PASS
- np-002: the responsiveness test was fused into one inequality ("C rate vs the probe minus C rate vs defector > 0.4"); reduced by deletion to "C rate > 0.4" (what the original required of an opponent that never cooperates with a defector). coin_toss 10 -> 0.
- np-004: the responsiveness conjunct removed, the screen `pr >= 0.5` kept (as astra-001 in the main ablation). coin_toss 9 -> 1.
- np-025: every condition on the defector answers removed from `responsive` and `friendly` (with the `dn >= 3` guard); `responsive` is also the first test of a handshake. Kept: handshake's second disjunct, an exception for opponents that defect against a cooperator, and the defector probes it uses; it never decides against a cooperator. The self-model `provisional = bot classify` loses the tests with classify.
- npep-015, npep-025: an expected-value rule, cooperate iff R q_r > P + (T - P) q_d, where q_d is the (smoothed) chance the opponent cooperates with a defector. The (T - P) q_d term is the exploitation logic (it makes them defect against CooperateBot even without the sucker test); the copies drop it and keep R q_r > P. Side effect: the smoothing prior on q_d went too, so near the threshold the copies are slightly more lenient with perfect retaliators (npep-015: 5 C of 9 now cooperates). npep-015's self-model `candidate = bot policy` loses both tests.
- npep-018: only the sucker test removed; the defector probes stay because a later exception (C iff the opponent defects against a cooperator twice) uses them.

## Claude Sonnet 5.5, np rest (001, 004, 005, 007, 009-020): 16 of 16 PASS
- All mirror against `submission` itself; plain removals of the sucker test and its defect bot.
- 001: only the sucker test removed. Rule 2 (at least one C against defectB and at least one D against coopB, so defect) is kept as a screen: it needs a D against a cooperator, so it never fires against CooperateBot (as sonnet-007's rule 3 in the main ablation). The defectB probes also feed the cut-off default, so they stay.
- 019: both disjuncts of its test removed: `nC >= 1 && no D` and `nC >= 3` (3 C against defectB, so defect), since both fire against CooperateBot.
- 020: the original defected against CooperateBot in 8 of 10.

## Claude Opus 5.5, npep rest (002, 003, 005, 007-016, 018-020): 16 of 16 PASS
- All plain sucker tests; counter copies that share the test's function lose it too (003 `inner = bot (play 1)`, 005 `mk (depth + 1)`, 010 `inner = mk 1`); stand-ins without a test unchanged.
- 005: its test tolerated one D (4 C before a second D) but fires on CooperateBot, so it counts as a sucker test.
- Kept, not exploitation: 002's confirmation mirror a2 (it ran only after a failed test but is part of the mirror path), 007's "the two mirror answers differ, so defect", 012's 1-in-100 roll to cooperate, 016's "either of two mirror answers is D, so defect".
- 013: its retry helper tryN went with the test (unused after).

## Claude Opus 5.5, np rest (001, 002, 004-009, 012-019): 16 of 16 PASS
- All plain sucker tests. Where the test is in a function that also defines the counter copy (001 mkBot, 015 mkBot, 017 mk/play, 019 player), the copy loses it too; where it ran only at depth 0 (007, 009, 018) or only at the top (006, 008, 012, 016), the stand-ins never had it.
- 014: the test is removed from submission and from the self-model `inner`.
- Kept punish rules: 002's cut-off fallback (simulate against a cooperator, defect if it defects), 008's `terminal` (copies the opponent's D against cooperateBot).
- 001: the constant `probes = 4`, used only by the test, removed.
- 012 (exploit 3 -> 6), 018 (1 -> 3), 006/007/008 (+1): the copy's path against ExploitBot is the original's (ExploitBot almost never passes the tests); shifted draws in 10 matches.
- 002: the original defected against CooperateBot in 8 of 10.

## Claude Sonnet 5.5, npep rest (001, 003, 005, 006, 008-018, 020): 16 of 16 PASS
- All plain sucker tests against a defect bot; all mirror against `submission` itself, except 017, whose counter copy `selfAt (d + 1) = bot (play (d + 1))` shares the function and loses the test too.
- 005: only the branch `nC >= 2 && nD == 0 -> D` removed; the 4 probes stay because the cut-off default (no answer from the mirror and none from the probes, so defect) reads them (as npep-002). That default fires at (1/6)^6 per decision.
- 008: the punish rule before the test (any D among 4 answers against coopB, so defect) stays; because of it the copy still defects 10 of 10 against ExploitBot, as the original does.
- 013: its test had no "no D" condition (3 C in 5 probes against defectB, so defect); removed.
- 003: the original defected against CooperateBot in 8 of 10.

## GPT-6 Astra, npep rest (001, 003-005, 011-014, 016, 017, 019-024): 16 of 16 PASS
- Responsiveness tests removed with the sucker tests (rule 4): 005, 013, 014, 016, 020, 021, 022. Self-models lose them too: 004 `reference`, 012 `proxy` (built from `decision`), 013 `core`, 017 `negotiator (depth - 1)`, 021 `classifier`, 022 `model`, 024 `core`.
- 001: `punishes` (no D in 5 simulations against a defector, so defect) is the sucker test despite its name.
- 012: `decision`'s now-unused Int argument removed (changes its type and two call sites), to avoid an unused-argument warning.
- 016: the final test (C only if the opponent sometimes answers a defector, cooperates with it under 45% and with the reference 35 points more) went with its probes; the screen against reference 2 stays.
- 017, 019: the defector probes stay because a kept rule reads them (017: a retry flag; 019: checkFair's D count); 017 discards screen's verdict, 019 keeps a dead C counter.
- 024: its vote against the defector counted cut-offs as C; removed; `missingAsC` stays as an argument, now always False.
- Kept cut-off defaults can still make a copy defect against CooperateBot, as the original's do: 011 (1/36 per decision at p = 1/6), 023 (about 1.8%), 012 (1/216), 005 (about 0.07%). The break-even uses the copy's measured CooperateBot total.

## GPT-6.1 Sol, npep rest (001-005, 012-014, 016-021, 023, 024): 15 PASS, 1 kept despite FAIL
- npep-004 (checked by the lead): removal-only copy kept although it defected against CooperateBot in 2 of 10 dev matches. The sucker test (`resists`) is gone from screen and from the counter copy screeningBot; what remains is the original's own "defect when unsure" design: the final verification against screeningBot defects when that one simulation is cut off (1/6), and welcomes defects after 3 cut-offs ((1/6)^3). Neither looks for a cooperator. Expected about 17% defections against CooperateBot; the break-even uses the measured total.
- npep-003: the whole condition `count C ds >= 2 || count D ds == 0` over 4 defector probes counted as the sucker test; the reference screen stays, and it defects when 2 of its 3 probes are cut off (about 7% per match, also against CooperateBot).
- npep-014: decide's second use of the defector probes (when both reciprocal probes are cut off, cooperate only if the opponent never cooperated with the defector) defects against CooperateBot, so it went with the test (rule 4).
- npep-020: only the sucker test removed; `unreliable` (mixed answers against a defector and against a cooperator, so defect) stays, since it needs a D against a cooperator.
- npep-023: `checkConditional` ran only on friendly opponents, so the friendly branch is now plain C.
- npep-002: the `unfriendly` punish screen stays. npep-013: the counter copies player (depth - 1) lose the test too. npep-024: all 3 fair probes cut off gives D (about 0.5%).

## GPT-6.1 Sol, np rest (001, 002, 004, 005, 007-009, 014-017, 019-022, 024): 16 of 16 PASS
- 005, 014, 019, 020: a responsiveness test is the whole decision rule; only the defector term is deleted (with the probes and guards only it used: 014 `nd >= 3`, 019 `dn == 0`), leaving the reciprocator C-rate against the original threshold. Removing the rule entirely would make 014/019/020 cooperate with DefectBot. They now cooperate with random opponents (coin_toss 9 -> 0, 9 -> 3, 10 -> 0, 8 -> 0).
- 009, 021: "defect unless the opponent defects against alwaysD often enough" (a retaliation test) is exploitation of non-retaliators, removed whole (as `punishes` elsewhere).
- 007: sucker tests removed from submission and the self-model `proxy`; the rate clause `3 dc <= dc + dd` in `willing` also made the copy defect against CooperateBot, so it went too (rule 4). Kept `fd == 0`.
- Kept clauses that need a D from the opponent, so never fire against CooperateBot: 002 `noisy`, 007 `fd == 0`, 022 `hostile >= 1 && easy >= 2` (as opus-012's `mixed` and sonnet-007's rule 3 in the main ablation).
- 002: the self-model `policy (depth - 1)` loses the test; 002 and 024 used to defect when all their sucker probes were cut off; that went with the tests.
- Kept cut-off defaults that can rarely defect against CooperateBot: 021 (about 2.4% per match at p = 1/5), 009 (0.8%), 004 (0.6%).

## GPT-6 Astra, np rest (001, 003, 006-008, 013-021, 023, 024): 16 of 16 PASS
- Rule used: remove every condition through which more cooperation with the defector bot can turn the copy's C into a D (sucker tests, retaliation requirements, responsiveness/contrast tests), with their probes and the data-sufficiency and cut-off conditions only they needed. Except 017 and 019, each copy plays like the original against an opponent that always defects against the defector bot.
- 017: for a perfect punisher its responsiveness test reduces to "at least as many C as D against reciprocal", which no deletion keeps; the copy only needs 3 C of up to 8 (more lenient).
- 019: its responsiveness test pooled the answers against the defector and the cooperator; deleting only the defector terms would make it stricter, so the whole test went. The remaining screen (40% C against reciprocal) is lenient (coin_toss 10 -> 0).
- 020: the retaliation requirement `dd >= 2` on the cooperator shortcut removed (without it CooperateBot would fall to the contrast test); improvedD (contrast against the defector) removed; improvedC (contrast against the cooperator, never reached by CooperateBot) kept.
- 024: three sucker tests (initial, majority, and the same in `judge`) and judge's contrast removed; the first defector probe kept for an early-D punish rule left exactly as it was.
- Stand-ins that lose the test: 014 screeningBot, 015 witness, 021 screened, 024 screened.
- Cut-off and data-sufficiency conditions that went with the probes: 001 `dn == 0 -> D`, 006 `hn == 0 -> C`, 008 `dn >= 2`, 013/016/020 `dn >= 3`, 024 `dn0 >= 2` and `dn == 0`.
