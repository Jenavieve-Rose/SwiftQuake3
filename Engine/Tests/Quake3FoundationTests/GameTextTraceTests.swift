// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3TestSupport
import Testing

/// The text helpers, info strings and checksums (T1.3, T1.4, T1.7) against `text.txt`.
@Suite("Text, info strings and checksums against id's code", .tags(.parity))
struct GameTextTraceTests {
    @Test("Every step gives id's rows")
    func matchesReference() throws {
        let steps = try ReferenceTrace(named: "text.txt").steps
        #expect(steps.count > 60)
        var info = ""
        for step in steps {
            let rows = step.verb.hasPrefix("info") ? Self.runInfo(step, info: &info) : Self.runText(step)
            #expect(rows == step.rows, "\(step)")
        }
    }

    /// Runs a step that reads text only.
    ///
    /// - Parameter step: A `colours`, `compare`, `filter` or `checksum` step.
    /// - Returns: The rows the port gives.
    private static func runText(_ step: ReferenceTrace.Step) -> [[String]] {
        switch step.verb {
        case "colours":
            return [["length", String(step.field(0).printedLength)], ["clean", step.field(0).withoutColourCodes]]
        case "compare":
            return [["compare", String(step.field(0).compareIgnoringCase(step.field(1)).rawValue)]]
        case "filter":
            return [["filter", WildcardPattern(step.field(0)).matches(step.field(1)) ? "yes" : "no"]]
        case "checksum":
            let bytes = (0..<step.number(0)).map { UInt8(truncatingIfNeeded: $0 * 7) }
            let plain = BlockChecksum.checksum(of: bytes)
            let keyed = BlockChecksum.checksum(of: bytes, key: Int32(step.number(1)))
            return [["checksum", "\(plain.eightHexadecimalDigits) \(keyed.eightHexadecimalDigits)"]]
        default:
            return [["unknown step"]]
        }
    }

    /// Runs a step on the trace's one info string.
    ///
    /// - Parameters:
    ///   - step: An `info…` step.
    ///   - info: The info string's text, which the step may change.
    /// - Returns: The rows the port gives.
    private static func runInfo(_ step: ReferenceTrace.Step, info: inout String) -> [[String]] {
        switch step.verb {
        case "infotext":
            info = step.field(0)
            return []
        case "infovalid":
            return [["infovalid", InfoString.isValid(step.field(0)) ? "yes" : "no"]]
        case "infoset":
            return change(&info, size: .standard, step)
        case "infosetbig":
            return change(&info, size: .big, step)
        default:
            break
        }
        guard var string = try? InfoString(info, size: .big) else { return [["oversize"]] }
        switch step.verb {
        case "infovalue":
            return [["infovalue", string.value(forKey: step.field(0)) ?? ""]]
        case "inforemove":
            string.removeValue(forKey: step.field(0))
            info = string.text
            return [["infotext", info]]
        default:
            return string.pairs.flatMap { [["pairkey", $0.key], ["pairvalue", $0.value]] }
        }
    }

    /// Sets a value, and reports a refusal as id's console text.
    ///
    /// - Parameters:
    ///   - info: The info string's text, which the step changes.
    ///   - size: The kind of info string to treat it as.
    ///   - step: The step, whose fields are the key and the value.
    /// - Returns: The refusal if there was one, then the text.
    private static func change(
        _ info: inout String, size: InfoString.Size, _ step: ReferenceTrace.Step
    ) -> [[String]] {
        var rows: [[String]] = []
        do {
            var string = try InfoString(info, size: size)
            do {
                try string.setValue(step.field(1), forKey: step.field(0))
            } catch {
                rows.append(["print", error.message])
            }
            info = string.text
            return rows + [["infotext", info]]
        } catch {
            let stars = "********************\n"
            return [["print", "\(stars)ERROR: \(error.message)\n\(stars)"]]
        }
    }
}
