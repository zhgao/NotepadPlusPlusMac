#!/usr/bin/env python3
"""Run Swift regression tests from current sources on macOS."""
import argparse
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--ui", action="store_true", help="also run tests that create AppKit windows")
parser.add_argument("tests", nargs="*", help="optional test filename stems")
args = parser.parse_args()
tests = sorted((root / "Tests").glob("*Tests.swift"))
if args.tests:
    unknown = set(args.tests) - {test.stem for test in tests}
    if unknown:
        parser.error("Unknown tests: " + ", ".join(sorted(unknown)))
    tests = [test for test in tests if test.stem in args.tests]
if not args.ui:
    tests = [test for test in tests if "import AppKit" not in test.read_text()]
if not tests:
    parser.error("No tests selected. AppKit tests require --ui.")

def run(command):
    try:
        result = subprocess.run(command, cwd=root, text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=90)
    except subprocess.TimeoutExpired as error:
        output = error.stdout or b""
        if isinstance(output, bytes):
            output = output.decode(errors="replace")
        print(output, flush=True)
        print(f"Timed out after {error.timeout}s: {command[-1]}", flush=True)
        raise SystemExit(124)
    if result.returncode:
        print(result.stdout, flush=True)
        raise SystemExit(result.returncode)
    return result.stdout

with tempfile.TemporaryDirectory(prefix="notemac-regression-") as directory:
    build = Path(directory)
    sources = sorted(path for path in (root / "Editor").glob("*.swift") if path.name != "main.swift")
    common = ["swiftc", "-module-cache-path", str(build / "cache")]
    print("Building current editor sources for regression tests", flush=True)
    run(common + ["-parse-as-library", "-enable-testing", "-emit-library", "-emit-module",
                  "-module-name", "NoteMacRegression", *map(str, sources),
                  "-emit-module-path", str(build / "NoteMacRegression.swiftmodule"),
                  "-o", str(build / "libNoteMacRegression.dylib")])
    for test in tests:
        wrapper = build / test.name
        wrapper.write_text("@testable import NoteMacRegression\n" + test.read_text())
        executable = build / test.stem
        run(common + ["-parse-as-library", "-I", str(build), "-L", str(build),
                      "-lNoteMacRegression", "-Xlinker", "-rpath", "-Xlinker", str(build),
                      str(wrapper), "-o", str(executable)])
        output = run([str(executable)])
        print(f"PASS {test.stem}", flush=True)
    print(f"Passed {len(tests)} test programs", flush=True)
