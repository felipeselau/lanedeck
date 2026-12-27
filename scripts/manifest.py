import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verdicts import ROOT, digest

folder = ROOT / "captures"
source = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
files = {path.relative_to(folder).as_posix(): {"sha256": digest(path)} for path in sorted((folder / "screens").rglob("*")) if path.is_file()}
(folder / "manifest.json").write_text(json.dumps({"source": source, "files": files}, indent=2) + "\n", encoding="utf-8")
