import Foundation

public enum RTLFormalCounterexampleDifferenceKind: String, Sendable, Hashable, Codable, CaseIterable {
    case topModule
    case modulePresence
    case moduleStructure
    /// Historical report decoding only; no current execution view emits this kind.
    case mappedExecutionGraph
}
