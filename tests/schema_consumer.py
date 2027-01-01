"""Discover the synthetic executable's grammar as an independent JSON consumer."""
if not __debug__:
    raise SystemExit("This test requires Python assertions; disable optimization")

import json
import pathlib
import subprocess
import sys

PROBE = str(pathlib.Path(sys.argv[1]).resolve())


def run(*args):
    result = subprocess.run([PROBE, *args], capture_output=True, timeout=5, check=True)
    if result.stderr:
        raise AssertionError(result.stderr)
    return result.stdout


raw = run("__cli_describe_v1")
assert raw.endswith(b"\n") and raw.count(b"\n") == 1
assert raw == run("__cli_describe_v1")
schema = json.loads(raw)
assert schema["schema"] == "cli-mod/grammar/v1"
assert schema["limits"] == {"tokens": 256, "bytes": 1048576}
syntax = schema["syntax"]
nodes = {tuple(node["path"]): node for node in schema["commands"]}
assert len(nodes) == len(schema["commands"])
assert len(nodes) == 7

# Build invocation tokens from the discovered declarations, not a hand-maintained
# command catalogue. The root path segment names the grammar, not an argv token.
def ancestry(path):
    return [nodes[path[:depth]] for depth in range(1, len(path) + 1)]


def value_for(spec):
    if spec["choices"]:
        return spec["choices"][0]["value"]
    return {"text": "example", "signed": "-42", "unsigned": "42"}[spec["kind"]]


def admit(argv, path, forwarded=()):
    result = json.loads(run("admit", *argv))
    assert result == {"result": "invoke", "path": list(path), "forwarded": list(forwarded)}, (argv, result)


def fail(argv, code):
    assert json.loads(run("admit", *argv)) == {"result": "failure", "code": code}, argv


counts = {"help": 0, "invocations": 0, "aliases": 0, "choices": 0, "rejections": 0}
for path, node in nodes.items():
    ancestors = ancestry(path)
    # Remove branch exclusions before appending any independently declared
    # options; retain declaring depth so a previously admitted excluded option
    # can be tested without a hard-coded command list.
    visible = []
    excluded = []
    for depth, ancestor in enumerate(ancestors):
        visible = [(owner, opt) for owner, opt in visible if opt["inherited"]]
        for name in ancestor.get("exclude_inherited", []):
            matches = [(owner, opt) for owner, opt in visible if opt["name"] == name]
            assert len(matches) == 1
            excluded.extend(matches)
            visible = [(owner, opt) for owner, opt in visible if opt["name"] != name]
        visible.extend((depth, opt) for opt in ancestor["options"])
    options = [opt for _, opt in visible]
    base = list(path[1:])
    # Help must work even when the command's required inputs are absent.
    for spelling in (base + [syntax["help_options"][-1]], [syntax["help_command"], *base]):
        assert json.loads(run("admit", *spelling)) == {"result": "help", "path": list(path)}
        counts["help"] += 1
    if not node["executable"]:
        assert json.loads(run("admit", *base)) == {"result": "help", "path": list(path)}
        counts["help"] += 1
        continue
    positional = [value_for(arg) for arg in node["arguments"] for _ in range(int(arg["min"]))]
    required = [opt for opt in options if opt["required"]]

    def option_tokens(opt, value=None, short=False):
        name = syntax["short_option_prefix"] + opt["short"] if short else syntax["long_option_prefix"] + opt["name"]
        if opt["kind"] == "flag":
            return [name]
        return [name, value_for(opt) if value is None else value]

    mandatory = [token for opt in required for token in option_tokens(opt)]
    invocation = base + mandatory + positional
    admit(invocation, path)
    counts["invocations"] += 1
    for owner, opt in excluded:
        # Insert at the declaring group before routing to the excluded branch.
        fail(base[:owner] + option_tokens(opt) + base[owner:] + mandatory + positional, "unexpected_argument")
        counts["rejections"] += 1
        if not any(current["name"] == opt["name"] for current in options):
            fail(invocation + option_tokens(opt), "unknown_option")
            counts["rejections"] += 1
    # Options marked inherited are usable before child routing, not just at a leaf.
    for opt in options:
        if opt["required"]:
            missing = [token for other in required if other is not opt for token in option_tokens(other)]
            fail(base + missing + positional, "missing_option")
            counts["rejections"] += 1
        elif opt["inherited"]:
            admit(option_tokens(opt) + invocation, path)
            counts["invocations"] += 1
        else:
            admit(invocation + option_tokens(opt), path)
            counts["invocations"] += 1
        if "value_if_omitted" in opt:
            name = syntax["long_option_prefix"] + opt["name"]
            other = [token for item in required if item is not opt for token in option_tokens(item)]
            stem = base + other + positional
            admit(stem + [name], path)
            counts["invocations"] += 1
            fail(stem + [name + "=42"], "unexpected_value")
            counts["rejections"] += 1
            assert opt["value_syntax"] == "next_literal"
        if opt["short"]:
            other = [token for item in required if item is not opt for token in option_tokens(item)]
            admit(base + other + option_tokens(opt, short=True) + positional, path)
            counts["invocations"] += 1
        if opt["choices"]:
            other = [token for item in required if item is not opt for token in option_tokens(item)]
            stem = base + other + positional
            name = syntax["long_option_prefix"] + opt["name"]
            expected = [choice["value"] for choice in opt["choices"]]
            separate = [json.loads(line)["value"] for line in run("complete", *stem, name, "").splitlines()]
            assert separate == expected, (stem, separate, expected)
            counts["choices"] += 1
            attached = [json.loads(line)["value"] for line in run("complete", *stem, name + "=").splitlines()]
            assert attached == [name + "=" + item for item in expected]
            counts["choices"] += 1
            for item in expected:
                admit(stem + option_tokens(opt, item), path)
                admit(stem + [name + syntax["attached_value_separator"] + item], path)
                counts["choices"] += 2
            fail(stem + [name + "=not-a-declared-choice"], "invalid_value")
            counts["rejections"] += 1
    for depth, parent in enumerate(ancestors[1:]):
        for alias in parent["aliases"]:
            spelling = base.copy()
            spelling[depth] = alias
            admit(spelling + mandatory + positional, path)
            counts["aliases"] += 1
    if node["forward"]:
        tail = ["/bin/not-executed", "", "--help", "two words", "--"]
        admit(invocation + [syntax["delimiter"], *tail], path, tail)
        counts["invocations"] += 1
for spelling in syntax["version_options"]:
    assert json.loads(run("admit", spelling)) == {"result": "version"}
    counts["help"] += 1

# This endpoint is exactly standalone; appended tokens are not executable requests.
invalid = subprocess.run([PROBE, "__cli_describe_v1", "extra"], capture_output=True, timeout=5)
assert invalid.returncode != 0 and invalid.stdout == b""
counts["rejections"] += 1
print("Schema-driven consumer: " + ", ".join(f"{key}={count}" for key, count in counts.items()), flush=True)
print(f"Schema-driven consumer: {sum(counts.values())}/{sum(counts.values())} PASS", flush=True)
