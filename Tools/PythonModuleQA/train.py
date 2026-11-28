"""Formula Hotlap training protocol v1 adapter for standalone purecma."""

import json
import math
import random
import sys


def send(message_type, **fields):
    print(json.dumps({"type": message_type, **fields}, allow_nan=False), flush=True)


class DriverPopulation:
    weight_count = 7

    def __init__(self, driver_count, seed, mutation):
        from purecma import CMAES

        random_source = random.Random(seed)
        centers = [random_source.uniform(-0.1, 0.1) for _ in range(self.weight_count)]
        self.optimizer = CMAES(centers, mutation, popsize=driver_count,
                               randn=random_source.normalvariate)
        self.candidates = self.optimizer.ask()
        self.generation = 1

    def action(self, observation):
        driver_id = observation["id"]
        weights = self.candidates[driver_id - 1]
        steer_signal, target_speed = self.targets(observation, weights)
        steering = int(steer_signal > 0.1) - int(steer_signal < -0.1)
        return {"id": driver_id, "steering": steering, "brake": observation["speed"] > target_speed}

    def targets(self, observation, weights):
        heading = observation["headingError"]
        offset = observation["trackOffset"] / 32.0
        near_turn = observation["lookAheadAngle"]
        far_turn = observation["farLookAheadAngle"]

        steer_signal = (weights[0] * heading + weights[1] * offset
                        + weights[2] * near_turn + weights[3] * far_turn + weights[4])
        straight_speed = 150.0 + 65.0 * math.tanh(weights[5])
        corner_penalty = (35.0 + 25.0 * math.tanh(weights[6])) * max(abs(near_turn), abs(far_turn))
        target_speed = max(55.0, straight_speed - corner_penalty)
        return steer_signal, target_speed

    def next_generation(self, results):
        def objective(result):
            time = result.get("time")
            return (0, time) if time is not None else (1, -result["progress"])

        by_id = {result["id"]: objective(result) for result in results}
        driver_ids = range(1, len(self.candidates) + 1)
        if len(results) != len(self.candidates) or by_id.keys() != set(driver_ids):
            raise ValueError("Ein Ergebnis pro Fahrer ist für CMA-ES erforderlich.")
        rank = {score: index for index, score in enumerate(sorted(set(by_id.values())))}
        self.optimizer.tell(self.candidates, [rank[by_id[driver_id]] for driver_id in driver_ids])
        self.candidates = self.optimizer.ask()

        best = min(by_id.values())
        label, value = ("time", best[1]) if best[0] == 0 else ("progress", -best[1])
        print(f"CMA-ES · Generation {self.generation} · {label}={value:.3f}", file=sys.stderr, flush=True)
        self.generation += 1


def main(population_type=DriverPopulation):
    population = None
    for line in sys.stdin:
        try:
            message = json.loads(line)
            kind = message["type"]
            if kind == "start" and message["version"] == 1 and population is None:
                population = population_type(message["driverCount"], int(message["seed"]),
                                             message["settings"]["mutation"])
                send("ready", version=1)
            elif population is None or message["generation"] != population.generation:
                raise ValueError("Unerwartete Generation für das CMA-ES-Modul.")
            elif kind == "actions":
                send("actions", actions=[population.action(row) for row in message["observations"]])
            elif kind == "nextGeneration":
                population.next_generation(message["results"])
                send("ack")
            else:
                raise ValueError(f"Unbekannte Nachricht: {kind}")
        except (ImportError, KeyError, IndexError, TypeError, ValueError, RuntimeError) as error:
            send("error", message=str(error))
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
