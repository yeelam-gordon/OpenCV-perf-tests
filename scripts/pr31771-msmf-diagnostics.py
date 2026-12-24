import collections
import json
import re
import sys
from pathlib import Path


evidence, workspace = map(Path, sys.argv[1:])
diagnostic = re.compile(
    r"^\s*(?:(?:\d\d:\d\d:\d\d(?:\.\d+)?\s+)?\d+>\s*)?"
    r"(?P<location>.+?)\s*:\s*(?P<severity>warning|(?:fatal )?error)\s+"
    r"(?P<code>[A-Z]+\d+)\s*:\s*(?P<message>.+)$", re.I
)
cl = re.compile(r'(?P<compiler>[A-Z]:[\\/].*?[\\/](?:HostX64)[\\/]x64[\\/]cl\.exe)"?\s', re.I)
suffix = re.compile(r'\s+(?:\[[^\]\r\n]+\.(?:vcxproj|proj|sln|targets)\]|\(TaskId:\d+\))$', re.I)
prefix = re.escape(str(workspace).replace("\\", "/").rstrip("/") + "/")
problems = []


def canonical(text):
    for arm in ("ON", "OFF"):
        root = str(workspace / f"build-{arm}")
        for spelling in (root, root.replace("\\", "/")):
            text = re.sub(re.escape(spelling), "<build>", text, flags=re.I)
    if re.match(prefix, text.replace("\\", "/"), re.I):
        text = re.sub(prefix, "", text.replace("\\", "/"), count=1, flags=re.I)
    return text


def group(row):
    if "STL4017" in row[3]:
        return "STL4017"
    return {"C4996": "other C4996", "C4005": "macro redefinition",
            "C4068": "C4068"}.get(row[2], "other")


def flag(command, name):
    return bool(re.search(rf'(?:^|\s)/{name}(?:\b|")', command, re.I))


def analyze(arm):
    warnings, errors, commands = set(), set(), set()
    logs = evidence / f"msbuild-{arm}.log"
    if not logs.exists():
        problems.append(f"{arm}: missing native build log")
        return warnings, errors, None
    with logs.open(encoding="utf-8-sig", errors="replace") as stream:
        for line in stream:
            line = line.rstrip()
            match = diagnostic.match(line)
            if match:
                loc, severity, code, message = match.groups()
                old = None
                while old != message:
                    old, message = message, suffix.sub("", message)
                row = (canonical(loc.strip()), severity.lower(), code.upper(), canonical(message))
                (warnings if row[1] == "warning" else errors).add(row)
            if re.search(r'[\\/]cap_msmf\.cpp(?:["\s]|$)', line, re.I):
                tool = cl.search(line)
                if tool:
                    commands.add(suffix.sub("", line[tool.start():]).strip())
    with (evidence / f"cap-msmf-command-{arm}.log").open("w", encoding="utf-8") as file:
        for command in sorted(commands):
            print(command, file=file)
            print(f"{arm} executed cap_msmf.cpp: {command}")
    if len(commands) != 1:
        problems.append(f"{arm}: expected one distinct native cap_msmf.cpp command, got {len(commands)}")
        return warnings, errors, None
    command = next(iter(commands))
    for name in ("HAVE_MSMF", "HAVE_MSMF_DXVA"):
        if not re.search(rf'(?:^|\s)/D\s*"?{name}"?(?:[=\s]|$)', command):
            problems.append(f"{arm}: cap_msmf.cpp lacks /D{name}")
    require = (r'/std:c\+\+17(?:\s|$)', r'opencv_world\.dir[\\/]Release')
    for pattern in require:
        if not re.search(pattern, command, re.I):
            problems.append(f"{arm}: cap_msmf.cpp command lacks {pattern}")
    if re.search(r'(?:^|\s)/W(?:X(?:\s|$)|E\d+)', command, re.I):
        problems.append(f"{arm}: unexpected warnings-as-errors switch for cap_msmf.cpp")
    if arm == "ON":
        if not (flag(command, "Yu") and flag(command, "FI") and "cmake_pch.hxx" in command):
            problems.append("ON: cap_msmf.cpp did not use /Yu and /FI for world PCH")
        wrapper = evidence / "cmake_pch-ON.hxx"
        if not wrapper.exists() or "opencv2/core.hpp" not in wrapper.read_text(encoding="utf-8-sig"):
            problems.append("ON: generated world PCH wrapper does not contain core.hpp")
    elif any(flag(command, name) for name in ("Yu", "Yc", "FI")) or "cmake_pch" in command:
        problems.append("OFF: cap_msmf.cpp unexpectedly used a PCH argument")
    return warnings, errors, cl.search(command)["compiler"]


def report(title, rows):
    files = {re.sub(r'\(\d+(?:,\d+)*\)$', '', row[0]) for row in rows}
    print(f"\n{title}: {len(rows)} distinct diagnostics, {len(files)} locations/files")
    if rows:
        print(dict(sorted(collections.Counter(group(row) for row in rows).items())))
        for location, severity, code, message in sorted(rows):
            print(f"  {location}: {severity} {code}: {message}")


results = json.loads((evidence / "results.json").read_text(encoding="utf-8-sig"))
off, off_errors, off_compiler = analyze("OFF")
on, on_errors, on_compiler = analyze("ON")
if off_compiler != on_compiler:
    problems.append("Arms did not use the same cl.exe")
for arm, result in results.items():
    print(f"{arm}: configure={result['configure']} build={result['build']} "
          f"world DLL={result['worldDll']} MSMF object={result['msmfObject']}")
    if result["configure"] != 0 or not result["msmfObject"]:
        problems.append(f"{arm}: no successful configure and compiled built-in MSMF object")
    if result["build"] == 0 and not result["worldDll"]:
        problems.append(f"{arm}: successful build did not produce the world DLL")
    if result["build"] is None:
        problems.append(f"{arm}: native build was not executed")

with (evidence / "warning-comparison.txt").open("w", encoding="utf-8") as output:
    original = sys.stdout
    try:
        sys.stdout = output
        report("OFF warnings", off)
        report("ON warnings", on)
        report("PCH ON only", on - off)
        report("PCH OFF only", off - on)
        report("OFF errors", off_errors)
        report("ON errors", on_errors)
        for problem in problems:
            print(f"Evidence check failed: {problem}")
    finally:
        sys.stdout = original
print((evidence / "warning-comparison.txt").read_text(encoding="utf-8"))
if problems:
    sys.exit(1)
