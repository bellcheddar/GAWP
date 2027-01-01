"""The built test bundles, one SUITE per process, from one queue.

    python3 -I scripts/test-pool.py <out-dir> <bundle.xctest> ...

**WHY.** `test-fast.sh` ran each bundle as one process, all eight at once,
and the gate's test stage took as long as the slowest: 1,226 s for
GAWPRenderTests on 2027-01-01, where its tests' own durations sum to
2,428 s. A bundle is one process, and inside it the suites that must not
overlap (`.serialized`, and everything that waits on the one Metal
device's queue) ran behind one another while most of 24 cores sat idle.
A process per suite lets the machine schedule them.

**WHAT IT WRITES** is what the loop it replaced wrote, so nothing
downstream changed: `<out>/<Bundle>.log` (every suite's output, in suite
order), `<out>/<Bundle>.rc` and `<out>/<Bundle>.secs`.

**A SUITE THAT NEVER RAN IS A FAILURE, NOT A SMALLER TOTAL.** The bundle
is asked for its tests first (`--list-tests`), each suite is then run
behind a filter, and the number of tests the runs REPORT must equal the
number listed. A filter that matched nothing, a suite whose process died
before its summary, a listing that came back empty: each is rc 1 with a
line saying how many ran of how many.

The order is longest-first, from the durations the last run left in
`.build/test-pool-timings.json`. That file only orders the queue. Nothing
is skipped or trusted because of it, and a missing one is a first run.

`GAWP_TEST_JOBS` sets the number of processes at once.
"""
import concurrent.futures
import json
import os
import re
import subprocess
import sys
import time

ANSI = re.compile(r"\x1b\[[0-9;]*m")
RAN = re.compile(r"Test run with (\d+) tests?")


def tools() -> tuple[str, dict]:
    dev = os.environ.get("DEVELOPER_DIR",
                         "/Applications/Xcode.app/Contents/Developer")
    helper = os.path.join(
        dev, "Toolchains/XcodeDefault.xctoolchain/usr/libexec/swift/pm",
        "swiftpm-testing-helper")
    if not os.access(helper, os.X_OK):
        raise SystemExit(f"  ✘ no swiftpm-testing-helper at {helper}")
    platform = os.path.join(dev, "Platforms/MacOSX.platform/Developer")
    env = dict(os.environ)
    env["DYLD_FRAMEWORK_PATH"] = os.path.join(platform, "Library/Frameworks")
    env["DYLD_LIBRARY_PATH"] = os.path.join(platform, "usr/lib")
    return helper, env


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        raise SystemExit("usage: test-pool.py <out-dir> <bundle.xctest> ...")
    out, bundles = argv[0], argv[1:]
    helper, env = tools()
    jobs = int(os.environ.get("GAWP_TEST_JOBS", "0")) or 12
    cache = ".build/test-pool-timings.json"
    try:
        last = json.load(open(cache, encoding="utf-8"))
    except (OSError, ValueError):
        last = {}

    def run(binary: str, *more: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [helper, "--test-bundle-path", binary,
             "--testing-library", "swift-testing", *more],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace")

    listed: dict[str, int] = {}
    queue = []
    unlisted = []
    for bundle in bundles:
        name = os.path.basename(bundle)[:-len(".xctest")]
        binary = os.path.join(bundle, "Contents/MacOS", name)
        got = run(binary, "--list-tests")
        tests = [l for l in got.stdout.splitlines() if l.startswith(name + ".")]
        if got.returncode != 0 or not tests:
            unlisted.append(name)
            open(os.path.join(out, name + ".log"), "w").write(got.stdout)
            open(os.path.join(out, name + ".rc"), "w").write("1\n")
            open(os.path.join(out, name + ".secs"), "w").write("0\n")
            print(f"  ✘ {name} listed no tests")
            continue
        listed[name] = len(tests)
        suites: dict[str, int] = {}
        for t in tests:
            suite = t.split("/")[0]
            suites[suite] = suites.get(suite, 0) + 1
        for suite in suites:
            queue.append((name, binary, suite))
    queue.sort(key=lambda j: -last.get(j[2], 0.0))

    def one(job):
        name, binary, suite = job
        t0 = time.time()
        got = run(binary, "--filter", "^" + re.escape(suite) + "/")
        return name, suite, got.returncode, got.stdout, time.time() - t0

    t0 = time.time()
    results: dict[str, list] = {n: [] for n in listed}
    took: dict[str, float] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for name, suite, rc, text, secs in pool.map(one, queue):
            results[name].append((suite, rc, text))
            took[suite] = round(secs, 1)
    wall = int(time.time() - t0)

    bad = len(unlisted)
    for name, parts in results.items():
        parts.sort()
        log = "".join(f"── {suite} ──\n{text}\n" for suite, _, text in parts)
        ran = sum(int(n) for n in RAN.findall(ANSI.sub("", log)))
        rc = 1 if any(r != 0 for _, r, _ in parts) else 0
        if ran != listed[name]:
            rc = 1
            log += (f"✘ error: {name} ran {ran} of the {listed[name]} tests "
                    f"it lists — a suite did not run\n")
        bad += rc
        open(os.path.join(out, name + ".log"), "w").write(log)
        open(os.path.join(out, name + ".rc"), "w").write(f"{rc}\n")
        # One clock for all of them now: the bundles share the queue.
        open(os.path.join(out, name + ".secs"), "w").write(
            f"{int(sum(took[s] for s, _, _ in parts))}\n")
    try:
        json.dump(took, open(cache, "w", encoding="utf-8"), indent=0,
                  sort_keys=True)
    except OSError:
        pass
    slow = sorted(took.items(), key=lambda kv: -kv[1])[:6]
    print(f"  {len(queue)} suites in {wall} s, {jobs} at once; the slowest: "
          + ", ".join(f"{s.split('.', 1)[1]} {int(t)} s" for s, t in slow))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
