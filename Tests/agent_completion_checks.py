"""Grok and Codex completion hooks, and the Codex launcher, without the real agents."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

support = Path(__file__).resolve().parents[1] / "Sources/PromptSupport"
hook = support / "agent-completed.sh"
pane = "12345678-1234-1234-1234-123456789ABC"

with tempfile.TemporaryDirectory(prefix="banana agent completion ") as temp:
    root = Path(temp)
    completions = root / "completions"
    env = dict(os.environ, BANANA_LIMITS_BASE=str(root / ("limits-" + pane)), HOME=str(root), CODEX_HOME=str(root / "codex"))

    def events():
        found = [json.loads(path.read_text()) for path in completions.glob(".pending.*.json")]
        for path in completions.glob(".pending.*"):
            path.unlink()
        return found

    def grok(payload, folder=completions):
        result = subprocess.run(["/bin/sh", str(hook), "grok", str(folder)], input=payload, text=True, env=env, capture_output=True)
        assert result.returncode == 0 and not result.stdout, result

    stop = {"hook_event_name": "Stop", "hookEventName": "stop", "sessionId": "59b241d8-5e58-4ff5-b6a1-e14ed86eb470",
            "last_assistant_message": "Rebuilt the **icon** in `App`."}
    grok(json.dumps(stop))
    [event] = events()
    assert event["source"] == "grok" and event["session"] == stop["sessionId"] and "pane" not in event
    assert event["summary"] == "Rebuilt the icon in App."
    # Grok also stops at session end, and while background work continues.
    for skipped in [{**stop, "reason": "shutdown"}, {**stop, "backgroundTasks": [{"agentType": "x"}]},
                    {**stop, "hook_event_name": "StopFailure"}, {**stop, "sessionId": "../escape"}, "not json"]:
        grok(skipped if isinstance(skipped, str) else json.dumps(skipped))
    grok(json.dumps(stop), folder=root / "elsewhere")
    assert not events() and not (root / "elsewhere").exists()

    def codex_hook(payload):
        result = subprocess.run(["/bin/sh", str(hook), "codex", payload], env=env, capture_output=True, text=True)
        assert result.returncode == 0 and not result.stdout, result

    codex_hook(json.dumps({"type": "agent-turn-complete", "last-assistant-message": "All tests pass."}))
    [event] = events()
    assert event == {"pane": pane, "timestamp": event["timestamp"], "source": "codex", "summary": "All tests pass."}
    codex_hook(json.dumps({"type": "approval-requested"}))
    assert not events()

    # The launcher adds a notify program only for interactive sessions.
    fake = root / "fake-codex"
    fake.write_text("#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n")
    fake.chmod(0o700)

    def launch(*args):
        output = subprocess.check_output(["/bin/sh", str(support / "codex-launch.sh"), str(fake), *args], env=env, cwd=root)
        return json.loads(output)

    args = launch("fix the bug")
    assert args[0] == "-c" and args[2:] == ["fix the bug"]
    assert args[1] == 'notify=["/bin/sh", "%s", "codex"]' % hook
    assert launch("resume", "--last")[2:] == ["resume", "--last"]
    for plain in [("exec", "hi"), ("login",), ("--version",), ("-c", "notify=[]")]:
        assert launch(*plain) == list(plain)
    (root / "codex").mkdir()
    (root / "codex/config.toml").write_text('model = "x"\nnotify = ["notify-send"]\n')
    assert launch("hello") == ["hello"]

print("Agent completion checks passed: Grok sessions and skipped stops, Codex turns, and the Codex launcher.")
