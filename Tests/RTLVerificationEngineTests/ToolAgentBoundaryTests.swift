import CircuiteFoundation
import Foundation
import LogicIR
import RTLVerificationCore
import RTLVerificationEngine
import Testing
import ToolQualification

/// Verifies that results state facts and that only input-contract errors name a correction.
@Suite("Tool and agent boundary", .timeLimit(.minutes(1)))
struct ToolAgentBoundaryTests {
    /// Keys that would carry a proposal in an encoded result.
    private static let proposalKeys: Set<String> = [
        "suggestedActions", "nextActions", "repairActions", "repairHint", "recommendation", "priority",
    ]

    /// A design violation and the facts that its finding must state.
    struct Violation: Sendable, CustomTestStringConvertible {
        let analysis: RTLVerificationAnalysis
        let code: String
        let entity: String
        let message: String
        let source: String
        var reference: String?

        var testDescription: String { code }
    }

    private static let violations: [Violation] = [
        Violation(
            analysis: .lint, code: "RTL_WIDTH_MISMATCH", entity: "top.q",
            message: "The assignment value is 1 bits wide but its target is 4 bits wide.",
            source: "module top(input logic a, output logic [3:0] q); assign q = a; endmodule"
        ),
        Violation(
            analysis: .lint, code: "RTL_MULTIPLE_DRIVER", entity: "top.q",
            message: "A signal has 2 procedural or continuous drivers.",
            source: "module top(input logic a, b, output logic q); assign q = a; assign q = b; endmodule"
        ),
        Violation(
            analysis: .lint, code: "RTL_COMBINATIONAL_LOOP", entity: "top.q",
            message: "A combinational assignment cycle was detected.",
            source: "module top(output logic q); always_comb q = ~q; endmodule"
        ),
        Violation(
            analysis: .cdc, code: "CDC_ASYNCHRONOUS_INPUT", entity: "top.q",
            message: "An asynchronous signal enters a clock domain without a recognized synchronizer.",
            source: "module top(input logic clk, async_in, output logic q); always_ff @(posedge clk) q <= async_in; endmodule"
        ),
        Violation(
            analysis: .rdc, code: "RDC_UNSAFE_RESET_CROSSING", entity: "rst_n",
            message: "A reset signal is used by multiple clock domains without a recognized release synchronizer in every domain.",
            source: """
            module top(input logic clk_a, clk_b, rst_n, d, output logic qa, qb);
              always_ff @(posedge clk_a or negedge rst_n) begin if (!rst_n) qa <= 1'b0; else qa <= d; end
              always_ff @(posedge clk_b or negedge rst_n) begin if (!rst_n) qb <= 1'b0; else qb <= d; end
            endmodule
            """
        ),
        Violation(
            analysis: .formalEquivalence, code: "FORMAL_EQUIVALENCE_UNPROVEN", entity: "top",
            message: "The implementation and reference designs differ in the declared proof scope.",
            source: "module top(input logic a, b, output logic q); assign q = a | b; endmodule",
            reference: "module top(input logic a, b, output logic q); assign q = a & b; endmodule"
        ),
    ]

    @Test("design violations return facts without a proposal", arguments: violations)
    func violationStatesFacts(_ violation: Violation) async throws {
        let fixture = try Fixture(violation.source, analysis: violation.analysis, reference: violation.reference)
        let store = InMemoryRTLArtifactStore()
        let result = try await fixture.execute(writer: store)

        #expect(result.status != .completed)
        let finding = try #require(result.payload.findings.first { $0.code == violation.code })
        #expect(finding.entity == violation.entity)
        #expect(finding.message == violation.message)
        let diagnostic = try #require(result.rtlDiagnostics.first { $0.code == violation.code })
        #expect(diagnostic.message == violation.message)
        #expect(result.rtlDiagnostics.allSatisfy { $0.suggestedActions.isEmpty })
        #expect(result.diagnostics.allSatisfy { $0.suggestedActions.isEmpty })

        let encoded = try JSONEncoder().encode(result)
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let payload = try #require(object["payload"] as? [String: Any])
        let findings = try #require(payload["findings"] as? [[String: Any]])
        #expect(!findings.isEmpty)
        #expect(Self.keys(in: findings).isDisjoint(with: Self.proposalKeys))
        #expect(Self.keys(in: object).isDisjoint(with: Self.proposalKeys.subtracting(["suggestedActions"])))

        let reportBinding = try #require(result.artifactBindings.first { $0.logicalID.contains("report") })
        let reportData = try #require(await store.data(for: reportBinding))
        let report = try JSONDecoder().decode(RTLVerificationReport.self, from: reportData)
        #expect(report.payload.findings == result.payload.findings)
        let reportObject = try #require(try JSONSerialization.jsonObject(with: reportData) as? [String: Any])
        let reportPayload = try #require(reportObject["payload"] as? [String: Any])
        #expect(Self.keys(in: reportPayload).isDisjoint(with: Self.proposalKeys))
        #expect(try JSONDecoder().decode(RTLVerificationResult.self, from: encoded) == result)
        try Self.expectRefusal(of: report, schemaVersion: 1)
        try Self.expectRefusal(of: result, schemaVersion: 3)
    }

    @Test("malformed RTL source names its correction")
    func malformedSource() async throws {
        let result = try await Fixture("module top(input logic a", analysis: .lint).execute()
        try Self.expectSingleDiagnostic(result, code: "RTL_PARSE_FAILED", actions: ["correct_design_input"])
    }

    @Test("an input that does not match its reference names its correction")
    func unavailableInput() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let engine = RTLVerificationEngine(environment: .init(
            reader: InMemoryRTLArtifactReader(artifacts: [String: Data]()),
            writer: InMemoryRTLArtifactStore()
        ))
        let result = try await engine.execute(fixture.request)
        try Self.expectSingleDiagnostic(
            result, code: "RTL_INPUT_ARTIFACT_UNAVAILABLE", actions: ["correct_input_artifact"]
        )
    }

    @Test("a request without a required reference design names its correction")
    func malformedRequest() async throws {
        let result = try await Fixture("module top; endmodule", analysis: .formalEquivalence).execute()
        try Self.expectSingleDiagnostic(result, code: "RTL_REQUEST_INVALID", actions: ["correct_request"])
    }

    @Test("malformed SDC names its correction")
    func malformedConstraints() async throws {
        var fixture = try Fixture(
            "module top(input logic clk, output logic q); always_ff @(posedge clk) q <= 1'b0; endmodule",
            analysis: .cdc
        )
        fixture.supplyConstraints("create_clock -period not_a_number [get_ports clk]\n")
        let result = try await fixture.execute()
        try Self.expectSingleDiagnostic(
            result, code: "RTL_CONSTRAINT_PARSE_FAILED", actions: ["correct_sdc_constraints"]
        )
    }

    @Test("unsupported semantics state the count and the applied limit")
    func unsupportedSemantics() async throws {
        let source = "`include \"missing.svh\"\nmodule top(input logic a, output logic q); assign q = a; endmodule"
        let result = try await Fixture(source, analysis: .lint).execute()
        #expect(result.status == .blocked)
        #expect(result.payload.coverage.unsupportedConstructs == ["include:missing.svh"])
        let diagnostic = try #require(result.rtlDiagnostics.first { $0.code == "RTL_UNSUPPORTED_SEMANTICS" })
        #expect(diagnostic.suggestedActions.isEmpty)
        #expect(diagnostic.message
            == "The analysis is blocked: 1 unsupported constructs exceed the policy limit maximumUnsupportedConstructs=0.")
    }

    @Test("tool and output failures carry no action")
    func toolFailures() {
        let failures: [RTLVerificationExecutionError] = [
            .artifactWriteFailed(artifactID: "report", reason: "The device is full."),
            .externalToolFailed(tool: "/tool", reason: "exit status 3"),
        ]
        for failure in failures {
            let diagnostic = RTLVerificationExecutionSupport.makeDiagnostic(failure, status: .blocked)
            #expect(diagnostic.suggestedActions.isEmpty)
            #expect(diagnostic.message == failure.localizedDescription)
        }
    }

    @Test("rejected tool trust and external execution failure carry no action")
    func externalFailures() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let rejected = try await Self.externalEngine(output: Data(), trust: .rejected).execute(fixture.request)
        try Self.expectSingleDiagnostic(rejected, code: "RTL_EXTERNAL_TOOL_TRUST_REJECTED", actions: [])

        let failed = try await Self.externalEngine(output: nil).execute(fixture.request)
        try Self.expectSingleDiagnostic(failed, code: "RTL_EXTERNAL_TOOL_FAILED", actions: [])
        #expect(failed.rtlDiagnostics.first?.message.contains("exit status 3") == true)
    }

    @Test("an analysis outside the tool declaration names the request correction")
    func externalUnsupportedAnalysis() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .cdc)
        let result = try await Self.externalEngine(output: Data()).execute(fixture.request)
        try Self.expectSingleDiagnostic(
            result, code: "RTL_EXTERNAL_ANALYSIS_UNSUPPORTED", actions: ["use_supported_analysis"]
        )
        #expect(result.rtlDiagnostics.first?.message.contains("declared analyses: lint.") == true)
    }

    @Test("a proof view outside the tool declaration names the request correction")
    func externalUnsupportedProofView() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let result = try await Self.externalEngine(output: Data(), proofViews: []).execute(fixture.request)
        try Self.expectSingleDiagnostic(
            result, code: "RTL_EXTERNAL_PROOF_VIEW_UNSUPPORTED", actions: ["use_supported_proof_view"]
        )
    }

    @Test("an invalid tool timeout names its correction without a value")
    func externalInvalidTimeout() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let result = try await Self.externalEngine(output: Data(), timeoutSeconds: 0).execute(fixture.request)
        try Self.expectSingleDiagnostic(
            result, code: "RTL_EXTERNAL_TIMEOUT_INVALID", actions: ["correct_tool_timeout"]
        )
    }

    @Test("an unproven external result is blocked without an action")
    func externalUnprovenResult() async throws {
        let source = "module top(input logic a, output logic q); assign q = a; endmodule"
        let fixture = try Fixture(source, analysis: .formalEquivalence, reference: source)
        let native = try await fixture.execute()
        #expect(native.status == .completed)
        var payload = native.payload
        payload.record.implementationID = "external-tool"
        payload.record.implementationVersion = "1"
        payload.proofStatus = "unknown"
        let instant = Date(timeIntervalSince1970: 1)
        let output = try RTLVerificationResult(
            schemaVersion: RTLVerificationResult.currentSchemaVersion,
            runID: native.runID, status: .completed, diagnostics: [], artifactBindings: [],
            provenance: try makeRTLTestProvenance(
                engineID: RTLVerificationAnalysis.formalEquivalence.stageID, implementationID: "external-tool",
                implementationVersion: "1", startedAt: instant, completedAt: instant
            ),
            payload: payload
        )
        let result = try await Self.externalEngine(
            output: try JSONEncoder().encode(output), analyses: [.formalEquivalence]
        ).execute(fixture.request)
        try Self.expectSingleDiagnostic(result, code: "RTL_EXTERNAL_PROOF_UNPROVEN", actions: [])
    }

    @Test("cancelled lint carries no action")
    func cancelledLint() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fixture.execute()
        }
        let result = try await task.value
        #expect(result.status == .cancelled)
        #expect(!result.rtlDiagnostics.isEmpty)
        #expect(result.rtlDiagnostics.allSatisfy { $0.suggestedActions.isEmpty })
    }

    @Test("actions supplied by an external tool are cleared and its facts are retained")
    func externalActionsAreCleared() async throws {
        let fixture = try Fixture("module top; endmodule", analysis: .lint)
        let native = try await fixture.execute()
        var payload = native.payload
        payload.record.implementationID = "external-tool"
        payload.record.implementationVersion = "1"
        let supplied = RTLDiagnostic(
            severity: .warning, code: "TOOL_NOTE", message: "Signal n1 has no load.", entity: "top.n1",
            suggestedActions: ["resize_expression", "approve_design"]
        )
        let instant = Date(timeIntervalSince1970: 1)
        let output = try RTLVerificationResult(
            schemaVersion: RTLVerificationResult.currentSchemaVersion,
            runID: native.runID, status: .completed, diagnostics: [supplied], artifactBindings: [],
            provenance: try makeRTLTestProvenance(
                engineID: RTLVerificationAnalysis.lint.stageID, implementationID: "external-tool",
                implementationVersion: "1", startedAt: instant, completedAt: instant
            ),
            payload: payload
        )
        let encoded = try JSONEncoder().encode(output)
        #expect(String(decoding: encoded, as: UTF8.self).contains("approve_design"))

        let result = try await Self.externalEngine(output: encoded).execute(fixture.request)
        var expected = supplied
        expected.suggestedActions = []
        #expect(result.status == .completed)
        #expect(result.rtlDiagnostics == [expected])
    }

    @Test("the stage audit record encodes facts only and refuses superseded versions")
    func stageAuditRecord() throws {
        let record = RTLVerificationStageAuditRecord(
            stageID: "rtl.lint", runID: "run", requestDigest: "digest", status: .failed,
            evidenceMaturity: .unassessed, artifactIDs: ["report"], resumable: false
        )
        let encoded = try JSONEncoder().encode(record)
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(Set(object.keys) == [
            "schemaVersion", "stageID", "runID", "requestDigest", "status", "evidenceMaturity",
            "artifactIDs", "resumable", "generatedAt",
        ])
        #expect(try JSONDecoder().decode(RTLVerificationStageAuditRecord.self, from: encoded) == record)
        try Self.expectRefusal(of: record, schemaVersion: 1)
    }

    @Test("the lint rule catalog lists its exact codes and defines facts only")
    func lintRuleCatalog() throws {
        #expect(RTLVerificationLintRuleCatalog.rules.map(\.code) == [
            "LOGIC_TOP_MISSING", "LOGIC_TOP_UNRESOLVED", "LOGIC_DUPLICATE_MODULE", "LOGIC_DUPLICATE_SYMBOL",
            "LOGIC_INSTANCE_UNRESOLVED", "LOGIC_REFERENCE_UNRESOLVED", "RTL_WIDTH_MISMATCH",
            "RTL_MULTIPLE_DRIVER", "RTL_SEQUENTIAL_BLOCKING_ASSIGNMENT", "RTL_COMBINATIONAL_LOOP",
            "RTL_OUTPUT_UNDRIVEN",
        ])
        let encoded = try JSONEncoder().encode(RTLVerificationLintRuleCatalog.rules)
        let rules = try #require(try JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        #expect(rules.allSatisfy { Set($0.keys) == ["code", "severity", "title", "description"] })
    }

    @Test("capabilities list exactly the executed analyses")
    func capabilities() {
        #expect(RTLVerificationEngine.capabilities.map(\.engineID)
            == [RTLVerificationAnalysis.lint, .cdc, .rdc, .formalEquivalence].map(\.stageID))
        #expect(RTLVerificationEngine.capabilities.last?.features == [
            "canonical-structural-equivalence", "counterexample-artifact", "explicit-proof-view",
        ])
    }

    // MARK: - Support

    private static func expectSingleDiagnostic(
        _ result: RTLVerificationResult,
        code: String,
        actions: [String]
    ) throws {
        #expect(result.status == .blocked)
        let diagnostic = try #require(result.rtlDiagnostics.first)
        #expect(result.rtlDiagnostics.count == 1)
        #expect(diagnostic.code == code)
        #expect(diagnostic.suggestedActions == actions)
    }

    /// Checks that `value` decodes at its own version and is refused at `schemaVersion`.
    private static func expectRefusal<Value: Codable>(of value: Value, schemaVersion: Int) throws {
        let encoded = try JSONEncoder().encode(value)
        _ = try JSONDecoder().decode(Value.self, from: encoded)
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["schemaVersion"] = schemaVersion
        let superseded = try JSONSerialization.data(withJSONObject: object)
        let error = #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(Value.self, from: superseded)
        }
        guard case .dataCorrupted(let context)? = error else {
            Issue.record("Expected a schema version refusal, got \(String(describing: error)).")
            return
        }
        #expect(context.debugDescription.contains("schema version \(schemaVersion)"))
    }

    private static func keys(in value: Any) -> Set<String> {
        if let object = value as? [String: Any] {
            return object.reduce(into: Set(object.keys)) { $0.formUnion(keys(in: $1.value)) }
        }
        if let array = value as? [Any] {
            return array.reduce(into: Set<String>()) { $0.formUnion(keys(in: $1)) }
        }
        return []
    }

    /// Creates an external engine, lint-only by default, that returns `output`, or fails when it is `nil`.
    private static func externalEngine(
        output: Data?,
        trust: ToolTrustDecisionStatus = .eligible,
        analyses: [RTLVerificationAnalysis] = [.lint],
        proofViews: [RTLVerificationProofView] = RTLVerificationProofView.allCases,
        timeoutSeconds: TimeInterval = 60
    ) -> ExternalRTLVerificationEngine {
        ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "external-tool", executablePath: "/external/tool", version: "1",
                supportedAnalyses: analyses, supportedProofViews: proofViews, timeoutSeconds: timeoutSeconds
            ),
            trustDecision: ToolTrustDecision(toolID: "external-tool", status: trust),
            runner: FixedRunner(output: output)
        )
    }

    private struct FixedRunner: RTLExternalToolProcessRunning {
        let output: Data?

        func run(executableURL: URL, arguments: [String], standardInput: Data) async throws -> Data {
            guard let output else {
                throw RTLVerificationExecutionError.externalToolFailed(
                    tool: executableURL.path, reason: "exit status 3"
                )
            }
            return output
        }
    }

    /// An in-memory request over real RTL source.
    private struct Fixture {
        var request: RTLVerificationRequest
        var artifacts: [String: Data]

        init(_ source: String, analysis: RTLVerificationAnalysis, reference: String? = nil) throws {
            let data = Data(source.utf8)
            let binding = makeTestArtifactBinding(path: "top.sv", kind: .rtl, format: .systemVerilog, data: data)
            artifacts = [binding.path: data]
            var referenceBindings: [RTLArtifactBinding] = []
            if let reference {
                let bytes = Data(reference.utf8)
                let bound = makeTestArtifactBinding(
                    path: "reference.sv", kind: .rtl, format: .systemVerilog, data: bytes
                )
                referenceBindings = [bound]
                artifacts[bound.path] = bytes
            }
            request = RTLVerificationRequest(
                runID: "boundary",
                inputBindings: [binding],
                design: Self.design(binding),
                referenceDesign: referenceBindings.first.map(Self.design),
                referenceInputBindings: referenceBindings,
                analysis: analysis
            )
        }

        private static func design(_ binding: RTLArtifactBinding) -> LogicDesignReference {
            LogicDesignReference(
                artifact: binding.reference,
                topDesignName: "top",
                designDigest: binding.reference.digest.hexadecimalValue
            )
        }

        mutating func supplyConstraints(_ text: String) {
            let data = Data(text.utf8)
            let binding = makeTestArtifactBinding(path: "top.sdc", kind: .constraint, format: .sdc, data: data)
            artifacts[binding.path] = data
            request.constraints = RTLConstraintReference(artifact: binding.reference, modeIDs: [])
            request.appendInputBindings([binding])
        }

        func execute(
            writer: InMemoryRTLArtifactStore = InMemoryRTLArtifactStore()
        ) async throws -> RTLVerificationResult {
            try await RTLVerificationEngine(environment: .init(
                reader: InMemoryRTLArtifactReader(artifacts: artifacts),
                writer: writer
            )).execute(request)
        }
    }
}
