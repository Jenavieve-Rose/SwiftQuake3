// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
public import Quake3Foundation
public import Quake3Game

extension RecordingRenderer {
    /// Records a mark projection and returns no fragments (`markfragments`).
    ///
    /// Fragments need the renderer's world surfaces, which come with Phase 11.
    ///
    /// - Parameters:
    ///   - points: The mark's corners.
    ///   - projection: The direction and depth of the projection.
    ///   - maximumPoints: The most points the caller takes.
    ///   - maximumFragments: The most fragments the caller takes.
    /// - Returns: No points and no fragments.
    public func markFragments(
        points: [Vector3], projection: Vector3, maximumPoints: Int32, maximumFragments: Int32
    ) -> (points: [Vector3], fragments: [MarkFragment]) {
        recording.record(
            "markfragments\t\(points.count)\t\(maximumPoints)\t\(maximumFragments)"
                + points.map(\.recordedFields).joined() + projection.recordedFields)
        return ([], [])
    }

    /// Records a font's registration and returns an empty `fontInfo_t` (`registerfont`).
    ///
    /// - Parameters:
    ///   - name: The font's name.
    ///   - pointSize: Its size in points.
    /// - Returns: The 20,548 zero bytes of a `fontInfo_t`.
    public func registerFont(named name: String, pointSize: Int32) -> [UInt8]? {
        recording.record("registerfont\t\(name)\t\(pointSize)")
        return [UInt8](repeating: 0, count: 20_548)
    }

    /// Records a shader remapping (`remapshader`).
    ///
    /// - Parameters:
    ///   - old: The shader to replace.
    ///   - new: The shader drawn in its place.
    ///   - offset: The time offset, as text.
    public func remapShader(_ old: String, to new: String, offset: String) {
        recording.record("remapshader\t\(old)\t\(new)\t\(offset)")
    }

    /// Returns the next token of the world's entity text, starting over after the last (`getentitytoken`).
    ///
    /// - Parameter capacity: The size of the caller's buffer, terminating zero included; the token is cut to fit.
    /// - Returns: The token, and `false` once the text is exhausted.
    public func nextEntityToken(capacity: Int) -> (token: String, isFound: Bool) {
        let word = entityCursor.next() ?? ""
        let token = String(gameBytes: word.gameBytes.prefix(max(capacity - 1, 0)))
        var isFound = true
        if entityCursor.isAtEnd || word.isEmpty {
            entityCursor = entityText ?? ScriptTokenizer(bytes: [])
            isFound = false
        }
        recording.record("getentitytoken\t\(isFound ? 1 : 0)\t\(token)")
        return (token, isFound)
    }

    /// Returns `true` if the world's visibility lets one point's cluster see the other's; otherwise, `false`
    /// (`inpvs`).
    ///
    /// - Parameters:
    ///   - first: The viewer's point.
    ///   - second: The point looked at.
    /// - Returns: Whether the second point may be visible; `false` with no world loaded.
    public func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool {
        var isVisible = false
        if let world {
            let viewer = world.leafs[world.leafIndex(at: first)].cluster
            isVisible = world.canSee(world.leafs[world.leafIndex(at: second)].cluster, from: viewer)
        }
        recording.record("inpvs" + first.recordedFields + second.recordedFields + "\t\(isVisible ? 1 : 0)")
        return isVisible
    }
}
