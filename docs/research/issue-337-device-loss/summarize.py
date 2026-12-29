"""Prints one line per case of loss_matrix.py results: verdicts, peak and lifetime counts."""
import collections, json, statistics, sys

groups = collections.defaultdict(list)
for key, result in json.load(open(sys.argv[1])).items():
    groups[key.rsplit(" #", 1)[0]].append(result)
for name, runs in groups.items():
    print(name, "|", dict(collections.Counter(run["verdict"] for run in runs)),
          "| peak", statistics.median(run["peak_private_mib"] for run in runs))
    if "-v" in sys.argv:
        for entry in runs[0]["lifetimes"]:
            print("   ", " ".join(f"{key}={value}" for key, value in entry.items()))
