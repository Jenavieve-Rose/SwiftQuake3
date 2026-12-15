// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Networking

extension Trajectory {
    /// Returns where the trajectory is at `time` (`BG_EvaluateTrajectory`, `bg_misc.c`).
    ///
    /// The arithmetic is the bytecode's, so the server and a client agree to the bit. A gravity trajectory falls
    /// at ``GameRules/defaultGravity`` whatever the level's gravity.
    ///
    /// ```swift
    /// let place = entity.position.position(at: serverTime)
    /// ```
    ///
    /// - Parameter time: The time, in milliseconds, in the same clock as the trajectory's own time.
    /// - Returns: The place; the base for a kind id doesn't know, where id stops the game.
    public func position(at time: Int32) -> Vector3 {
        switch motion {
        case .linear:
            return base + delta * (Float(time &- self.time) * 0.001)
        case .sine:
            let phase = GameMath.sine(Float(time &- self.time) / Float(duration) * GameMath.pi * 2)
            return base + delta * phase
        case .linearStop:
            let end = self.time &+ duration
            var seconds = Float((time > end ? end : time) &- self.time) * 0.001
            if seconds < 0 { seconds = 0 }
            return base + delta * seconds
        case .gravity:
            let seconds = Float(time &- self.time) * 0.001
            var result = base + delta * seconds
            result.z -= 0.5 * Float(GameRules.defaultGravity) * seconds * seconds
            return result
        case .stationary, .interpolate, nil:
            return base
        }
    }

    /// Returns how fast the trajectory moves at `time` (`BG_EvaluateTrajectoryDelta`, `bg_misc.c`).
    ///
    /// - Parameter time: The time, in milliseconds.
    /// - Returns: The velocity in units a second; zero for a kind id doesn't know, where id stops the game.
    public func velocity(at time: Int32) -> Vector3 {
        switch motion {
        case .linear:
            return delta
        case .sine:
            let phase = GameMath.cosine(Float(time &- self.time) / Float(duration) * GameMath.pi * 2) * 0.5
            return delta * phase
        case .linearStop:
            return time > self.time &+ duration ? .zero : delta
        case .gravity:
            var result = delta
            result.z -= Float(GameRules.defaultGravity) * (Float(time &- self.time) * 0.001)
            return result
        case .stationary, .interpolate, nil:
            return .zero
        }
    }
}
