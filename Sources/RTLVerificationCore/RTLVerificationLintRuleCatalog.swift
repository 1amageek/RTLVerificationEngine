import Foundation

/// The facts that define each native lint rule. It contains no repair proposal.
public enum RTLVerificationLintRuleCatalog {
    public static let schemaVersion = 2

    public struct Rule: Sendable, Hashable, Codable {
        public var code: String
        public var severity: RTLDiagnosticSeverity
        public var title: String
        public var description: String

        public init(
            code: String,
            severity: RTLDiagnosticSeverity,
            title: String,
            description: String
        ) {
            self.code = code
            self.severity = severity
            self.title = title
            self.description = description
        }
    }

    public static let rules: [Rule] = [
        Rule(
            code: "LOGIC_TOP_MISSING",
            severity: .error,
            title: "Top module missing",
            description: "The canonical design does not identify a top module."
        ),
        Rule(
            code: "LOGIC_TOP_UNRESOLVED",
            severity: .error,
            title: "Top module unresolved",
            description: "The selected top module is not defined in the design."
        ),
        Rule(
            code: "LOGIC_DUPLICATE_MODULE",
            severity: .error,
            title: "Duplicate module",
            description: "Module names must be unique in a canonical design."
        ),
        Rule(
            code: "LOGIC_DUPLICATE_SYMBOL",
            severity: .error,
            title: "Duplicate symbol",
            description: "A module contains duplicate port, signal or memory declarations."
        ),
        Rule(
            code: "LOGIC_INSTANCE_UNRESOLVED",
            severity: .error,
            title: "Instance type unresolved",
            description: "An instance references a module that is not defined in the source set."
        ),
        Rule(
            code: "LOGIC_REFERENCE_UNRESOLVED",
            severity: .error,
            title: "Signal reference unresolved",
            description: "An expression references an undefined signal, port or memory."
        ),
        Rule(
            code: "RTL_WIDTH_MISMATCH",
            severity: .error,
            title: "Assignment width mismatch",
            description: "An assignment expression width differs from the target width."
        ),
        Rule(
            code: "RTL_MULTIPLE_DRIVER",
            severity: .error,
            title: "Multiple signal drivers",
            description: "A signal has more than one procedural or continuous driver."
        ),
        Rule(
            code: "RTL_SEQUENTIAL_BLOCKING_ASSIGNMENT",
            severity: .warning,
            title: "Blocking assignment in sequential logic",
            description: "A sequential process uses a blocking assignment."
        ),
        Rule(
            code: "RTL_COMBINATIONAL_LOOP",
            severity: .error,
            title: "Combinational loop",
            description: "A combinational assignment cycle was detected."
        ),
        Rule(
            code: "RTL_OUTPUT_UNDRIVEN",
            severity: .warning,
            title: "Undriven output",
            description: "An output port has no assignment in the analyzed RTL."
        )
    ]

    public static func rule(for code: String) -> Rule? {
        rules.first { $0.code == code }
    }
}
