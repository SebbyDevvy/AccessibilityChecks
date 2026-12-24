/// Flags animations in views that never use Reduce Motion.
///
/// Many animations are fine as they are, such as a gentle fade, and one check can
/// cover several. So by default an animation passes when its view uses Reduce
/// Motion anywhere. Declaring the property without using it doesn't count.
///
/// The strict check wants every animation to take Reduce Motion into account, in
/// its own arguments or closures or in the code that leads to it, such as
/// `guard !reduceMotion else { return }`.
///
/// Either way, a value worked out from Reduce Motion in the same file, such as
/// `let spring = reduceMotion ? nil : .spring`, counts as using it.
enum ReduceMotionRule {
    private static let animations: [[String]] = [
        ["withAnimation", "("], ["withAnimation", "{"],
        [".", "animation", "("],
        [".", "phaseAnimator", "("], ["PhaseAnimator", "("],
        [".", "keyframeAnimator", "("], ["KeyframeAnimator", "("],
        ["UIView", ".", "animate", "("]
    ]

    static func findings(in code: MaskedSource, path: String, checksEveryAnimation: Bool) -> [Finding] {
        let sites = animations.flatMap { code.matches(of: $0) }
            .filter { !turnsAnimationOff(code, argumentsStart: $0.end) }
        guard !sites.isEmpty else { return [] }

        let names = namesBasedOnReduceMotion(in: code)
        let blocks = Block.all(in: code)
        return sites
            .filter { site in
                guard checksEveryAnimation else {
                    return !viewUsesReduceMotion(around: site.start, in: code, blocks: blocks, names: names)
                }
                let call = site.start..<code.call(from: site.end - 1).end
                return !code.mentionsReduceMotion(in: call, names: names)
                    && !isGuarded(site.start, in: code, blocks: blocks, names: names)
            }
            .map { site in
                Finding(
                    rule: .reduceMotion,
                    path: path,
                    line: code.line(at: site.start),
                    message: "this animation ignores Reduce Motion; read @Environment(\\.accessibilityReduceMotion) and skip or soften it"
                )
            }
    }

    private static func turnsAnimationOff(_ code: MaskedSource, argumentsStart: Int) -> Bool {
        var offset = code.skippingWhitespace(from: argumentsStart)
        if code.byte(at: offset) == .dot { offset += 1 }
        return ["nil", "none"].contains(code.identifier(at: offset))
    }

    // MARK: Checks around an animation

    /// Whether the type containing `offset`, or an extension of it in the same
    /// file, uses Reduce Motion.
    private static func viewUsesReduceMotion(
        around offset: Int, in code: MaskedSource, blocks: [Block], names: Set<String>
    ) -> Bool {
        let types = blocks.filter { $0.typeName != nil }
        guard let type = types.filter({ $0.range.contains(offset) }).max(by: { $0.range.lowerBound < $1.range.lowerBound }) else {
            return code.usesReduceMotion(in: 0..<code.bytes.count, names: names)
        }
        return types.contains { $0.typeName == type.typeName && code.usesReduceMotion(in: $0.range, names: names) }
    }

    /// Whether the code on the way to `offset` mentions Reduce Motion. Stops at
    /// the enclosing type, where a property is only declared, not checked.
    private static func isGuarded(_ offset: Int, in code: MaskedSource, blocks: [Block], names: Set<String>) -> Bool {
        for block in blocks where block.range.contains(offset) && block.typeName == nil {
            var position = block.range.lowerBound + 1
            var start = position
            while position < offset, let byte = code.byte(at: position) {
                // Skip finished blocks and the arguments of other calls.
                let isCall = byte == .openParen && (code.byte(at: position - 1)?.isIdentifier ?? false)
                guard byte == .openBrace || isCall else {
                    position += 1
                    continue
                }
                if code.mentionsReduceMotion(in: start..<position, names: names) { return true }
                let end = code.endOfBrackets(from: position)
                position = end > offset ? offset : end
                start = position
            }
            if code.mentionsReduceMotion(in: start..<offset, names: names) { return true }
        }
        return false
    }

    /// A `{ … }` in the source.
    private struct Block {
        let range: Range<Int>
        /// Nil when the block isn't the body of a type.
        let typeName: String?

        static func all(in code: MaskedSource) -> [Block] {
            var headerStart = 0
            var open: [(offset: Int, typeName: String?)] = []
            var blocks: [Block] = []
            for (offset, byte) in code.bytes.enumerated() {
                if byte == .openBrace {
                    open.append((offset, typeName(in: code.identifiers(in: headerStart..<offset))))
                    headerStart = offset + 1
                } else if byte == .closeBrace {
                    if let block = open.popLast() { blocks.append(Block(range: block.offset..<offset, typeName: block.typeName)) }
                    headerStart = offset + 1
                }
            }
            return blocks + open.map { Block(range: $0.offset..<code.bytes.count, typeName: $0.typeName) }
        }

        private static func typeName(in header: [String]) -> String? {
            for (keyword, name) in zip(header, header.dropFirst()) {
                switch keyword {
                case "struct", "enum", "extension", "actor", "protocol":
                    return name
                case "class" where !["func", "var"].contains(name): // `class func` is a member.
                    return name
                default:
                    continue
                }
            }
            return nil
        }
    }

    // MARK: Names

    /// Properties, variables and functions declared using Reduce Motion.
    private static func namesBasedOnReduceMotion(in code: MaskedSource) -> Set<String> {
        let declarations = ["let", "var", "func"]
            .flatMap { code.matches(of: [$0]) }
            .compactMap { match -> (name: String, range: Range<Int>)? in
                let start = code.skippingWhitespace(from: match.end)
                let name = code.identifier(at: start)
                guard !name.isEmpty else { return nil }
                return (name, code.startOfLine(at: match.start)..<code.endOfDeclaration(from: start))
            }

        var names: Set<String> = []
        while true {
            let found = Set(declarations.filter { code.mentionsReduceMotion(in: $0.range, names: names) }.map(\.name))
            if found.isSubset(of: names) { return names }
            names.formUnion(found)
        }
    }
}

private extension MaskedSource {
    func mentionsReduceMotion(in range: Range<Int>, names: Set<String>) -> Bool {
        // Covers `accessibilityReduceMotion`, `isReduceMotionEnabled` and so on.
        identifiers(in: range).contains { names.contains($0) || $0.lowercased().contains("reducemotion") }
    }

    /// Like `mentionsReduceMotion`, but ignores declarations and labels.
    func usesReduceMotion(in range: Range<Int>, names: Set<String>) -> Bool {
        var offset = range.lowerBound
        var previous = ""
        while offset < range.upperBound {
            let name = identifier(at: offset)
            guard !name.isEmpty else {
                offset += 1
                continue
            }
            defer { previous = name }
            let start = offset
            offset += name.utf8.count
            guard names.contains(name) || name.lowercased().contains("reducemotion") else { continue }
            let isDeclaration = ["let", "var", "func"].contains(previous)
            let isKeyPath = byte(at: start - 1) == .dot && byte(at: start - 2) == .backslash
            let isLabel = byte(at: offset) == .colon
            if !isDeclaration && !isKeyPath && !isLabel { return true }
        }
        return false
    }

    /// The end of a declaration: its line, plus any brackets it opens and any
    /// lines that continue the expression.
    func endOfDeclaration(from start: Int) -> Int {
        var offset = start
        while let byte = byte(at: offset) {
            if byte.isOpeningBracket {
                offset = endOfBrackets(from: offset)
            } else if byte.isClosingBracket {
                return offset
            } else if byte == .newline {
                let next = skippingWhitespace(from: offset)
                guard let first = self.byte(at: next), "?:.&|+={".utf8.contains(first) else { return offset }
                offset = next
            } else {
                offset += 1
            }
        }
        return offset
    }
}
