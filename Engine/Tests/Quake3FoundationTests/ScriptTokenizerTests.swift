// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T1.3: the script tokenizer against `script-tokens.txt`, which `COM_ParseExt` and its helpers wrote.
@Suite("Script tokenizer")
struct ScriptTokenizerTests {
    @Test("Tokens, line numbers and positions match id's parser", .tags(.parity))
    func matchesReference() throws {
        var tokenizer = ScriptTokenizer("")
        let steps = try ReferenceTrace(named: "script-tokens.txt").steps
        #expect(steps.count > 50)
        for step in steps {
            var token: String?
            switch step.verb {
            case "parse":
                tokenizer = ScriptTokenizer(step.field(0))
                continue
            case "next": token = tokenizer.next(allowingLineBreaks: step.number(0) != 0)
            case "skipbraces": tokenizer.skipBracedSection()
            case "skipline": tokenizer.skipRestOfLine()
            default: Issue.record("unknown step \(step)")
            }
            let cursor = tokenizer.offset.map(String.init) ?? "-1"
            #expect([["token", token ?? "", String(tokenizer.line), cursor]] == step.rows, "\(step)")
        }
    }

    @Test("The end of the text and a forbidden line break are nil; an empty quoted token is not")
    func tellsEmptyFromMissing() {
        var tokenizer = ScriptTokenizer("\"\"\nword")
        #expect(tokenizer.next()?.isEmpty == true)
        #expect(tokenizer.next(allowingLineBreaks: false) == nil)
        #expect(tokenizer.next() == "word")
        #expect(tokenizer.next() == nil)
        #expect(tokenizer.isAtEnd)
    }

    @Test("A required token that is missing is a drop error with id's text")
    func matchesRequiredToken() throws {
        var tokenizer = ScriptTokenizer("( x")
        try tokenizer.expect("(")
        let error = #expect(throws: EngineError.self) { try tokenizer.expect(")") }
        #expect(error == .drop("MatchToken: x != )"))
    }

    @Test("A moved tokenizer reads on from its new place and leaves the other alone")
    func moves() {
        var tokenizer = ScriptTokenizer("one two\nthree")
        #expect(tokenizer.next() == "one")
        var moved = tokenizer.moved(to: 8)
        #expect(moved.next() == "three")
        #expect(moved.next() == nil)
        #expect(tokenizer.next() == "two")
        for place in [13, 99] {
            var atEnd = tokenizer.moved(to: place)
            #expect(atEnd.next() == nil)
        }
        var atStart = tokenizer.moved(to: -1)
        #expect(atStart.next() == "one")
    }

    @Test("A zero byte ends the text, as it ends id's")
    func stopsAtZeroByte() {
        var tokenizer = ScriptTokenizer(bytes: [0x61, 0, 0x62])
        #expect(tokenizer.next() == "a")
        #expect(tokenizer.next() == nil)
    }
}
