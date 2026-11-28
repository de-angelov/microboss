#!/usr/bin/env bash
# Check local Markdown links without making network requests.

set -euo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
CHECK_ROOT=${1:-$REPO_ROOT}

python3 - "$CHECK_ROOT" <<'PY'
from pathlib import Path
import re
import sys
from urllib.parse import unquote

root = Path(sys.argv[1]).resolve()
sources = [root / "README.md"]
docs = root / "docs"
if docs.is_dir():
    sources.extend(sorted(docs.rglob("*.md")))

# Match inline Markdown links and images. Reference definitions are included
# as link destinations too; code spans are excluded to avoid checking examples.
link = re.compile(r"!?\[[^\]]*\]\(\s*(?:<([^>]+)>|([^\s)]+))")
reference = re.compile(r"^\s*\[[^\]]+\]:\s*(?:<([^>]+)>|([^\s]+))", re.MULTILINE)
errors = []

for source in sources:
    if not source.is_file():
        continue
    content = source.read_text(encoding="utf-8")
    content = re.sub(r"```.*?```|~~~.*?~~~|`[^`]*`", "", content, flags=re.DOTALL)
    destinations = [(m.group(1) or m.group(2), m.start()) for m in link.finditer(content)]
    destinations.extend((m.group(1) or m.group(2), m.start()) for m in reference.finditer(content))
    for target, offset in destinations:
        target = target.strip()
        if not target or target.startswith(("#", "//")) or re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
            continue
        # Query strings and fragments do not affect which local file is linked.
        path = unquote(re.split(r"[?#]", target, maxsplit=1)[0])
        if not path or path.startswith("/"):
            continue
        resolved = (source.parent / path).resolve()
        if not resolved.exists():
            line = content.count("\n", 0, offset) + 1
            errors.append(f"{source.relative_to(root)}:{line}: missing target {target}")

if errors:
    print("Broken local Markdown links:", file=sys.stderr)
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Checked local Markdown links in {len(sources)} files")
PY

# Exercise the failure path with an isolated fixture.
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-docs.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cat > "$TMP/README.md" <<'EOF'
[missing page](docs/not-here.md)
EOF
mkdir -p "$TMP/docs"
if bash "${BASH_SOURCE[0]}" "$TMP" >/dev/null 2>&1; then
    printf 'documentation link check accepted a missing relative target\n' >&2
    exit 1
fi
printf 'Documentation link checks passed\n'
