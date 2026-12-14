/// Raw evidence classification; this value does not construct checked proof authority.
public enum RTLVerificationProofEvidenceKind: String, Sendable, Hashable, Codable {
    case structuralComparison
    case boundedTrace
    case combinationalCertificate
    case inductiveCertificate
}
