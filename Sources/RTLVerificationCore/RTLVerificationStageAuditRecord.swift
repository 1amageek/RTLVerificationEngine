import Foundation

public struct RTLVerificationStageAuditRecord: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var stageID: String
    public var runID: String
    public var requestDigest: String
    public var status: RTLExecutionStatus
    public var evidenceMaturity: RTLVerificationEvidenceMaturity
    public var artifactIDs: [String]
    public var resumable: Bool
    public var generatedAt: Date

    public init(
        stageID: String,
        runID: String,
        requestDigest: String,
        status: RTLExecutionStatus,
        evidenceMaturity: RTLVerificationEvidenceMaturity,
        artifactIDs: [String],
        resumable: Bool,
        generatedAt: Date = Date(),
        schemaVersion: Int = RTLVerificationStageAuditRecord.currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.stageID = stageID
        self.runID = runID
        self.requestDigest = requestDigest
        self.status = status
        self.evidenceMaturity = evidenceMaturity
        self.artifactIDs = artifactIDs.sorted()
        self.resumable = resumable
        self.generatedAt = generatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case stageID
        case runID
        case requestDigest
        case status
        case evidenceMaturity
        case artifactIDs
        case resumable
        case generatedAt
    }

    /// Decodes a record of the current schema and refuses every other version.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported RTL stage audit record schema version \(schemaVersion)."
            )
        }
        self.init(
            stageID: try container.decode(String.self, forKey: .stageID),
            runID: try container.decode(String.self, forKey: .runID),
            requestDigest: try container.decode(String.self, forKey: .requestDigest),
            status: try container.decode(RTLExecutionStatus.self, forKey: .status),
            evidenceMaturity: try container.decode(RTLVerificationEvidenceMaturity.self, forKey: .evidenceMaturity),
            artifactIDs: try container.decode([String].self, forKey: .artifactIDs),
            resumable: try container.decode(Bool.self, forKey: .resumable),
            generatedAt: try container.decode(Date.self, forKey: .generatedAt),
            schemaVersion: schemaVersion
        )
    }
}
