// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Quake3VM
import Testing

/// Tests of programs with bytes changed at random, which a game's folder can hold (audit S7).
@Suite("Damaged programs")
struct DamagedProgramTests {
    @Test("A damaged program is refused, or runs to an answer or a fault, and can always be translated")
    func randomDamage() throws {
        let whole = try MadePrograms.contents(of: "faults")
        var random = SeededGenerator(seed: 5)
        var (refusedCount, faultCount, answerCount) = (0, 0, 0)
        for _ in 0..<2000 {
            var contents = whole
            for _ in 0..<Int.random(in: 1...6, using: &random) {
                // The header is mostly spared, because nearly any change there is refused.
                let start = Int.random(in: 0..<20, using: &random) == 0 ? 0 : 32
                contents[Int.random(in: start..<contents.count, using: &random)] = .random(in: 0...255, using: &random)
            }
            guard let program = try? QVMProgram(contents: contents, file: "") else {
                refusedCount += 1
                continue
            }
            #expect(!QVMTranslator(program: program, name: "damaged").files.isEmpty)
            var machine = VirtualMachine(program: program, name: "damaged", handler: ProgramHost())
            machine.instructionBudget = 5000
            do {
                _ = try machine.call(.random(in: 0..<14, using: &random), arguments: [3, -7])
                answerCount += 1
            } catch {
                faultCount += 1
            }
        }
        #expect(refusedCount > 100 && faultCount > 100 && answerCount > 10)
    }
}
