"""Check a packaged Windows game's Swift core against the existing reference replay."""
import json
import subprocess
import sys
from pathlib import Path


def check(core, fixture):
    lap = json.loads(fixture.read_text(encoding="utf-8"))
    requests = [json.dumps({"ticks": 1, "code": code}) for code in lap["actionCodes"]]
    result = subprocess.run([core], input="\n".join(requests + ["quit", ""]),
                            capture_output=True, text=True, encoding="utf-8",
                            timeout=30, check=True)
    lines = result.stdout.splitlines()
    assert len(lines) == len(requests) + 1, result.stderr
    circuit = json.loads(lines[0])
    assert len(circuit["points"]) > 50 and circuit["width"] > 0
    finished = [frame["lastLap"] for line in lines[1:] if "lastLap" in (frame := json.loads(line))]
    assert len(finished) == 1
    actual, expected = finished[0], lap["record"]
    assert abs(actual["time"] - expected["time"]) < 1e-8
    assert len(actual["splits"]) == len(expected["splits"])
    assert all(abs(a - b) < 1e-8 for a, b in zip(actual["splits"], expected["splits"]))
    assert len(actual["replay"]) == len(expected["replay"])
    for a, b in zip(actual["replay"], expected["replay"]):
        for key, tolerance in (("time", 1e-8), ("x", 1e-6), ("y", 1e-6), ("heading", 1e-8)):
            assert abs(a[key] - b[key]) < tolerance, key
        assert a.get("impact", False) == b.get("impact", False)
    print(f"PASS Windows game core: {actual['time']:.9f} s, sectors and replay match.")


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
