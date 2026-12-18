"""Проверка локальных ссылок и автономных примеров из документации."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
docs = root / "docs"
cli = root / ".build/release/overthink"

for page in [*root.glob("*.md"), *docs.glob("*.md"), root / "skills/overthink/SKILL.md"]:
    for link in re.findall(r"\]\(([^)]+)\)", page.read_text()):
        target = link.split("#")[0]
        if target and "://" not in target and not (page.parent / target).exists():
            raise SystemExit(f"{page}: {link}")

guide = (docs / "cli.md").read_text()
capabilities = json.loads(subprocess.check_output([cli, "schema", "capabilities"]))
for operation in capabilities["operations"]:
    command = operation.replace(".", " ")
    if f"### `{command}`" not in guide or f"\noverthink {command} " not in guide:
        raise SystemExit(f"Нет примера для {command}")

# Не запускаем GUI и команды, меняющие пользовательскую установку.
scenario = guide.split("## Проект и диаграммы")[1].split("## Работа с открытым редактором")[0]
examples = re.findall(r"```sh\n(.*?)```", scenario, re.S)
if not examples:
    raise SystemExit("Нет автономных примеров")

with tempfile.TemporaryDirectory() as folder:
    env = dict(os.environ, PATH=f"{cli.parent}:{os.environ['PATH']}")
    subprocess.run(["sh", "-eu"], input="\n".join(examples), text=True, cwd=folder,
                   env=env, check=True, stdout=subprocess.DEVNULL)
    blocks = re.findall(r"```json\n(.*?)```", (docs / "document-format.md").read_text(), re.S)
    project = json.loads(blocks[0])
    for name, diagrams in [("Empty", []), ("Three", json.loads(blocks[1]))]:
        project["diagrams"] = diagrams
        path = Path(folder) / f"{name}.ot"
        path.write_text(json.dumps(project))
        subprocess.run([cli, "validate", path], check=True, stdout=subprocess.DEVNULL)
