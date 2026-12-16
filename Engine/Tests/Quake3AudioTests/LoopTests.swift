// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.4: the declared loop set, diffed frame by frame, and loops with Doppler on PHASE.
@Suite("T12.4: looping sounds")
struct LoopTests {
    /// Returns a declared loop at rest.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - sound: The sound's number.
    ///   - isReal: Whether it plays until stopped.
    /// - Returns: The loop at the origin.
    static func loop(_ entity: Int32, _ sound: Int32, isReal: Bool = false) -> DeclaredLoop {
        DeclaredLoop(
            entity: entity, sound: SoundHandle(sound), origin: .zero, velocity: .zero, isReal: isReal, classicRate: 1)
    }

    @Test("Loops start when declared, carry on while the same sound stays declared, and restart for a new sound")
    func diffingAcrossFrames() {
        var playing: [Int32: SoundHandle] = [:]
        func step(_ declared: [DeclaredLoop]) -> LoopChange {
            let change = LoopChange(from: playing, to: declared)
            for entity in change.stopped { playing[entity] = nil }
            for loop in change.started { playing[loop.entity] = loop.sound }
            return change
        }
        let first = step([Self.loop(9, 3), Self.loop(4, 2)])
        #expect(first.started.map(\.entity) == [4, 9] && first.stopped.isEmpty && first.continued.isEmpty)
        let second = step([Self.loop(4, 2), Self.loop(9, 3)])
        #expect(second.started.isEmpty && second.stopped.isEmpty && second.continued.map(\.entity) == [4, 9])
        let third = step([Self.loop(4, 5), Self.loop(12, 3)])
        #expect(third.started.map(\.entity) == [4, 12])
        #expect(third.stopped == [4, 9], "a new sound stops the old loop")
        #expect(third.continued.isEmpty)
        #expect(playing == [4: SoundHandle(5), 12: SoundHandle(3)])
        let last = step([])
        #expect(last.stopped == [4, 12] && last.started.isEmpty)
    }

    @Test("A frame's loops vanish when cleared; real loops stay until stopped; nothing is declared while muted")
    func directorDeclaresLoops() throws {
        var registry = SoundRegistryTests.registry(SoundRegistryTests.files)
        try registry.beginRegistration()
        let menu = try registry.register("sound/misc/menu1.wav")
        var director = SoundDirector()
        director.start()
        director.addLoopingSound(
            menu, entity: 7, origin: Vector3(1, 2, 3), velocity: .zero, frame: 0, registry: registry)
        director.addRealLoopingSound(menu, entity: 8, origin: .zero, velocity: .zero, registry: registry)
        #expect(director.makeFrame().loops.map(\.entity) == [7, 8])
        #expect(director.makeFrame().loops.map(\.isReal) == [false, true])
        director.clearLoopingSounds(killingAll: false)
        #expect(director.makeFrame().loops.map(\.entity) == [8])
        director.stopLoopingSound(entity: 8)
        #expect(director.makeFrame().loops.isEmpty)
        director.addRealLoopingSound(menu, entity: 8, origin: .zero, velocity: .zero, registry: registry)
        director.disable()
        #expect(director.makeFrame().loops.isEmpty)
    }

    @Test("A real loop plays at 90/127 of a frame's loop, id's two master volumes")
    func realLoopGain() {
        #expect(Self.loop(1, 1).gain == 1)
        #expect(abs(Self.loop(1, 1, isReal: true).gain - 90.0 / 127.0) < 1e-12)
    }

    @Test("OpenAL's shift: up when coming closer, down when leaving, none across or at rest, finite at any speed")
    func openALDoppler() {
        let listener = Vector3(1000, 0, 0)
        let towards = DopplerShift.openALRate(source: .zero, velocity: Vector3(900, 0, 0), listener: listener)
        #expect(abs(towards - 9000.0 / 8100.0) < 1e-9)
        let away = DopplerShift.openALRate(source: .zero, velocity: Vector3(-900, 0, 0), listener: listener)
        #expect(abs(away - 9000.0 / 9900.0) < 1e-9)
        #expect(DopplerShift.openALRate(source: .zero, velocity: Vector3(0, 500, 0), listener: listener) == 1)
        #expect(DopplerShift.openALRate(source: listener, velocity: Vector3(10, 0, 0), listener: listener) == 1)
        #expect(DopplerShift.openALRate(source: .zero, velocity: Vector3(1e6, 0, 0), listener: listener).isFinite)
    }

    @Test(
        "PHASE starts, moves, shifts and stops loops as they are declared, in both modes", .tags(.audioDevice),
        arguments: SpatialMode.allCases)
    func loopsOnPHASE(mode: SpatialMode) throws {
        let output = try PHASEAudioOutput(mode: mode)
        defer { output.shutdown() }
        var frame = PHASESmokeTests.emptyFrame()
        frame.listenerEntity = 0
        output.load([
            AudioFrame.NewSound(handle: SoundHandle(1), sample: PHASESmokeTests.tone(frequency: 220, seconds: 0.5))
        ])
        var moving = Self.loop(5, 1)
        moving.origin = Vector3(0, 300, 0)
        moving.velocity = Vector3(0, -900, 0)
        moving.classicRate = 1.25
        frame.loops = [moving, Self.loop(0, 1), Self.loop(6, 1, isReal: true)]
        output.play(frame)
        let placed = try #require(output.loopState(entity: 5))
        let expectedRate =
            mode == .spatial
            ? DopplerShift.openALRate(source: moving.origin, velocity: moving.velocity, listener: .zero) : 1.25
        #expect(abs(placed.rate - expectedRate) < 1e-9)
        #expect(abs(placed.sourceGain - mode.gain(atDistance: 300)) < 1e-6)
        #expect(output.loopState(entity: 0)?.sourceGain == 1)
        #expect(abs((output.loopState(entity: 6)?.gain ?? 0) - 90.0 / 127.0) < 1e-9)
        var next = PHASESmokeTests.emptyFrame()
        next.isDopplerEnabled = false
        moving.origin = Vector3(0, 600, 0)
        next.loops = [moving]
        output.play(next)
        #expect(output.loopState(entity: 0) == nil && output.loopState(entity: 6) == nil)
        #expect(abs((output.loopState(entity: 5)?.sourceGain ?? 0) - mode.gain(atDistance: 600)) < 1e-6)
        #expect(output.loopState(entity: 5)?.rate == (mode == .spatial ? 1 : 1.25))
        var stop = PHASESmokeTests.emptyFrame()
        stop.commands = [.stopAll]
        stop.loops = [moving]
        output.play(stop)
        #expect(output.loopState(entity: 5) != nil, "a loop still declared plays on after everything stopped")
        output.play(PHASESmokeTests.emptyFrame())
        #expect(output.loopState(entity: 5) == nil)
    }
}
