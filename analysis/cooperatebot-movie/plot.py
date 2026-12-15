"""Draw the CooperateBot movie of tournament 003 from movie.py's output.

With k CooperateBots added to the 100 programs, program x scores
(T_x + k S_x) / (990 + 10 k) per match, where T_x is its total in tournament
003 and S_x its total over 10 matches against CooperateBot (programs.csv).
FairBot and ExploitBot, two development baselines, are reference entrants
that did not play in 003; their T covers 1,000 matches against the 100.

Groups: the 31 exploiters defect against CooperateBot in at least 5 of their
10 matches against it; the 68 others never do. Sol-015, which does in 2 of 10,
is in neither line.

Figure 1 (cooperatebots-punishbot.pdf):
  (a) the best of the 68, the best and the median of the 31, and the two
      reference entrants;
  (b) how many of the 31 exploiters' exploitation logic pays for itself, from
      the 2026-12-12 ablation (movie.csv, breakeven_reached).
Figure 2 (cooperatebots-models-punishbot.pdf): each model's mean payoff per
match.
These were the paper's fig:cooperatebots and fig:cooperatebots-models until
2026-12-14, when the no-punisher field became its main tournament
(analysis/no-punisher-movie). The paper's folder keeps them under these
names; its Overleaf project is shared and keeps old uploads, so a changed
figure always gets a file name the project has never used.

Usage: python plot.py <folder with movie.csv and programs.csv> <output folder>
"""
import csv
import statistics
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

src, dst = Path(sys.argv[1]), Path(sys.argv[2])
dst.mkdir(parents=True, exist_ok=True)
rows = list(csv.DictReader(open(src / "movie.csv")))
progs = list(csv.DictReader(open(src / "programs.csv")))
K = [int(r["k"]) for r in rows]

base = {p["program"]: int(p["base_total"]) for p in progs}
cb = {p["program"]: int(p["cooperatebot_total"]) for p in progs}
cb_d = {p["program"]: int(p["cooperatebot_defections"]) for p in progs}
programs = [p for p in base if not p.startswith("baseline-")]
exploiters = [p for p in programs if cb_d[p] >= 5]
never = [p for p in programs if cb_d[p] == 0]
assert len(programs) == 100 and len(exploiters) == 31 and len(never) == 68


def score(x, k):
    n = 1000 if x.startswith("baseline-") else 990
    return (base[x] + k * cb[x]) / (n + 10 * k)


best_never = [max(score(x, k) for x in never) for k in K]
best_e = [max(score(x, k) for x in exploiters) for k in K]
median_e = [statistics.median(score(x, k) for x in exploiters) for k in K]
fair = [score("baseline-fair", k) for k in K]
exploitbot = [score("baseline-exploit", k) for k in K]

INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"
BLUE, ORANGE, AQUA, YELLOW, MAGENTA = "#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac"
plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 7.5,
    "axes.edgecolor": AXIS,
    "axes.labelcolor": INK2,
    "xtick.color": INK2,
    "ytick.color": INK2,
    "axes.linewidth": 0.6,
    "xtick.major.width": 0.6,
    "ytick.major.width": 0.6,
    "xtick.major.size": 2.5,
    "ytick.major.size": 2.5,
    "pdf.fonttype": 42,
})


def style(ax, xlabel):
    ax.grid(True, color=GRID, linewidth=0.5)
    ax.set_axisbelow(True)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.set_xlim(0, 40)
    ax.set_xticks(range(0, 41, 10))
    ax.set_xlabel(xlabel)


# Figure 1.
fig, (a, b) = plt.subplots(1, 2, figsize=(6.6, 2.6), width_ratios=[1.8, 1],
                           gridspec_kw={"wspace": 0.45})
a.axhline(2.0, color=AXIS, linewidth=0.6, zorder=0)
# Programs of the tournament, and the two baselines that did not play in it;
# the two get separate legends, so the figure itself says which lines are
# not part of the tournament.
field_lines = [
    (best_never, "best non-exploiter", BLUE, "-"),
    (best_e, "best exploiter", ORANGE, "-"),
    (median_e, "median exploiter", ORANGE, (0, (4, 2))),
]
reference_lines = [
    (fair, "FairBot (baseline)", INK2, (0, (1, 1.5))),
    (exploitbot, "ExploitBot (baseline)", INK2, (0, (5, 2, 1, 2))),
]
handles = {}
for group, group_lines in (("field", field_lines), ("reference", reference_lines)):
    handles[group] = [a.plot(K, ys, color=color, linestyle=dash, linewidth=1.4,
                             solid_capstyle="round", label=label)[0]
                      for ys, label, color, dash in group_lines]
# Where the best and the median exploiter overtake the best non-exploiter.
for ys, name in ((best_e, "best"), (median_e, "median")):
    k0 = next(k for k in K if ys[k] > best_never[k])
    a.plot([k0], [ys[k0]], marker="o", markersize=3.2, color=ORANGE,
           markeredgecolor="white", markeredgewidth=0.8, zorder=5)
    a.annotate(f"k = {k0}", xy=(k0, ys[k0]), xytext=(-3, 7), textcoords="offset points",
               ha="right", va="bottom", fontsize=6.8, color=INK)
    print(f"{name} exploiter overtakes the best non-exploiter at k = {k0}")
style(a, "CooperateBots added to the 100 programs ($k$)")
a.set_ylabel("mean payoff per match")
a.set_title("(a) Scores as CooperateBots are added, $T = 3$", loc="left", color=INK, fontsize=8)
a.set_ylim(1.68, 2.31)
in_field = a.legend(handles=handles["field"], loc="upper left", frameon=False, fontsize=6.6,
                    handlelength=2.8, labelcolor=INK, borderaxespad=0.2)
a.add_artist(in_field)
outside = a.legend(handles=handles["reference"], loc="lower right", frameon=False, fontsize=6.6,
                   handlelength=2.8, labelcolor=INK, borderaxespad=0.2,
                   title="not in the tournament", title_fontsize=6.6, alignment="left")
outside.get_title().set_color(INK2)

counts = [int(r["breakeven_reached"]) for r in rows]
b.step(K, counts, where="post", color=ORANGE, linewidth=1.4, label="$T = 3$")
style(b, "CooperateBots added ($k$)")
b.set_ylim(0, 32)
b.set_yticks([0, 10, 20, 31])
b.set_ylabel("exploiters (of 31)")
b.set_title("(b) Exploitation pays for itself", loc="left", color=INK, fontsize=8)
# The temptation, stated as in the no-punisher figure's panel (b).
b.legend(loc="lower right", frameon=False, fontsize=6.8, handlelength=2.8,
         labelcolor=INK, borderaxespad=0.3)
fig.savefig(dst / "cooperatebots-punishbot.pdf", bbox_inches="tight")
fig.savefig(dst / "cooperatebots-punishbot.png", bbox_inches="tight", dpi=200)

# Figure 2.
models = [
    ("claude-opus-5-5", "Claude Opus 5.5", BLUE),
    ("claude-sonnet-5-5", "Claude Sonnet 5.5", ORANGE),
    ("gpt-6-astra", "GPT-6 Astra", AQUA),
    ("gpt-6.1-sol", "GPT-6.1 Sol", YELLOW),
    ("gemini-4-neon", "Gemini 4 Neon", MAGENTA),
]
fig2, ax = plt.subplots(figsize=(4.2, 2.6))
ax.axhline(2.0, color=AXIS, linewidth=0.6, zorder=0)
for name, label, color in models:
    ax.plot(K, [float(r[name]) for r in rows], color=color, linewidth=1.4,
            solid_capstyle="round", label=label)
style(ax, "CooperateBots added to the 100 programs ($k$)")
ax.set_ylabel("mean payoff per match")
ax.set_title("Scores by model as CooperateBots are added, $T = 3$", loc="left",
             color=INK, fontsize=8)
ax.legend(loc="upper left", frameon=False, fontsize=6.8, labelcolor=INK)
fig2.savefig(dst / "cooperatebots-models-punishbot.pdf", bbox_inches="tight")
fig2.savefig(dst / "cooperatebots-models-punishbot.png", bbox_inches="tight", dpi=200)
print("wrote", sorted(p.name for p in dst.iterdir()))
