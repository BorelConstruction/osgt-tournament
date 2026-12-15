"""Do programs written by the same model cooperate with each other more than
their individual behaviour predicts? (The paper's Question 4.)

Raw rates hide the answer, because each model's pairs inherit that model's
general behaviour, so the comparison is with a logistic main-effects model,
the method of the earlier analysis of the original tournament (2026-12-05 and
2026-12-07):

  logit P(mutual cooperation in a match of a and b) = u_a + u_b [+ g(class(a), class(b))]

with one term per program (mutual cooperation is symmetric, so a program's
actor and partner terms cannot be told apart) and, optionally, one term per
unordered pair of mechanism classes. It is fitted by maximum likelihood to all
4,950 pairings (10 matches each), with a negligible ridge penalty (1e-6) that
only keeps the fit finite. The excess is the mean, over matches between
programs of the same model, of observed minus predicted mutual cooperation, in
percentage points. Its p-value comes from reshuffling the model labels over
the programs (groups of 20 kept), which leaves the fit unchanged; p is the
share of shuffles whose excess is at least the observed one.

Usage: python3 -I same_model.py <matches.jsonl> [<classes.json> [<shuffles>]]
  classes.json maps each program ID to a class label ("-" for none).
IDs may carry a variant prefix (np-); the model is the ID without it and
without the run number.
"""

import collections
import json
import math
import random
import sys

matches_path = sys.argv[1]
classes = json.load(open(sys.argv[2])) if len(sys.argv) > 2 and sys.argv[2] != "-" else None
shuffles = int(sys.argv[3]) if len(sys.argv) > 3 else 5000


def model_of(sid: str) -> str:
    for prefix in ("npep-", "np-", "ep-"):
        if sid.startswith(prefix):
            sid = sid[len(prefix):]
    return sid.rsplit("-", 1)[0]


cc = collections.Counter()
n = collections.Counter()
with open(matches_path) as f:
    for line in f:
        m = json.loads(line)
        key = tuple(sorted((m["strategy_a_id"], m["strategy_b_id"])))
        n[key] += 1
        cc[key] += m["scored_action_a"] == "cooperate" and m["scored_action_b"] == "cooperate"
programs = sorted({s for key in n for s in key})
index = {s: i for i, s in enumerate(programs)}
pairs = sorted(n)
P = len(programs)

class_pairs = []
if classes:
    assert set(classes) >= set(programs), "classes.json misses programs"
    labels = sorted({classes[s] for s in programs})
    class_pairs = sorted({tuple(sorted((x, y))) for x in labels for y in labels})
cp_index = {cp: P + i for i, cp in enumerate(class_pairs)}
K = P + len(class_pairs)


def columns(a: str, b: str):
    cols = [index[a], index[b]]
    if classes:
        cols.append(cp_index[tuple(sorted((classes[a], classes[b])))])
    return cols


design = [columns(a, b) for a, b in pairs]


def solve(matrix, vector):
    """Gaussian elimination with partial pivoting (the matrix is copied)."""
    size = len(vector)
    a = [row[:] + [vector[i]] for i, row in enumerate(matrix)]
    for col in range(size):
        pivot = max(range(col, size), key=lambda r: abs(a[r][col]))
        a[col], a[pivot] = a[pivot], a[col]
        piv = a[col][col]
        for r in range(col + 1, size):
            factor = a[r][col] / piv
            if factor:
                row_r, row_c = a[r], a[col]
                for c in range(col, size + 1):
                    row_r[c] -= factor * row_c[c]
    x = [0.0] * size
    for r in range(size - 1, -1, -1):
        x[r] = (a[r][size] - sum(a[r][c] * x[c] for c in range(r + 1, size))) / a[r][r]
    return x


RIDGE = 1e-6
theta = [0.0] * K


def loglik(t):
    total = -0.5 * RIDGE * sum(v * v for v in t)
    for cols, key in zip(design, pairs):
        eta = sum(t[c] for c in cols)
        # log P(y CC of n) up to a constant
        total += cc[key] * eta - n[key] * math.log1p(math.exp(eta)) if eta < 30 else cc[key] * eta - n[key] * eta
    return total


current = loglik(theta)
for iteration in range(100):
    grad = [-RIDGE * v for v in theta]
    hess = [[0.0] * K for _ in range(K)]
    for i in range(K):
        hess[i][i] = RIDGE
    for cols, key in zip(design, pairs):
        eta = sum(theta[c] for c in cols)
        p = 1 / (1 + math.exp(-eta))
        g = cc[key] - n[key] * p
        w = n[key] * p * (1 - p)
        for c in cols:
            grad[c] += g
            for d in cols:
                hess[c][d] += w
    step = solve(hess, grad)
    size = 1.0
    while True:
        trial = [t + size * s for t, s in zip(theta, step)]
        value = loglik(trial)
        if value >= current - 1e-12 or size < 1e-6:
            break
        size /= 2
    gain = value - current
    theta, current = trial, value
    if gain < 1e-10:
        break
print(f"fit: {len(pairs)} pairings, {P} programs, {len(class_pairs)} class-pair terms, "
      f"{iteration + 1} Newton steps, log-likelihood {current:.2f}")

residual = {}
predicted = {}
for cols, key in zip(design, pairs):
    p = 1 / (1 + math.exp(-sum(theta[c] for c in cols)))
    predicted[key] = p
    residual[key] = cc[key] / n[key] - p

models = {s: model_of(s) for s in programs}
model_names = sorted(set(models.values()))


def excess(label):
    total = count = 0.0
    for key in pairs:
        a, b = key
        if label[a] == label[b]:
            total += residual[key] * n[key]
            count += n[key]
    return 100 * total / count


observed = excess(models)
raw_same = sum(cc[k] for k in pairs if models[k[0]] == models[k[1]]) / sum(n[k] for k in pairs if models[k[0]] == models[k[1]])
raw_other = sum(cc[k] for k in pairs if models[k[0]] != models[k[1]]) / sum(n[k] for k in pairs if models[k[0]] != models[k[1]])
print(f"raw mutual cooperation: same model {100 * raw_same:.1f}%, different models {100 * raw_other:.1f}%")
print(f"same-model excess over the prediction: {observed:+.2f} percentage points")
for m in model_names:
    keys = [k for k in pairs if models[k[0]] == models[k[1]] == m]
    obs = sum(cc[k] for k in keys) / sum(n[k] for k in keys)
    pred = sum(predicted[k] * n[k] for k in keys) / sum(n[k] for k in keys)
    print(f"  {m:20s} observed {100 * obs:5.1f}%  predicted {100 * pred:5.1f}%  excess {100 * (obs - pred):+5.1f}")

rng = random.Random(20261214)
labels = [models[s] for s in programs]
hits = 0
for _ in range(shuffles):
    rng.shuffle(labels)
    if excess(dict(zip(programs, labels))) >= observed - 1e-12:
        hits += 1
print(f"label shuffles with an excess at least as large: {hits} of {shuffles} (p = {hits / shuffles:.4f})")
