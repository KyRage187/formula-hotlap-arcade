#!/usr/bin/env python3
"""Serve completed training generations and verified shared drivers."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import uuid
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import BoundedSemaphore, Lock


GENERATION = re.compile(r"generation-([1-9][0-9]{0,2})\.json")
PHYSICS = "kieselring-arcade-250-50-v1"
DRIVERS = "/v1/drivers"


class CatalogFull(Exception):
    """The public catalog reached its storage limit."""


class CatalogServer(ThreadingHTTPServer):
    def __init__(self, address, handler):
        self.connections = BoundedSemaphore(16)
        super().__init__(address, handler)

    def process_request(self, request, client_address):
        if not self.connections.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.connections.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.connections.release()


def verified_driver(submission, trainer, folder, publish_lock, catalog_limit):
    name = submission["name"].strip()
    lap = submission["lap"]
    if not 1 <= len(name) <= 40 or not name.isprintable() or submission["physics"] != PHYSICS:
        raise ValueError("invalid name or physics")
    generation, candidate = lap["generation"], lap["candidateID"]
    if type(generation) is not int or type(candidate) is not int or generation < 1 or candidate < 1:
        raise ValueError("invalid training origin")
    identity = json.dumps([name, generation, candidate, lap["actionCodes"]], separators=(",", ":"))
    driver_id = str(uuid.UUID(bytes=hashlib.sha256(identity.encode()).digest()[:16]))
    with tempfile.TemporaryDirectory(dir=folder) as staging:
        trace = Path(staging) / "lap.json"
        trace.write_text(json.dumps(lap, allow_nan=False), encoding="utf-8")
        verified = subprocess.run([str(trainer), "--verify-replay", str(trace), "--json"],
                                  check=True, timeout=8, capture_output=True)
        record = json.loads(verified.stdout)
        driver = {"id": driver_id, "name": name, "generation": generation,
                  "modelType": f"Geteilt · Kandidat #{candidate}", "record": record}
        output = Path(staging) / "driver.json"
        output.write_text(json.dumps(driver, allow_nan=False), encoding="utf-8")
        target = folder / f"{driver_id}.json"
        with publish_lock:
            if catalog_limit and not target.exists() and sum(1 for _ in folder.glob("*.json")) >= catalog_limit:
                raise CatalogFull
            output.replace(target)
    return summary(driver)


def summary(driver):
    return {"id": driver["id"], "name": driver["name"], "time": driver["record"]["time"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", nargs="?", type=Path, help="Directory containing the trainer's generation JSON files")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--internet", action="store_true", help="Serve only the public driver catalog behind an HTTPS proxy")
    parser.add_argument("--shared", type=Path, help="Storage directory for the shared driver catalog")
    parser.add_argument("--trainer", type=Path, help="Path to MaxTrainer for replay verification")
    args = parser.parse_args()
    run = args.run.resolve() if args.run else None
    folder = args.shared.resolve() if args.shared else None
    trainer = args.trainer.resolve() if args.trainer else None
    if not (run or folder):
        parser.error("provide a run directory or --shared")
    if run and not run.is_dir():
        parser.error("run must be an existing directory")
    if folder and (not trainer or not trainer.is_file() or not os.access(trainer, os.X_OK)):
        parser.error("--shared requires an executable --trainer")
    if args.internet and (not folder or run is not None):
        parser.error("--internet requires --shared and no run directory")
    if folder:
        folder.mkdir(parents=True, exist_ok=True)
    verification_slots = BoundedSemaphore(2)
    publish_lock = Lock()
    catalog_limit = 500 if args.internet else None

    class Handler(BaseHTTPRequestHandler):
        timeout = 5

        def has_catalog(self):
            if folder is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return False
            return True

        def do_GET(self):
            if self.path == DRIVERS or self.path.startswith(DRIVERS + "/"):
                if self.has_catalog():
                    self.list_or_download()
                return
            if run is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            if self.path == "/v1/run":
                generations = sorted(
                    int(match[1])
                    for file in run.iterdir()
                    if (match := GENERATION.fullmatch(file.name)) and file.is_file() and not file.is_symlink()
                )
                payload = json.dumps({
                    "id": run.name,
                    "physics": PHYSICS,
                    "generations": generations,
                }).encode()
            elif self.path.startswith("/v1/"):
                name = self.path.removeprefix("/v1/")
                if not GENERATION.fullmatch(name) and name != "fastest-verified-v1.json":
                    self.send_error(HTTPStatus.NOT_FOUND)
                    return
                path = run / name
                try:
                    if path.is_symlink() or not path.is_file():
                        raise FileNotFoundError
                    payload = path.read_bytes()
                except OSError:
                    self.send_error(HTTPStatus.NOT_FOUND)
                    return
            else:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            self.reply(HTTPStatus.OK, payload)

        def list_or_download(self):
            if self.path == DRIVERS:
                entries = []
                for path in folder.glob("*.json"):
                    try:
                        entries.append(summary(json.loads(path.read_bytes())))
                    except (OSError, ValueError, KeyError, TypeError):
                        continue
                self.reply(HTTPStatus.OK, json.dumps(sorted(entries, key=lambda row: (row["time"], row["id"]))).encode())
                return
            try:
                driver_id = uuid.UUID(self.path.removeprefix(DRIVERS + "/"))
                payload = (folder / f"{driver_id}.json").read_bytes()
            except (ValueError, OSError):
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            self.reply(HTTPStatus.OK, payload)

        def do_POST(self):
            if self.path != DRIVERS:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            if not self.has_catalog():
                return
            if not verification_slots.acquire(blocking=False):
                self.send_error(HTTPStatus.SERVICE_UNAVAILABLE)
                return
            try:
                length = int(self.headers.get("Content-Length", 0))
                if not 0 < length <= 262144:
                    self.send_error(HTTPStatus.REQUEST_ENTITY_TOO_LARGE)
                    return
                entry = verified_driver(json.loads(self.rfile.read(length)), trainer, folder, publish_lock, catalog_limit)
            except CatalogFull:
                self.send_error(HTTPStatus.SERVICE_UNAVAILABLE, "Driver catalog is full")
                return
            except (ValueError, TypeError, KeyError, AttributeError, RecursionError, subprocess.CalledProcessError):
                self.send_error(HTTPStatus.UNPROCESSABLE_ENTITY)
                return
            except (OSError, subprocess.TimeoutExpired):
                self.send_error(HTTPStatus.SERVICE_UNAVAILABLE)
                return
            finally:
                verification_slots.release()
            self.reply(HTTPStatus.CREATED, json.dumps(entry).encode())

        def reply(self, status, payload):
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)

        def log_request(self, code="-", size="-"):
            if str(code) not in {"200", "201"}:
                super().log_request(code, size)

    with CatalogServer(("127.0.0.1", args.port), Handler) as server:
        print(f"Formula Hotlap · http://127.0.0.1:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
