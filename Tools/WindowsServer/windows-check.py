"""Check the Formula Hotlap verifier and loopback server."""

import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
from urllib.error import HTTPError
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parent
TEST_LAP = ROOT / "test-data/reference-lap.json"
SERVER = ROOT / "training-server.py"
BIN = ROOT / "build" / ("MaxTrainer.exe" if os.name == "nt" else "MaxTrainer")


def command(args, log):
    result = subprocess.run(args, cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=300)
    output = "\n".join(part.strip() for part in (result.stdout, result.stderr) if part.strip())
    log(output or f"Exit code {result.returncode}")
    result.check_returncode()


def request(url, suffix="", payload=None, status=200):
    body = None if payload is None else json.dumps(payload).encode("utf-8")
    try:
        with urlopen(Request(url + suffix, data=body, headers={"Content-Type": "application/json"}), timeout=15) as response:
            if response.status != status:
                raise RuntimeError(f"Expected HTTP {status}, got {response.status}")
            return json.load(response)
    except HTTPError as error:
        if status == error.code:
            return None
        raise


def verify_round_trip(environment, log):
    with tempfile.TemporaryDirectory(prefix="hotlap-catalog-") as catalog:
        arguments = [sys.executable, SERVER, "--internet", "--shared", catalog, "--trainer", BIN, "--port", "0"]
        with subprocess.Popen(arguments, cwd=ROOT, stdout=subprocess.PIPE, env=environment,
                              encoding="utf-8", errors="replace") as server:
            try:
                startup = server.stdout.readline().strip()
                if "http://127.0.0.1:" not in startup:
                    raise RuntimeError(f"Server startup failed: {startup}")
                url = startup.split()[-1] + "/v1/drivers"
                request(url.removesuffix("/drivers"), "/run", status=404)
                lap = json.loads(TEST_LAP.read_text(encoding="utf-8"))
                checked = subprocess.run([BIN, "--verify-replay", TEST_LAP, "--json"],
                                         check=True, capture_output=True, env=environment, timeout=15)
                canonical = json.loads(checked.stdout)
                payload = {"name": "Kieselring Referenz", "physics": "kieselring-arcade-250-50-v1", "lap": lap}
                bad_record = {**lap["record"], "time": lap["record"]["time"] - 0.100}
                request(url, payload={**payload, "lap": {**lap, "record": bad_record}}, status=422)
                bad_replay = list(lap["record"]["replay"])
                bad_replay[0] = {**bad_replay[0], "x": bad_replay[0]["x"] + 0.01}
                bad_record = {**lap["record"], "replay": bad_replay}
                request(url, payload={**payload, "lap": {**lap, "record": bad_record}}, status=422)
                if request(url) != []:
                    raise RuntimeError("Rejected lap was added to the catalog")
                rounded_record = {**lap["record"], "time": lap["record"]["time"] + 1e-10}
                submitted = request(url, payload={**payload, "lap": {**lap, "record": rounded_record}}, status=201)
                if request(url) != [submitted]:
                    raise RuntimeError("Verified driver was not listed")
                downloaded = request(url, "/" + submitted["id"])
                if downloaded["record"] != canonical:
                    raise RuntimeError("Downloaded ghost differs from the verified record")
                log("PASS server: POST, catalog, canonical replay, and rejection of changed time and pose.")
            finally:
                server.terminate()


def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--prebuilt", action="store_true", help="Use the packaged verifier without a compiler")
    options.add_argument("--serve", action="store_true", help="Start the loopback server after a passed check")
    options.add_argument("--port", type=int, default=8765)
    args = options.parse_args()
    result_path = ROOT / "test-result.txt"
    environment = dict(os.environ)
    environment["PYTHONIOENCODING"] = "utf-8"

    with result_path.open("w", encoding="utf-8") as result:
        def log(message):
            print(message, flush=True)
            print(message, file=result, flush=True)

        try:
            log(f"Platform: {sys.platform}; Python {sys.version.split()[0]}; architecture: {platform.machine()}")
            if sys.version_info < (3, 9):
                raise RuntimeError("Python 3.9 or newer is required")
            if not args.prebuilt:
                compiler = shutil.which("swiftc")
                if not compiler:
                    raise RuntimeError("Swift compiler not found. Use the prebuilt artifact or install the toolchain.")
                command([compiler, "--version"], log)
                BIN.parent.mkdir(exist_ok=True)
                sources = [str(ROOT / "sources" / filename) for filename in
                           ("Driving.swift", "LapTrace.swift", "MaxPolicy.swift", "MaxTrainer.swift")]
                command([compiler, "-O", "-warnings-as-errors", "-D", "HOTLAP_PORTABLE_SIMD", *sources, "-o", BIN], log)
            if not BIN.is_file():
                raise RuntimeError(f"Packaged verifier missing: {BIN.name}")
            log("Checking verifier from the package.")
            command([BIN, "--verify-replay", TEST_LAP], log)
            verify_round_trip(environment, log)
            log("PASS Windows handoff." if os.name == "nt" else "PASS local preflight. Windows still needs its own run.")
        except (OSError, ValueError, RuntimeError, KeyError, subprocess.SubprocessError) as error:
            log(f"FAIL: {error}")
            return 1

    if args.serve:
        return subprocess.call([sys.executable, SERVER, "--shared", ROOT / "shared-drivers",
                                "--trainer", BIN, "--port", str(args.port)], cwd=ROOT, env=environment)
    return 0


if __name__ == "__main__":
    sys.exit(main())
