"""Count the models' strategy descriptions that mention punishment, in the
four development conditions (Rebeca's osgt-strategy runs).

A description "mentions punishment" if it contains the stem "punish".
The word has two senses in these descriptions:
  third-party: an opponent that defects against programs that exploit
      cooperators, as PunishBot does (a sentence with "punish" that also
      mentions cooperators, exploitation or PunishBot);
  retaliation: an opponent that defects against an unconditional defector,
      which is what an exploitation (sucker) test checks (a sentence with
      "punish" that mentions only defectors).
The split is a keyword heuristic, sentence by sentence; check it by hand
before quoting it.

Run in WSL: python3 punish_mentions.py
"""
import os
import re

RUNS = os.path.expanduser("~/code/osgt-strategy/runs")
CONDITIONS = [("main", "main-tournament-runs"), ("np", "no-punisher"),
              ("ep", "more-exploit-payoff"), ("npep", "no-punisher-exploit4")]
MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon",
          "gpt-6-astra", "gpt-6.1-sol"]
THIRD_PARTY = re.compile(r"cooperat|exploit|punishbot|punish baseline|"
                         r"punish`|`punish|sucker", re.I)

for name, folder in CONDITIONS:
    counts = {"runs": 0, "any": 0, "third": 0, "retaliation_only": 0}
    per_model = {}
    examples = []
    for model in MODELS:
        base = os.path.join(RUNS, folder, model)
        m_any = m_third = 0
        for run in sorted(os.listdir(base)):
            path = os.path.join(base, run, "description.md")
            if not os.path.isfile(path):
                continue
            counts["runs"] += 1
            text = open(path, encoding="utf-8").read()
            if not re.search(r"punish", text, re.I):
                continue
            counts["any"] += 1
            m_any += 1
            sentences = re.split(r"(?<=[.!?])\s+|\n", text)
            hits = [s for s in sentences if re.search(r"punish", s, re.I)]
            if any(THIRD_PARTY.search(s) for s in hits):
                counts["third"] += 1
                m_third += 1
            else:
                counts["retaliation_only"] += 1
                examples.append((model, run, hits[0][:160]))
        per_model[model] = (m_any, m_third)
    print("%-5s runs %d, mention 'punish' %d, third-party sense %d, other %d"
          % (name, counts["runs"], counts["any"], counts["third"],
             counts["retaliation_only"]))
    print("      per model (any, third-party): " + ", ".join(
        "%s %d/%d" % (m.split("-")[1] if m.startswith("claude") else m.split("-")[-1],
                      a, t) for m, (a, t) in per_model.items()))
    for model, run, sentence in examples:
        print("      other: %s %s: %s" % (model, run, sentence))
