"""Check the paired native traces and print nearest-rank p95s."""
from pathlib import Path
from math import ceil

def read(path):
    rows = [line.split() for line in path.read_text().splitlines() if line.startswith("P158 ")]
    assert len(rows) == 120, path
    for i, row in enumerate(rows):
        _, step, width, panel, owner, focused, choice, deps, *metrics = row
        assert int(step) == i and float(width) == [1200,820,940,1024,900,1100,800,960][i%8]
        assert float(panel) == min(float(width)-48,900) and owner == rows[0][4], row
        assert int(deps) == int("percent" in path.name)
        assert focused == "true" and int(choice) == int(i >= 3), row
        assert float(row[14]) == 2 * float(width), row
        assert float(row[15]) == (1.5 if 10 <= i < 14 else 1), row
    return rows[16:]

for mode in ("percent", "manual"):
    files = sorted(Path(__file__).parent.glob(mode+"*.txt"))
    assert len(files) == 2
    rows = [row for path in files for row in read(path)]
    def column(i):
        return sorted(int(row[i]) for row in rows)
    print(mode, len(rows), "p95 ns (frame, description, layout)",
          [column(i)[ceil(.95*len(rows))-1] for i in (8,9,10)],
          "totals (allocations, hits, misses)", [sum(column(i)) for i in (11,12,13)],
          "max live bytes", max(column(16)))
