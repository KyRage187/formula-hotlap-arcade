"""Experimental controller with different responses to curve entry and exit."""

import math
import sys

from baseline import DriverPopulation, main


class CorneringPopulation(DriverPopulation):
    weight_count = 12

    def targets(self, observation, weights):
        steer_signal, target_speed = super().targets(observation, weights)
        near = observation["lookAheadAngle"]
        far = observation["farLookAheadAngle"]
        offset = observation["trackOffset"] / 32.0
        speed = observation["speed"] / 200.0

        # The relative curvature in the two lookaheads hints at entry or exit.
        approaching = max(0, abs(far) - abs(near))
        opening = max(0, abs(near) - abs(far))
        straight = max(0, 1 - abs(near) - abs(far))

        steer_signal += math.tanh(weights[7]) * speed * offset
        steer_signal += math.tanh(weights[8]) * (far - near)
        target_speed -= 80 * math.tanh(weights[9]) * approaching
        target_speed += 80 * math.tanh(weights[10]) * opening
        target_speed += 35 * math.tanh(weights[11]) * straight
        return steer_signal, max(55.0, target_speed)


if __name__ == "__main__":
    sys.exit(main(CorneringPopulation))
