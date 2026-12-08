"""Plan usage for the Cursor/Grok agent, without contacting the real CLI."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

support = Path(__file__).resolve().parents[1] / "Sources/PromptSupport"
launcher = support / "cursor-launch.sh"
collector = support / "cursor-usage.sh"

with tempfile.TemporaryDirectory(prefix="banana cursor usage ") as temp:
    root = Path(temp)
    grok = root / ".grok" / "bin"
    grok.mkdir(parents=True)
    binary = grok / "agent"
    log = root / "log"
    binary.write_text(
        "#!/usr/bin/python3\n"
        "import json, os, sys, time\n"
        f"open({str(log)!r}, 'a').write(json.dumps(sys.argv[1:]) + '\\n')\n"
        "if sys.argv[1:3] == ['usage', '--json']:\n"
        "    print(os.environ.get('BANANA_FAKE_USAGE', ''))\n"
        "    raise SystemExit(0)\n"
        # Stay running until the check says so, however slow the machine is.
        "hold = os.environ.get('BANANA_FAKE_HOLD')\n"
        "end = time.time() + 60\n"
        "while hold and not os.path.exists(hold) and time.time() < end:\n"
        "    time.sleep(0.02)\n"
    )
    binary.chmod(0o700)
    link_dir = root / "bin"
    link_dir.mkdir()
    link = link_dir / "agent"
    link.symlink_to(binary)
    other = root / "other-agent"
    other.write_text(binary.read_text())
    other.chmod(0o700)

    usage = {
        "status": "ok",
        "plan": "Ultra",
        "period": "weekly",
        "usedPercent": 1.5,
        "resetsAt": "2026-12-11T14:36:10.500Z",
    }
    base = root / "limits-TOKEN"
    env = dict(os.environ, BANANA_LIMITS_BASE=str(base), BANANA_FAKE_USAGE=json.dumps(usage))

    def run(*args, binary_path=binary, extra=None):
        log.write_text("")
        command_env = dict(env)
        if extra:
            command_env.update(extra)
        result = subprocess.run(["/bin/sh", str(launcher), str(binary_path), *args], env=command_env, cwd=root)
        assert result.returncode == 0
        return [json.loads(line) for line in log.read_text().splitlines() if line]

    assert run("--help") == [["--help"]]
    assert run("usage") == [["usage"]]
    assert run("hello", binary_path=other) == [["hello"]]
    assert not list(root.glob("limits-TOKEN-*"))

    def snapshot(path):
        data = json.loads(path.read_text())
        window = data["seven_day"]
        assert set(data) == {"seven_day"}
        assert window["used_percentage"] == 1.5
        assert window["resets_at"] == 1796999770
        assert path.stat().st_mode & 0o777 == 0o600

    # Deadlines are generous: the checks share the machine with builds.
    def wait_until(condition, seconds=30):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if condition():
                return True
            time.sleep(0.02)
        return condition()

    def held(name, extra=None):
        release = root / name
        command_env = dict(env, BANANA_FAKE_HOLD=str(release), **(extra or {}))
        return release, command_env

    release, held_env = held("release-first")
    proc = subprocess.Popen(["/bin/sh", str(launcher), str(link)], env=held_env, cwd=root)
    written = root / ("limits-TOKEN-" + str(proc.pid))
    assert wait_until(written.is_file), "usage snapshot was not written"
    snapshot(written)
    # The cache is written before the snapshot appears.
    cache = root / "cursor-usage-cache"
    assert cache.is_file() and cache.stat().st_mode & 0o777 == 0o600
    release.touch()
    proc.wait(timeout=30)
    assert wait_until(lambda: not written.exists()), "snapshot outlived the agent"
    calls = [json.loads(line) for line in log.read_text().splitlines() if line]
    assert [] in calls and ["usage", "--json"] in calls

    # A fresh launch can show the previous plan snapshot before the next read.
    # This agent reports no usage, so only the cached copy can create the file.
    release, held_env = held("release-second", {"BANANA_FAKE_USAGE": ""})
    proc = subprocess.Popen(["/bin/sh", str(launcher), str(binary), "fix", "the", "title"], env=held_env, cwd=root)
    copied = base.parent / ("limits-TOKEN-" + str(proc.pid))
    assert wait_until(copied.is_file), "cached snapshot was not copied"
    snapshot(copied)
    release.touch()
    proc.wait(timeout=30)
    # Let the poller finish before the folder is deleted.
    assert wait_until(lambda: not copied.exists()), "snapshot outlived the agent"
    assert not [path for path in root.glob("limits-TOKEN-*") if path.suffix], "a partial copy was left behind"

    def collect(payload, limits=root / "direct-limits"):
        limits.unlink(missing_ok=True)
        fake = root / "direct-agent"
        fake.write_text("#!/bin/sh\nprintf '%s\\n' " + json.dumps(payload) + "\n")
        fake.chmod(0o700)
        result = subprocess.run(
            ["/bin/sh", str(collector)],
            env=dict(env, BANANA_CURSOR_LIMITS=str(limits), BANANA_CURSOR_BINARY=str(fake)),
        )
        assert result.returncode == 0
        return limits

    weekly = collect(json.dumps(usage))
    snapshot(weekly)
    five = collect(json.dumps({**usage, "period": "5h", "resetsAt": "not-a-date"}))
    stored = json.loads(five.read_text())
    assert set(stored) == {"five_hour"} and "resets_at" not in stored["five_hour"]
    assert stored["five_hour"]["used_percentage"] == 1.5
    for payload in ['{"status":"error"}', '{"status":"ok","usedPercent":101}', "not json"]:
        missing = collect(payload, root / "rejected")
        assert not missing.exists()

print("Cursor usage checks passed: plan snapshot, skipped commands, symlink, cache, and cleanup.")
