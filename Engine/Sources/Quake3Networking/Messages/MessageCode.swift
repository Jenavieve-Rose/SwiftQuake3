// SPDX-License-Identifier: GPL-2.0-or-later

/// The fixed Huffman code of every byte in a message (`MSG_initHuffman`, `msg.c`).
///
/// id adds each byte to a ``HuffmanTree`` as often as ``frequencies`` says and never changes the tree again, so the
/// codes are the same for every message and on every machine. This type keeps them as tables. Messages reach them
/// through ``MessageWriter`` and ``MessageReader``.
///
/// ```swift
/// var buffer = BitBuffer()
/// MessageCode.shared.append(0, to: &buffer)  // 2 bits, the shortest code
/// ```
struct MessageCode: Sendable {
    /// The code every message uses, made on first use.
    static let shared = MessageCode(tree: startingTree())

    /// One byte's code.
    private struct Code {
        /// The bits, the first in the lowest place.
        var bits: UInt32

        /// The number of bits.
        var count: Int
    }

    /// Where a bit leads while decoding.
    private enum Step {
        /// To another pair in ``steps``.
        case pair(Int)

        /// To the end of a code, with the number it stands for.
        case value(UInt32)
    }

    /// The code of each byte.
    private let codes: [Code]

    /// Two steps for each branch of the tree, for a 0 and for a 1.
    ///
    /// The root's are the first.
    private let steps: [Step]

    /// Creates the tables of a finished tree.
    ///
    /// - Parameter tree: A tree with every byte in it.
    private init(tree: HuffmanTree) {
        codes = (0..<256).map { byte in
            let path = tree.code(for: UInt8(byte)) ?? []
            return Code(
                bits: path.reversed().reduce(0) { $0 << 1 | ($1 ? 1 : 0) },
                count: path.count)
        }
        var steps: [Step] = []
        Self.addSteps(for: tree.root, of: tree, to: &steps)
        self.steps = steps
    }

    /// Returns the tree after every byte of ``frequencies``, in order.
    ///
    /// - Returns: The tree.
    private static func startingTree() -> HuffmanTree {
        var tree = HuffmanTree()
        for (byte, count) in frequencies.enumerated() {
            for _ in 0..<count { tree.add(UInt8(byte)) }
        }
        return tree
    }

    /// Adds the steps of a branch and of everything below it.
    ///
    /// - Parameters:
    ///   - node: The index of a node.
    ///   - tree: Its tree.
    ///   - steps: The list to add to.
    /// - Returns: The step that leads to the node.
    @discardableResult
    private static func addSteps(for node: Int, of tree: HuffmanTree, to steps: inout [Step]) -> Step {
        switch tree.content(of: node) {
        case .byte(let byte): return .value(UInt32(byte))
        // No message has this code. id takes it for the number 256, and so does the port.
        case .escape: return .value(256)
        case .branch(let left, let right):
            let pair = steps.count
            steps += [.value(0), .value(0)]
            steps[pair] = addSteps(for: left, of: tree, to: &steps)
            steps[pair + 1] = addSteps(for: right, of: tree, to: &steps)
            return .pair(pair)
        }
    }

    /// Appends the code of a byte (`Huff_offsetTransmit`).
    ///
    /// - Parameters:
    ///   - byte: The byte.
    ///   - buffer: The message.
    func append(_ byte: UInt8, to buffer: inout BitBuffer) {
        let code = codes[Int(byte)]
        buffer.append(code.bits, count: code.count)
    }

    /// Reads the next code (`Huff_offsetReceive`).
    ///
    /// - Parameter source: The message.
    /// - Returns: The byte, 256 for a code that stands for none, or `nil` when the message ends first.
    func read(from source: inout BitSource) -> UInt32? {
        var pair = 0
        while let bit = source.next() {
            switch steps[pair + (bit ? 1 : 0)] {
            case .pair(let next): pair = next
            case .value(let value): return value
            }
        }
        return nil
    }
}
