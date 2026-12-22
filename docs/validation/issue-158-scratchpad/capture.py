"""Run from the instrumented Scratchpad root with a visible desktop."""
import os
from pathlib import Path
import subprocess
import tempfile

out = Path("out/alicorn").resolve()
with tempfile.TemporaryDirectory() as tmp:
    workspace = Path(tmp)/"workspace"
    workspace.mkdir()
    for i, mode in enumerate(("percent", "manual", "manual", "percent")):
        env = dict(os.environ, SCRATCHPAD_CONFIG_DIR=str(Path(tmp)/str(i)),
                   SCRATCHPAD_ALICORN_WORKSPACE=str(workspace), DYLD_LIBRARY_PATH=str(out))
        result = subprocess.run([out/"scratchpad-alicorn", "--"+mode+"158"],
                                env=env, timeout=45, check=True, stdout=subprocess.PIPE, text=True)
        rows = [line for line in result.stdout.splitlines() if line.startswith("P158 ")]
        assert len(rows) == 120, result.stdout[-1000:]
        Path(mode+str(i)+".txt").write_text("\n".join(rows)+"\n")
