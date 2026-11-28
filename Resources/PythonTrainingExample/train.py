#!/usr/bin/env python3
"""Minimal v1 adapter. The simulator stays inside Formula Hotlap."""
import json
import math
import random
import sys


def clamp(value, low, high):
    return min(high, max(low, value))


def reply(kind, **payload):
    print(json.dumps({"type": kind, **payload}, allow_nan=False, separators=(",", ":")), flush=True)


class Example:
    def __init__(self, driver_count, seed, settings):
        self.driver_count = driver_count
        self.rng = random.Random(seed)
        self.mutation = settings["mutation"]
        self.policies = [
            (self.rng.uniform(0.05, 0.25),
             self.rng.uniform(108.0, 186.0))
            for _ in range(driver_count)
        ]

    def actions(self, observations):
        actions = []
        for observation in observations:
            driver = observation["id"]
            steering_threshold, curve_speed = self.policies[driver - 1]
            error = math.atan2(
                math.sin(observation["headingError"]), math.cos(observation["headingError"])
            )
            steering = 1 if error > steering_threshold else -1 if error < -steering_threshold else 0
            turn = max(abs(observation["lookAheadAngle"]), 0.55 * abs(observation["farLookAheadAngle"]))
            target = max(60.0, curve_speed / (1.0 + turn))
            actions.append({"id": driver, "steering": steering, "brake": observation["speed"] > target})
        return actions

    def next_generation(self, results):
        def ranking(result):
            time = result.get("time")
            if time is not None:
                return 0, time + 0.025 * result["impacts"], result["id"]
            return 1, -result["progress"], result["id"]

        elites = sorted(results, key=ranking)[:max(1, self.driver_count // 4)]
        parents = [self.policies[row["id"] - 1] for row in elites]
        self.policies = [parents[0]]
        while len(self.policies) < self.driver_count:
            threshold, curve_speed = self.rng.choice(parents)
            self.policies.append((
                clamp(self.rng.gauss(threshold, self.mutation), 0.02, 0.45),
                clamp(self.rng.gauss(curve_speed, 125 * self.mutation), 75.0, 235.0)
            ))


def main():
    example = None
    for line in sys.stdin:
        try:
            message = json.loads(line)
            kind = message["type"]
            if kind == "start" and message["version"] == 1 and example is None:
                example = Example(message["driverCount"], int(message["seed"]), message["settings"])
                reply("ready", version=1)
            elif kind == "actions" and example is not None:
                reply("actions", actions=example.actions(message["observations"]))
            elif kind == "nextGeneration" and example is not None:
                example.next_generation(message["results"])
                reply("ack")
            else:
                raise ValueError("Unbekannte Anfrage für den aktuellen Protokollzustand")
        except (KeyError, IndexError, TypeError, ValueError) as error:
            reply("error", message=str(error))
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
