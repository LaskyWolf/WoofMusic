"""Check that an update keeps users' data: saved names and database migrations.

Usage: python3 scripts/check_compat.py
"""
from pathlib import Path
import hashlib
import re

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ("Trop", "Shared", "WoofWidgets", "WoofShare")

# Hash of DatabaseMigrations.swift up to the end of v12. A new migration goes after v12.
MIGRATIONS_HASH = "92aeb61d5ebbf4dfb6a2fd14d0ab9a62fc36c417a2b0416b5e4b5d39f775ba65"
MIGRATION_NAMES = [f"v{n}" for n in range(1, 13)]


def source_text():
    files = [p for d in SOURCES for p in (ROOT / d).rglob("*") if p.suffix in (".swift", ".entitlements")]
    return "\n".join(p.read_text() for p in files)


def missing_names(text, names):
    def present(name):
        if name.endswith("*"):
            return f'"{name[:-1]}' in text
        return f'"{name}"' in text or f">{name}<" in text  # plist <string>name</string>
    return [n for n in names if not present(n)]


def migrations_hash(text):
    end = text.find("static let v13")
    end = text.rfind("}") if end < 0 else end
    lines = [line.strip() for line in text[:end].splitlines()]
    kept = "\n".join(line for line in lines if line and not line.startswith("//"))
    return hashlib.sha256(kept.encode()).hexdigest()


def registered(text):
    return re.findall(r'registerMigration\("([^"]+)"', text)


def find_one(name):
    hits = [p for d in SOURCES for p in (ROOT / d).rglob(name)]
    assert len(hits) == 1, f"{name}: expected 1 file, found {hits}"
    return hits[0].read_text()


names = [l.strip() for l in (ROOT / "scripts/compat_names.txt").read_text().splitlines()]
names = [l for l in names if l and not l.startswith("#")]
missing = missing_names(source_text(), names)
assert not missing, f"saved names no longer in the app: {missing}"

actual = migrations_hash(find_one("DatabaseMigrations.swift"))
assert actual == MIGRATIONS_HASH, f"migrations v1-v12 changed (hash {actual})"

order = registered(find_one("DatabaseService.swift"))
assert order[:12] == MIGRATION_NAMES, f"migrations registered as {order}"

# Controls: the guards reject a renamed key, a changed migration and a reordered list.
assert missing_names('"settings.themeMode"', ["settings.themeMode", "woofmusic.plays.*"]) == ["woofmusic.plays.*"]
assert migrations_hash("static let v1 = 1\n}") != migrations_hash("static let v1 = 2\n}")
assert migrations_hash("a\n// note\nstatic let v13") == migrations_hash("a\nstatic let v13 = new")
print(f"PASS: {len(names)} saved names, migrations v1-v12 unchanged and in order")
