// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A system call for what a C library or `q_math.c` does (`sharedTraps_t`, `qcommon.h`).
///
/// id's modules call the engine for these because native code was faster. Every module has them, from number 100
/// on, but not with the same numbers, so ``init(number:in:)`` needs the module. A handler asks for one before it
/// looks at its own calls.
///
/// Addresses and sizes are checked. What id's engine would have written outside the module's memory ends the call
/// with ``VMError/Reason/invalidAddress(_:)`` instead.
///
/// ```swift
/// if let call = SharedSystemCall(number: number, in: .game) {
///     return try call.perform(arguments, in: &machine.memory)
/// }
/// ```
///
/// Two more numbers, for `testPrintInt` and `testPrintFloat`, are in id's headers. No host ever had them.
public enum SharedSystemCall: CaseIterable, Sendable {
    /// Sets bytes to a value: the address, the value and the size.
    case fillMemory

    /// Copies bytes: the destination, the source and the size.
    case copyMemory

    /// Copies text and fills up with zeros: the destination, the source and the size (`strncpy`).
    case copyString

    /// Gives the sine of an angle in radians.
    case sine

    /// Gives the cosine of an angle in radians.
    case cosine

    /// Gives the angle of a direction in radians, from its y and x.
    case arcTangent

    /// Gives a square root.
    case squareRoot

    /// Multiplies two 3 by 3 matrices: both, then where the result goes (`MatrixMultiply`).
    case multiplyMatrices

    /// Writes the directions of three angles: the angles, then where forward, right and up go, each of which can be
    /// missing (`AngleVectors`).
    case angleVectors

    /// Writes a vector perpendicular to another: where it goes, then the other (`PerpendicularVector`).
    case perpendicularVector

    /// Rounds a float down.
    case floor

    /// Rounds a float up.
    case ceiling

    /// Gives the angle of a cosine in radians (`Q_acos`).
    case arcCosine

    /// The calls of the game, from number 100 on.
    private static let gameCalls: [SharedSystemCall] = [
        .fillMemory, .copyMemory, .copyString, .sine, .cosine, .arcTangent, .squareRoot, .multiplyMatrices,
        .angleVectors, .perpendicularVector, .floor, .ceiling,
    ]

    /// The calls of cgame and the user interface, from number 100 on.
    private static let clientCalls: [SharedSystemCall] = [
        .fillMemory, .copyMemory, .copyString, .sine, .cosine, .arcTangent, .squareRoot, .floor, .ceiling,
    ]

    /// Creates a call from its number in a module, or gives `nil` when the number means something else there.
    ///
    /// - Parameters:
    ///   - number: The system call's number.
    ///   - module: The module that makes it.
    public init?(number: Int32, in module: VMModule) {
        if number == 111, module == .clientGame {
            self = .arcCosine
            return
        }
        let calls = module == .game ? Self.gameCalls : Self.clientCalls
        guard number >= 100, number < 100 + calls.count else { return nil }
        self = calls[Int(number) - 100]
    }

    /// Carries out the call.
    ///
    /// - Parameters:
    ///   - arguments: The call's arguments.
    ///   - memory: The module's memory.
    /// - Returns: The answer: a float's bits, the destination of ``copyString``, or zero.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when an address is missing or its range isn't inside.
    public func perform(
        _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) -> Int32 {
        let value = Double(arguments.float(0, in: memory))
        switch self {
        case .fillMemory:
            let byte = UInt8(truncatingIfNeeded: arguments.integer(1, in: memory))
            try memory.fill(
                at: try arguments.address(0, in: memory), count: arguments.count(2, in: memory), with: byte)
        case .copyMemory:
            try memory.copy(
                arguments.count(2, in: memory), from: try arguments.address(1, in: memory),
                to: try arguments.address(0, in: memory))
        case .copyString:
            let destination = try arguments.address(0, in: memory)
            try memory.copyString(
                arguments.count(2, in: memory), from: try arguments.address(1, in: memory), to: destination)
            return destination.rawValue
        case .sine: return VMArithmetic.bits(Float(sin(value)))
        case .cosine: return VMArithmetic.bits(Float(cos(value)))
        case .arcTangent: return VMArithmetic.bits(Float(atan2(value, Double(arguments.float(1, in: memory)))))
        case .squareRoot: return VMArithmetic.bits(Float(value.squareRoot()))
        case .multiplyMatrices: try Self.multiplyMatrices(arguments, in: &memory)
        case .angleVectors: try Self.writeAngleVectors(arguments, in: &memory)
        case .perpendicularVector:
            let source = try memory.vector(at: try arguments.address(1, in: memory))
            try memory.writeVector(source.perpendicular, at: try arguments.address(0, in: memory))
        case .floor: return VMArithmetic.bits(Float(value.rounded(.down)))
        case .ceiling: return VMArithmetic.bits(Float(value.rounded(.up)))
        case .arcCosine: return VMArithmetic.bits(Float(acos(value)))
        }
        return 0
    }

    /// Multiplies two matrices.
    ///
    /// - Parameters:
    ///   - arguments: Both matrices, then where the product goes.
    ///   - memory: The module's memory.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when one isn't all inside.
    private static func multiplyMatrices(
        _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) {
        let first = try axis(at: try arguments.address(0, in: memory), in: memory)
        let second = try axis(at: try arguments.address(1, in: memory), in: memory)
        let product = first.multiplied(by: second)
        let destination = try arguments.address(2, in: memory)
        for (row, vector) in [product.forward, product.left, product.up].enumerated() {
            try memory.writeVector(vector, at: destination.advanced(by: 12 * row))
        }
    }

    /// Returns a matrix of three rows.
    ///
    /// - Parameters:
    ///   - address: Its first number.
    ///   - memory: The module's memory.
    /// - Returns: The matrix.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when it isn't all inside.
    private static func axis(at address: VMAddress, in memory: borrowing VMMemory) throws(VMError.Reason) -> Axis {
        Axis(
            forward: try memory.vector(at: address), left: try memory.vector(at: address.advanced(by: 12)),
            up: try memory.vector(at: address.advanced(by: 24)))
    }

    /// Writes the directions of three angles, those that the module wants.
    ///
    /// - Parameters:
    ///   - arguments: The angles, then where forward, right and up go.
    ///   - memory: The module's memory.
    /// - Throws: ``VMError/Reason/invalidAddress(_:)`` when one isn't all inside.
    private static func writeAngleVectors(
        _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) {
        let angles = try memory.vector(at: try arguments.address(0, in: memory))
        let vectors = Angles(pitch: angles.x, yaw: angles.y, roll: angles.z).vectors
        for (index, vector) in [vectors.forward, vectors.right, vectors.up].enumerated() {
            guard let address = arguments.optionalAddress(index + 1, in: memory) else { continue }
            try memory.writeVector(vector, at: address)
        }
    }
}
