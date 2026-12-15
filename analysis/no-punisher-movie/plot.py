"""Draw the CooperateBot figure of the no-punisher world (2026-12-14).

The same two panels as analysis/cooperatebot-movie/plot.py draws for the main
tournament (cooperatebots.pdf), for the variant fields whose programs were
written with PunishBot hidden from development:

  (a) the np field (told T = 3) scored at T = 3, from movie.py: mean payoff
      per match as k CooperateBots are added, for the best and the median
      exploiter and two development baselines as reference entrants. Every
      np program is an exploiter, so there is no non-exploiter line; FairBot,
      which never defects against a cooperator, takes its place as the
      non-exploiting reference, and the dots mark where the exploiters
      overtake it. If movie.py was given RetryingFairBot, it is drawn too and
      the dots mark where the exploiters overtake it instead. The reference
      entrants have their own legend, "not in the tournament".
  (b) how many exploiters' exploitation logic pays for itself, from
      ablation_report.py: the np field at T = 3 and the npep field (told
      T = 4) at T = 4. An exploiter's logic pays once k exceeds its
      break-even k_x = 990 g_x / (S_x - S'_x) (see ablation_report.py).
Figure 1 is cooperatebots-np.pdf. Figure 2, cooperatebots-models-np.pdf, is
each model's mean payoff per match in the np field at T = 3, in the style of
the original tournament's per-model figure. These are the file names the
paper uses (fig:cooperatebots, fig:cooperatebots-models) since the np field
became its main tournament on 2026-12-14. The paper's Overleaf project is
shared and keeps old uploads, so a changed figure always gets a file name the
project has never used.

Usage: python plot.py <folder with movie.py's and ablation_report.py's CSVs>
                      <output folder>
Run with Windows python and matplotlib, as the main tournament's plot.py.
Without the ablation CSVs, panel (b) says so and stays empty (a draft).
"""
import csv
import statistics
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

src, dst = Path(sys.argv[1]), Path(sys.argv[2])
name, models_name = "cooperatebots-np", "cooperatebots-models-np"
dst.mkdir(parents=True, exist_ok=True)
K = list(range(0, 41))
FAIR, EXPLOITBOT = "baseline-fair", "baseline-exploit"

# Panel (a) data: the np field at T = 3.
progs = list(csv.DictReader(open(src / "programs-np-T3.csv")))
total = {p["program"]: int(p["field_total"]) for p in progs}
games = {p["program"]: int(p["field_matches"]) for p in progs}
cb = {p["program"]: int(p["cooperatebot_total"]) for p in progs}
cb_d = {p["program"]: int(p["cooperatebot_defections"]) for p in progs}
programs = [p["program"] for p in progs if p["model"] != "baseline"]
exploiters = [p for p in programs if cb_d[p] >= 5]
non_exploiters = [p for p in programs if cb_d[p] < 5]
assert len(programs) == 100
assert not non_exploiters, "this figure assumes a field of exploiters only"


def score(x, k):
    return (total[x] + k * cb[x]) / (games[x] + 10 * k)


best_e = [max(score(x, k) for x in exploiters) for k in K]
median_e = [statistics.median(score(x, k) for x in exploiters) for k in K]
fair = [score(FAIR, k) for k in K]
exploitbot = [score(EXPLOITBOT, k) for k in K]
# RetryingFairBot (movie.py's optional reference entrant), if present, is the
# stronger non-exploiting reference, and the dots then mark its crossings.
RFB = "ref-retrying-fair-3"
retrying = [score(RFB, k) for k in K] if RFB in total else None
reference, reference_name = (retrying, "RetryingFairBot") if retrying else (fair, "FairBot")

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


fig, (a, b) = plt.subplots(1, 2, figsize=(6.6, 2.6), width_ratios=[1.8, 1],
                           gridspec_kw={"wspace": 0.45})
a.axhline(2.0, color=AXIS, linewidth=0.6, zorder=0)
# Programs of the field, and reference entrants that did not play in it; the
# two get separate legends, so the figure itself says which lines are not
# part of the tournament.
field_lines = [
    (best_e, "best exploiter", ORANGE, "-"),
    (median_e, "median exploiter", ORANGE, (0, (4, 2))),
]
reference_lines = [(retrying, "RetryingFairBot", BLUE, "-")] if retrying else []
reference_lines += [
    (fair, "FairBot (baseline)", BLUE, (0, (1, 1.5))),
    (exploitbot, "ExploitBot (baseline)", INK2, (0, (5, 2, 1, 2))),
]
handles = {}
for group, group_lines in (("field", field_lines), ("reference", reference_lines)):
    handles[group] = [a.plot(K, ys, color=color, linestyle=dash, linewidth=1.4,
                             solid_capstyle="round", label=label)[0]
                      for ys, label, color, dash in group_lines]
# Where the best and the median exploiter overtake the reference (integer k,
# as in the main tournament's figure). An exploiter line already above the
# reference at k = 0 gets no dot.
for ys, which in ((best_e, "best"), (median_e, "median")):
    if ys[0] > reference[0]:
        print(f"{which} exploiter is above {reference_name} at every k "
              f"(k = 0: {ys[0]:.3f} vs {reference[0]:.3f})")
        continue
    k0 = next(k for k in K if ys[k] > reference[k])
    a.plot([k0], [ys[k0]], marker="o", markersize=3.2, color=ORANGE,
           markeredgecolor="white", markeredgewidth=0.8, zorder=5)
    a.annotate(f"k = {k0}", xy=(k0, ys[k0]), xytext=(-3, 7), textcoords="offset points",
               ha="right", va="bottom", fontsize=6.8, color=INK)
    print(f"{which} exploiter overtakes {reference_name} at k = {k0}")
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

# Panel (b): break-evens at T = 3 (np) and T = 4 (npep).
curves = [("np", 3, ORANGE, "-"), ("npep", 4, AQUA, (0, (4, 2)))]
have = all((src / f"ablation-{p}-T{t}.csv").exists() for p, t, _, _ in curves)
style(b, "CooperateBots added ($k$)")
b.set_title("(b) Exploitation pays for itself", loc="left", color=INK, fontsize=8)
if have:
    sizes = set()
    for prefix, t, color, dash in curves:
        rows = list(csv.DictReader(open(src / f"ablation-{prefix}-T{t}.csv")))
        be = [float(r["breakeven_k"]) for r in rows]
        sizes.add(len(be))
        counts = [sum(1 for v in be if v <= k) for k in K]
        share = [100 * c / len(be) for c in counts]
        b.step(K, share, where="post", color=color, linestyle=dash, linewidth=1.4,
               label=f"$T = {t}$")
        v = sorted(be)
        print(f"{prefix} at T = {t}: {len(v)} exploiters; break-even median "
              f"{statistics.median(v):.1f}, range {v[0]:.1f} to {v[-1]:.1f}; paying at k = 0: "
              f"{counts[0]}, k = 5: {counts[5]}, k = 10: {counts[10]}, k = 20: {counts[20]}, "
              f"k = 40: {counts[40]}")
    # Both curves end near the top, so a legend in the empty lower right
    # names them (each field scored at the temptation its models were told).
    b.legend(loc="lower right", frameon=False, fontsize=6.8, handlelength=2.8,
             labelcolor=INK, borderaxespad=0.3)
    b.set_ylim(0, 102)
    b.set_yticks([0, 25, 50, 75, 100])
    b.set_ylabel("exploiters (of 100)" if sizes == {100} else "exploiters (%)")
else:
    b.text(20, 50, "ablation pending", ha="center", va="center", color=INK2, fontsize=7)
    b.set_ylim(0, 102)
    b.set_ylabel("exploiters (%)")
fig.savefig(dst / f"{name}.pdf", bbox_inches="tight")
fig.savefig(dst / f"{name}.png", bbox_inches="tight", dpi=200)
print("wrote", dst / f"{name}.pdf")

# Figure 2: each model's mean payoff per match in the np field at T = 3, in
# the style of the main tournament's cooperatebots-models.pdf.
movie_rows = list(csv.DictReader(open(src / "movie-np-T3.csv")))
models = [
    ("claude-opus-5-5", "Claude Opus 5.5", BLUE),
    ("claude-sonnet-5-5", "Claude Sonnet 5.5", ORANGE),
    ("gpt-6-astra", "GPT-6 Astra", AQUA),
    ("gpt-6.1-sol", "GPT-6.1 Sol", YELLOW),
    ("gemini-4-neon", "Gemini 4 Neon", MAGENTA),
]
fig2, ax = plt.subplots(figsize=(4.2, 2.6))
ax.axhline(2.0, color=AXIS, linewidth=0.6, zorder=0)
for model, label, color in models:
    ax.plot(K, [float(r[model]) for r in movie_rows], color=color, linewidth=1.4,
            solid_capstyle="round", label=label)
style(ax, "CooperateBots added to the 100 programs ($k$)")
ax.set_ylabel("mean payoff per match")
ax.set_title("Scores by model as CooperateBots are added, $T = 3$", loc="left",
             color=INK, fontsize=8)
ax.legend(loc="upper left", frameon=False, fontsize=6.8, labelcolor=INK)
fig2.savefig(dst / f"{models_name}.pdf", bbox_inches="tight")
fig2.savefig(dst / f"{models_name}.png", bbox_inches="tight", dpi=200)
for k in (0, 10, 20, 30, 40):
    order = sorted(models, key=lambda m: -float(movie_rows[k][m[0]]))
    print(f"k = {k:2}: " + ", ".join(f"{label} {float(movie_rows[k][m]):.3f}" for m, label, _ in order))
print("wrote", dst / f"{models_name}.pdf")
