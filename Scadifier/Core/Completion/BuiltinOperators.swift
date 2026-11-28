import Foundation

/// Documentation for the symbols that are not names: modifiers and operators.
/// Shown on hover; they are never offered as completions.
nonisolated enum BuiltinOperators {
    /// `#`, `%`, `!` and `*` in front of an object.
    static let modifiers: [String: Symbol] = table(
        [
            (
                "#", "#object()", "Highlights an object.",
                "The object stays part of the model and is also drawn in see-through red, even where it is subtracted. Handy for seeing where a cut lands."
            ),
            (
                "%", "%object()", "Shows an object without adding it to the model.",
                "The object is drawn as a grey ghost and ignored by the model around it, so it neither joins nor cuts. Useful for reference parts."
            ),
            (
                "!", "!object()", "Shows only this object.",
                "Treats this object as the whole design and ignores everything else."
            ),
            (
                "*", "*object()", "Disables an object.",
                "The object and everything under it is ignored, as if commented out."
            ),
        ],
        page: "Modifier_Characters"
    )

    /// Operators in expressions.
    static let operators: [String: Symbol] = table(
        [
            (
                "+", "a + b", "Adds.",
                "Adds numbers, or vectors of the same size element by element. In front of a value it changes nothing."
            ),
            (
                "-", "a - b", "Subtracts or negates.",
                "Subtracts numbers or vectors. In front of a value it flips its sign."
            ),
            (
                "*", "a * b", "Multiplies.",
                "Multiplies numbers and scales vectors. Two vectors give their dot product, and matrices multiply as matrices."
            ),
            (
                "/", "a / b", "Divides.",
                "Divides numbers, or each element of a vector by a number. Dividing by zero gives inf or nan."
            ),
            ("%", "a % b", "Remainder of a division.", "The result has the sign of the left side."),
            ("^", "a ^ b", "Raises to a power.", "The same as pow(a, b)."),
            ("<", "a < b", "Less than.", "Compares two numbers, strings or booleans."),
            ("<=", "a <= b", "Less than or equal to.", "Compares two numbers, strings or booleans."),
            (">", "a > b", "Greater than.", "Compares two numbers, strings or booleans."),
            (">=", "a >= b", "Greater than or equal to.", "Compares two numbers, strings or booleans."),
            (
                "==", "a == b", "Equal to.",
                "True when both sides have the same value. Vectors compare element by element."
            ),
            ("!=", "a != b", "Not equal to.", "True when the two sides differ."),
            ("&&", "a && b", "Logical and.", "True when both sides are true."),
            ("||", "a || b", "Logical or.", "True when either side is true."),
            ("!", "!a", "Logical not.", "Turns true into false and false into true."),
            (
                "?", "test ? a : b", "Chooses between two values.",
                "Gives a when test is true and b otherwise."
            ),
            (
                ":", "test ? a : b", "Chooses between two values.",
                "Gives a when test is true and b otherwise."
            ),
            ("&", "a & b", "Bitwise and.", "Keeps the bits set in both numbers."),
            ("|", "a | b", "Bitwise or.", "Keeps the bits set in either number."),
            ("~", "~a", "Bitwise not.", "Flips every bit of a number."),
            ("<<", "a << b", "Shifts bits left.", "Moves the bits of a left by b places."),
            (">>", "a >> b", "Shifts bits right.", "Moves the bits of a right by b places."),
        ],
        page: "Mathematical_Operators"
    )

    private static func table(
        _ entries: [(String, String, String, String)],
        page: String
    ) -> [String: Symbol] {
        Dictionary(
            uniqueKeysWithValues: entries.map { name, signature, summary, details in
                (
                    name,
                    Symbol(
                        name: name,
                        kind: .operation,
                        signature: signature,
                        summary: summary,
                        details: details,
                        documentationURL: URL(
                            string: "https://en.wikibooks.org/wiki/OpenSCAD_User_Manual/" + page
                        ),
                        isCallable: false,
                        takesArguments: false
                    )
                )
            }
        )
    }
}
