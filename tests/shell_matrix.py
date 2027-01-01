"""Actual shell argv and fixture result transport; never load user profiles."""
if not __debug__:
    raise SystemExit("This test requires Python assertions; disable optimization")

import json
import os
import pathlib
import shlex
import shutil
import subprocess
import sys

probe = str(pathlib.Path(sys.argv[1]).resolve())
environment = os.environ.copy()
environment.pop("ENV", None)
environment.pop("BASH_ENV", None)
environment["CLI_MOD_PROBE"] = probe
environment["NO_COLOR"] = "1"

shells = {
    "bash": (["--noprofile", "--norc", "-c"], 'command "$CLI_MOD_PROBE"'),
    "fish": (["--no-config", "-c"], "command $CLI_MOD_PROBE"),
    "zsh": (["-f", "-c"], 'command "$CLI_MOD_PROBE"'),
    "pwsh": (["-NoProfile", "-NonInteractive", "-Command"], "& $env:CLI_MOD_PROBE"),
    "sh": (["-c"], 'command "$CLI_MOD_PROBE"'),
    "nu": (["--no-config-file", "-c"], "^$env.CLI_MOD_PROBE"),
}

executables = {name: shutil.which(name) for name in shells}
missing = [name for name, path in executables.items() if not path]
if missing:
    raise SystemExit("shell-test: missing shells: " + ", ".join(missing))

def quote(shell, value):
    if shell == "fish":
        return "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"
    if shell == "pwsh":
        return "'" + value.replace("'", "''") + "'"
    if shell == "nu":
        return "r#'" + value + "'#"
    return shlex.quote(value)

def execute(shell, args):
    flags, call = shells[shell]
    script = call + " " + " ".join(quote(shell, arg) for arg in args)
    completed = subprocess.run(
        [executables[shell], *flags, script], env=environment,
        capture_output=True, timeout=15, check=False,
    )
    if completed.returncode != 0 or completed.stderr:
        raise RuntimeError(
            f"{shell}: {args!r}: exit={completed.returncode}, stderr={completed.stderr!r}"
        )
    return completed.stdout.decode("utf-8")

dynamic = [
    "Alpha Editor", "Alpha's \"Editor\"", "Alpha $(printf inert)", "Alpha;*", "Alpha 日本語",
]
forwarded = [
    "/bin/not-executed", "--help", "", "two words", "quote'and\"", "$(printf inert)",
    "semi;colon", "x*y", "日本語", "--", "\\backslash",
]
cases = [
    (["complete", "wi"], ["window", "win"]),
    (["complete", "help", "win", ""], ["status", "focus", "f"]),
    (["complete", "win", "f", "-s", "socket path", "--agent=operator", "42", "--warp", "-"],
     ["--x", "--help", "-h"]),
    (["complete", "apps", "Alpha"], dynamic),
    (["complete", "apps", "Alpha's "], ["Alpha's \"Editor\""]),
    (["complete", "win", "f", "--agent=op"],
     ["--agent=operator one", "--agent=operator's \"desk\""]),
    (["complete", "capture", "-"], ["--socket", "-s", "--format", "--grid", "--help", "-h", "--", "-42"]),
    (["complete", "capture", "-42", "--format", "p"], ["ppm", "png"]),
    (["complete", "capture", "-42", "--format=pn"], ["--format=png"]),
    (["complete", "capture", "-42", "--grid", "4"], ["42"]),
    (["complete", "capture", "-42", "--grid", "--fo"], ["--format"]),
    (["complete", "capture", "-42", "--grid", ""], ["--socket", "--format", "--help", "42"]),
]
expected_schema = subprocess.check_output([probe, "__cli_describe_v1"], timeout=5).decode("utf-8")
for shell in shells:
    assert json.loads(execute(shell, ["__cli_describe_v1"])) == json.loads(expected_schema)
    for args, expected in cases:
        actual = [json.loads(line)["value"] for line in execute(shell, args).splitlines()]
        if actual != expected:
            raise AssertionError(f"{shell}: {args!r}: {actual!r} != {expected!r}")
    actual = json.loads(execute(shell, ["run", "launch", "--", *forwarded]))
    if actual != forwarded:
        raise AssertionError(f"{shell}: forwarded arguments changed: {actual!r}")
    print(f"{shell}: {len(cases)+2}/{len(cases)+2} PASS", flush=True)
print(f"Total: {len(shells)*(len(cases)+2)}/{len(shells)*(len(cases)+2)} PASS")
