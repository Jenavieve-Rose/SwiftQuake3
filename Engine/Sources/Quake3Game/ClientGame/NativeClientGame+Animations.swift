// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation

extension NativeClientGame {
    /// Reads a player model's `animation.cfg`: its settings, then four numbers for each animation
    /// (`CG_ParseAnimationFile`, `cg_players.c`).
    ///
    /// The settings are `footsteps`, `headoffset`, `sex`, `fixedlegs` and `fixedtorso`, until the first number.
    /// The legs' frames follow the torso's in the file but not in the model, so they are moved back. The gesture
    /// animations *Team Arena* added copy the plain gesture when a file lacks them. The backward walks and the
    /// flag's animations are made, not read.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - information: The player, whose animations and settings are set.
    /// - Returns: `true` if the file was read whole; otherwise, `false`.
    /// - Throws: `EngineError` when the file can't be read.
    func parseAnimationFile(_ path: String, into information: inout ClientInformation) throws(EngineError) -> Bool {
        guard let file = try services.openFile(path, mode: .reading) else { return false }
        guard file.length > 0 else {
            services.closeFile(file.handle)
            return false
        }
        if file.length >= Self.animationFileCapacity - 1 {
            print("File %s too long\n", .string(path))
            services.closeFile(file.handle)
            return false
        }
        let text = try services.readFile(file.length, from: file.handle)
        services.closeFile(file.handle)

        var tokenizer = ScriptTokenizer(bytes: text)
        information.footsteps = .normal
        information.headOffset = Vector3()
        information.gender = 0
        information.hasFixedLegs = false
        information.hasFixedTorso = false
        while true {
            let before = tokenizer
            // id's `COM_Parse` never returns NULL, so a file with no numbers would loop forever there.
            guard let token = tokenizer.next() else { break }
            if token.matchesIgnoringCase("footsteps") {
                let kind = tokenizer.next() ?? ""
                switch kind.lowercasedASCII {
                case "default", "normal": information.footsteps = .normal
                case "boot": information.footsteps = .boot
                case "flesh": information.footsteps = .flesh
                case "mech": information.footsteps = .mechanical
                case "energy": information.footsteps = .energy
                default: print("Bad footsteps parm in %s: %s\n", .string(path), .string(kind))
                }
            } else if token.matchesIgnoringCase("headoffset") {
                for axis in 0..<3 {
                    information.headOffset[axis] = (tokenizer.next() ?? "").bytecodeFloat
                }
            } else if token.matchesIgnoringCase("sex") {
                switch (tokenizer.next() ?? "").gameBytes.first {
                case UInt8(ascii: "f"), UInt8(ascii: "F"): information.gender = 1
                case UInt8(ascii: "n"), UInt8(ascii: "N"): information.gender = 2
                default: information.gender = 0
                }
            } else if token.matchesIgnoringCase("fixedlegs") {
                information.hasFixedLegs = true
            } else if token.matchesIgnoringCase("fixedtorso") {
                information.hasFixedTorso = true
            } else if let first = token.gameBytes.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) {
                tokenizer = before
                break
            } else {
                print("unknown token '%s' is %s\n", .string(token), .string(path))
            }
        }
        guard readAnimations(&tokenizer, into: &information.animations) else {
            print("Error parsing animation file: %s", .string(path))
            return false
        }
        Self.addMadeAnimations(&information.animations)
        return true
    }

    /// Reads the four numbers of each animation: first frame, frame count, looping frames and frames a second.
    ///
    /// - Parameters:
    ///   - tokenizer: The file, at the first number.
    ///   - animations: The animations, by ``Animation`` number.
    /// - Returns: `true` if every animation was read; otherwise, `false`.
    private func readAnimations(_ tokenizer: inout ScriptTokenizer, into animations: inout [AnimationRange]) -> Bool {
        let gesture = Int(Animation.torsoGesture.rawValue)
        let walkCrouched = Int(Animation.legsWalkCrouched.rawValue)
        let getFlag = Int(Animation.torsoGetFlag.rawValue)
        let negative = Int(Animation.torsoNegative.rawValue)
        var skip: Int32 = 0
        for index in 0..<Int(Animation.modelAnimationCount.rawValue) {
            var token = tokenizer.next() ?? ""
            if token.isEmpty {
                if (getFlag...negative).contains(index) {
                    animations[index] = animations[gesture]
                    animations[index].isReversed = false
                    animations[index].isFlipFlop = false
                    continue
                }
                return false
            }
            animations[index].firstFrame = token.bytecodeInteger
            if index == walkCrouched {
                skip = animations[walkCrouched].firstFrame - animations[gesture].firstFrame
            }
            if index >= walkCrouched, index < getFlag {
                animations[index].firstFrame -= skip
            }
            token = tokenizer.next() ?? ""
            if token.isEmpty { return false }
            animations[index].frameCount = token.bytecodeInteger
            animations[index].isReversed = false
            animations[index].isFlipFlop = false
            if animations[index].frameCount < 0 {
                animations[index].frameCount = -animations[index].frameCount
                animations[index].isReversed = true
            }
            token = tokenizer.next() ?? ""
            if token.isEmpty { return false }
            animations[index].loopFrameCount = token.bytecodeInteger
            token = tokenizer.next() ?? ""
            if token.isEmpty { return false }
            var framesPerSecond = token.bytecodeFloat
            if framesPerSecond == 0 { framesPerSecond = 1 }
            animations[index].frameLerp = Int32(truncating: 1000 / framesPerSecond)
            animations[index].initialLerp = Int32(truncating: 1000 / framesPerSecond)
        }
        return true
    }

    /// Adds the animations that are made rather than read: the backward walks and the flag's three.
    ///
    /// - Parameter animations: The animations, by ``Animation`` number.
    private static func addMadeAnimations(_ animations: inout [AnimationRange]) {
        func index(_ animation: Animation) -> Int { Int(animation.rawValue) }
        animations[index(.legsBackCrouched)] = animations[index(.legsWalkCrouched)]
        animations[index(.legsBackCrouched)].isReversed = true
        animations[index(.legsBackWalk)] = animations[index(.legsWalk)]
        animations[index(.legsBackWalk)].isReversed = true
        let flipFlops = [
            animations[index(.flagRun)].isFlipFlop, animations[index(.flagStand)].isFlipFlop,
            animations[index(.flagStandToRun)].isFlipFlop,
        ]
        animations[index(.flagRun)] = AnimationRange(
            firstFrame: 0, frameCount: 16, loopFrameCount: 16, frameLerp: 1000 / 15, initialLerp: 1000 / 15,
            isReversed: false, isFlipFlop: flipFlops[0])
        animations[index(.flagStand)] = AnimationRange(
            firstFrame: 16, frameCount: 5, loopFrameCount: 0, frameLerp: 1000 / 20, initialLerp: 1000 / 20,
            isReversed: false, isFlipFlop: flipFlops[1])
        animations[index(.flagStandToRun)] = AnimationRange(
            firstFrame: 16, frameCount: 5, loopFrameCount: 1, frameLerp: 1000 / 15, initialLerp: 1000 / 15,
            isReversed: true, isFlipFlop: flipFlops[2])
    }

    /// The size of id's buffer for an animation file (`text`, `CG_ParseAnimationFile`).
    static let animationFileCapacity = 20_000
}
