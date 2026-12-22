#!/usr/bin/env python3
"""Interface text takes its type from banana-design roles (Sources/BananaTypography.swift,
Sources/TabTypography.swift), never from system fonts or sizes written in screen code.

Allowed: SF Symbols (`Image(systemName:)`), which keep system sizing, and lines marked
`// typography: system` with the reason, for anything else that must stay a system font."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFINITIONS = {"BananaTypography.swift", "TabTypography.swift", "DebugSnapshots.swift"}
STYLES = "largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2|system"
DIRECT = re.compile(r"\.font\(\s*(?:Font)?\.(?:%s)\b|Font\.custom\(|Font\.system\(" % STYLES)
MARKER = "// typography: system"


def is_symbol(line: str, previous: str) -> bool:
    """The font sizes an SF Symbol: on the same line after Image(systemName:), or a
    modifier line right below one."""
    before = line.split(".font(", 1)[0]
    if "Image(systemName" in before and "Text(" not in before.split("Image(systemName")[-1]:
        return True
    return line.strip().startswith(".font(") and "Image(systemName" in previous and "Text(" not in previous


def violations(path: pathlib.Path) -> list[str]:
    found, previous = [], ""
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if DIRECT.search(line) and MARKER not in line and not is_symbol(line, previous):
            found.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")
        if line.strip():
            previous = line
    return found


def main() -> None:
    sources = sorted(p for p in (ROOT / "Sources").glob("*.swift") if p.name not in DEFINITIONS)
    found = [v for p in sources for v in violations(p)]
    # The check itself: a text style is caught, a symbol and a marked line are not.
    sample = ["Text(x).font(.callout)", "Image(systemName: \"x\").font(.caption)",
              "Text(x).font(.system(size: 9)) // typography: system — reason"]
    assert bool(DIRECT.search(sample[0])) and is_symbol(sample[1], "") and MARKER in sample[2]
    if found:
        print("Use a banana-design role (.bananaTypography / .tabTypography) instead of:")
        print("\n".join(found))
        sys.exit(1)
    print(f"Typography checks passed: {len(sources)} files take interface type from roles.")


if __name__ == "__main__":
    main()
