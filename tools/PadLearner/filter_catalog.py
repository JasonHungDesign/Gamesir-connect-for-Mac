"""Limit the generated PadLearner bundles to supported model candidates."""
import json
from pathlib import Path
import shutil

resources = Path(__file__).resolve().parent
source = resources / "../../SwiftUI/Resources"
app = resources / "build/PadLearner.app/Contents"
helper = app / "Helpers/GameSir Connect.app/Contents/Resources"
excluded = {"K2_8K", "N2S", "T3CE", "T3XS"}
catalog = "controller-identities.json"
data = json.loads((source / catalog).read_text())
data["identities"] = [row for row in data["identities"] if row["model"] not in excluded]
for directory in [app / "Resources", helper]:
    (directory / catalog).write_text(json.dumps(data, ensure_ascii=False, indent=2))

art = helper / "ControllerArt"
manifest = art / "manifest.json"
assets = json.loads((source / "ControllerArt/manifest.json").read_text())
assets["assets"] = [row for row in assets["assets"] if row["folder"].split("/")[0] not in excluded]
manifest.write_text(json.dumps(assets, ensure_ascii=False, indent=2))
for model in excluded:
    if (art / model).is_dir():
        shutil.rmtree(art / model)
