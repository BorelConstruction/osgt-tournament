"""Write, for same_model.py, each program's class from the no-answer probe:
"C" if it cooperates when no simulation answers, "D" if it defects
(features.json from features.py; the probe's action is the same in all of a
program's 99 runs).

Usage: python3 -I probe_classes.py <features.json> > classes.json
"""

import json
import sys

features = json.load(open(sys.argv[1]))
classes = {}
for sid, f in features.items():
    actions = f["probe"]["action"]
    assert len(actions) == 1, sid
    classes[sid] = "C" if "cooperate" in actions else "D"
json.dump(classes, sys.stdout, indent=1, sort_keys=True)
print()
