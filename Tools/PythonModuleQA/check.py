"""Check the independent adapter with fixed protocol inputs, without the simulator."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


SOURCE = Path(__file__).resolve().parent
PURECMA_SHA256 = "3624f1e9bd98989a90d5e9ca52886102e1c7c7500b6e3a7e56b925cd2a17d7a9"
DRIVER_IDS = tuple(range(1, 21))


def observation(driver_id, heading):
    return {"id": driver_id, "x": 400, "y": 150, "heading": 0.25,
            "speed": 145 + driver_id % 5 * 4, "progress": 75,
            "trackOffset": driver_id - 10, "headingError": heading,
            "lookAheadAngle": heading * 0.25, "farLookAheadAngle": heading * 0.5,
            "sector": 0}


def run_probe(staging, results):
    start = {"type": "start", "version": 1, "driverCount": len(DRIVER_IDS), "seed": "187",
             "settings": {"mutation": 0.18}}
    finish_first = {"type": "nextGeneration", "generation": 1, "results": results}

    def actions(generation, tick, heading):
        return {"type": "actions", "generation": generation, "tick": tick,
                "observations": [observation(driver_id, heading) for driver_id in DRIVER_IDS]}

    initial_probe = actions(1, 0, 0.4)
    new_probes = [actions(2, tick, heading) for tick, heading in enumerate((-0.8, -0.2, 0.4, 0.9))]
    requests = (start, initial_probe, finish_first, *new_probes)
    execution = subprocess.run([sys.executable, "-B", "train.py"], cwd=staging,
                               input="".join(json.dumps(row) + "\n" for row in requests),
                               text=True, capture_output=True, timeout=10, check=False)
    if execution.returncode:
        raise RuntimeError(f"Adapter ended with status {execution.returncode}: {execution.stdout}")

    replies = [json.loads(line) for line in execution.stdout.splitlines()]
    if len(replies) != len(requests) or replies[0] != {"type": "ready", "version": 1} or replies[2] != {"type": "ack"}:
        raise RuntimeError(f"Unexpected protocol replies: {replies}")
    action_batches = [replies[1], *replies[3:]]
    for batch in action_batches:
        if batch["type"] != "actions" or sorted(action["id"] for action in batch["actions"]) != list(DRIVER_IDS):
            raise RuntimeError(f"Expected exactly one action for each of the 20 drivers: {batch}")
        for action in batch["actions"]:
            if type(action["steering"]) is not int or action["steering"] not in (-1, 0, 1) or type(action["brake"]) is not bool:
                raise RuntimeError(f"Invalid action: {action}")
    return action_batches[0], action_batches[1:], execution.stderr.strip()


def check_adapter(staging):
    dnf = [{"id": driver_id, "sector": 1, "impacts": 2, "splits": [4.6],
            "progress": 470 + driver_id * 30} for driver_id in DRIVER_IDS]
    reversed_dnf = [{**row, "progress": opposite["progress"]} for row, opposite in zip(dnf, reversed(dnf))]
    first, second, progress_log = run_probe(staging, dnf)
    repeat_first, repeat_second, _ = run_probe(staging, dnf)
    changed_first, changed_second, _ = run_probe(staging, reversed_dnf)
    if first != repeat_first or second != repeat_second:
        raise RuntimeError("An identical seed and protocol fixture did not reproduce the same actions.")
    if first != changed_first or second == changed_second:
        raise RuntimeError("Changing only generation 1 results did not change generation 2 decisions.")

    finish = {**dnf[0], "sector": 6, "splits": [2.1, 4.0, 5.9, 7.8, 9.2], "time": 10.8,
              "progress": 2400}
    _, _, time_log = run_probe(staging, [finish, *dnf[1:]])
    if "progress=1070.000" not in progress_log or "time=10.800" not in time_log:
        raise RuntimeError("Unexpected ranking diagnostics")
    print("PASS: seeded 20-driver JSON Lines adapter, valid actions, DNF feedback changes generation 2, finish ranked first")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("purecma", type=Path, help="Path to the pinned, unmodified r4.4.4 purecma.py")
    parser.add_argument("--cornering", action="store_true", help="Check the experimental cornering controller")
    parser.add_argument("--export", type=Path, help="Save this checked module to a new directory for game import")
    args = parser.parse_args()
    upstream = args.purecma.read_bytes()
    digest = hashlib.sha256(upstream).hexdigest()
    if digest != PURECMA_SHA256:
        parser.exit(1, f"Unexpected purecma.py checksum: {digest}\n")
    with tempfile.TemporaryDirectory(prefix="hotlap-python-module-") as folder:
        staging = Path(folder)
        for name in ("module.json", "train.py"):
            shutil.copyfile(SOURCE / name, staging / name)
        if args.cornering:
            (staging / "train.py").rename(staging / "baseline.py")
            shutil.copyfile(SOURCE / "cornering.py", staging / "train.py")
            manifest_path = staging / "module.json"
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            manifest.update(id="python-purecma-cornering", name="Python · CMA-ES Kurvenregler",
                            modelDescription="CMA-ES trainiert einen Regler für Kurvenein- und -ausfahrt.")
            manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        (staging / "purecma.py").write_bytes(upstream)
        check_adapter(staging)
        if args.export is not None:
            shutil.copytree(staging, args.export)
            print(f"Importable Python module: {args.export.resolve()}")


if __name__ == "__main__":
    main()
