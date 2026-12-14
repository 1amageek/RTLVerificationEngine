import CircuiteFoundation
import CircuiteFoundationCrypto
import Foundation
import Darwin
import LogicIR
import LogicDesignSerialization
import Testing
import RTLVerificationCore
import RTLVerificationEngine
import ToolQualification

@Suite("RTL external engine")
struct ExternalEngineTests {
    @Test("ToolQualification-rejected external tools are blocked")
    func rejectedToolIsBlocked() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-blocked",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "unqualified-tool",
                executablePath: "/missing/tool",
                version: "unknown",
                supportedAnalyses: [.lint]
            ),
            trustDecision: ToolTrustDecision(toolID: "unqualified-tool", status: .rejected),
            runner: NeverCalledRunner()
        )
        let result = try await engine.execute(request)
        #expect(result.status == .blocked)
        #expect(result.rtlDiagnostics.first?.code == "RTL_EXTERNAL_TOOL_TRUST_REJECTED")
    }

    @Test("qualified external tools return a validated envelope")
    func qualifiedToolReturnsEnvelope() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-qualified",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let output = try makeEnvelope(request: request)
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-tool",
                executablePath: "/qualified/tool",
                version: "1",
                supportedAnalyses: [.lint],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-tool", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output))
        )

        let result = try await engine.execute(request)

        #expect(result.status == .completed)
        #expect(result.provenance.producer.identifier == "qualified-tool")
    }

    @Test("external proof-view mismatches are rejected")
    func externalProofViewMismatchIsRejected() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-proof-view-mismatch",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .formalEquivalence,
            proofView: .rtlToSynthesized
        )
        var output = try makeEnvelope(
            request: request,
            implementationID: "qualified-formal-tool"
        )
        output.payload.proofView = .rtlToRtlStructural
        let encoded = try JSONEncoder().encode(output)
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-formal-tool",
                executablePath: "/qualified/formal-tool",
                version: "1",
                supportedAnalyses: [.formalEquivalence],
                supportedProofViews: [.rtlToSynthesized],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-formal-tool", status: .eligible),
            runner: StaticOutputRunner(output: encoded)
        )

        do {
            _ = try await engine.execute(request)
            Issue.record("A proof-view mismatch must be rejected.")
        } catch let error as RTLVerificationExecutionError {
            #expect(error == .invalidArtifact("External result proof view does not match the request."))
        }
    }

    @Test("external result identity is bound to the descriptor")
    func externalResultIdentityMismatchIsRejected() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-identity-mismatch",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        var output = try makeEnvelope(request: request)
        output = try replacingRTLTestProducer(
            in: output,
            implementationID: "other-tool",
            implementationVersion: output.provenance.producer.version
        )
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-tool",
                executablePath: "/qualified/tool",
                version: "1",
                supportedAnalyses: [.lint],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-tool", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output))
        )

        do {
            _ = try await engine.execute(request)
            Issue.record("An external result from another implementation must be rejected.")
        } catch let error as RTLVerificationExecutionError {
            #expect(error == .invalidArtifact("External result implementation ID does not match the tool descriptor."))
        }
    }

    @Test("external engine forwards the configured process timeout")
    func externalTimeoutIsForwarded() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-timeout",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let output = try JSONEncoder().encode(try makeEnvelope(
            request: request,
            implementationID: "timed-tool"
        ))
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "timed-tool",
                executablePath: "/qualified/timed-tool",
                version: "1",
                supportedAnalyses: [.lint],
                timeoutSeconds: 0.25
            ),
            trustDecision: ToolTrustDecision(toolID: "timed-tool", status: .eligible),
            runner: TimeoutAssertingRunner(expectedTimeout: 0.25, output: output)
        )

        let result = try await engine.execute(request)

        #expect(result.status == .completed)
    }

    @Test("invalid external timeouts are blocked before execution")
    func invalidExternalTimeoutBlocks() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-invalid-timeout",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "invalid-timeout-tool",
                executablePath: "/invalid/timeout-tool",
                version: "1",
                supportedAnalyses: [.lint],
                timeoutSeconds: 0
            ),
            trustDecision: ToolTrustDecision(toolID: "invalid-timeout-tool", status: .eligible),
            runner: NeverCalledRunner()
        )

        let result = try await engine.execute(request)

        #expect(result.status == .blocked)
        #expect(result.rtlDiagnostics.first?.code == "RTL_EXTERNAL_TIMEOUT_INVALID")
    }

    @Test("external engine executes a real process and binds the request digest")
    func externalEngineExecutesRealProcess() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-real-process",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let requestDigest = try RTLVerificationRequestDigest.make(request)
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appending(path: "rtl-external-engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
        defer {
            do {
                try FileManager.default.removeItem(at: temporaryDirectory)
            } catch {
                Issue.record("Could not remove external engine fixture: \(error.localizedDescription)")
            }
        }

        let templateURL = temporaryDirectory.appending(path: "envelope.json")
        let scriptURL = temporaryDirectory.appending(path: "oracle.sh")
        var template = String(
            data: try JSONEncoder().encode(makeEnvelope(request: request, implementationID: "real-tool")),
            encoding: .utf8
        ) ?? ""
        template = template.replacingOccurrences(of: requestDigest, with: "REQUEST_DIGEST")
        try template.write(to: templateURL, atomically: true, encoding: .utf8)
        try """
        #!/bin/sh
        set -eu
        input="$(cat)"
        digest="$(printf '%s' "$input" | shasum -a 256 | awk '{print $1}')"
        sed "s/REQUEST_DIGEST/$digest/g" "$1"
        """.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )

        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "real-tool",
                executablePath: scriptURL.path,
                version: "1",
                supportedAnalyses: [.lint],
                timeoutSeconds: 5
            ),
            trustDecision: ToolTrustDecision(toolID: "real-tool", status: .eligible),
            additionalArguments: [templateURL.path]
        )

        let result = try await engine.execute(request)

        #expect(result.status == .completed)
        #expect(result.payload.requestDigest == requestDigest)
        #expect(result.provenance.producer.identifier == "real-tool")
    }

    @Test("external engine blocks when a real process exceeds its timeout")
    func externalEngineRealProcessTimeoutBlocks() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-real-timeout",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "real-timeout-tool",
                executablePath: "/bin/sh",
                version: "1",
                supportedAnalyses: [.lint],
                timeoutSeconds: 0.05
            ),
            trustDecision: ToolTrustDecision(toolID: "real-timeout-tool", status: .eligible),
            additionalArguments: ["-c", "exec sleep 1"]
        )

        let result = try await engine.execute(request)

        #expect(result.status == .blocked)
        #expect(result.rtlDiagnostics.first?.code == "RTL_EXTERNAL_TOOL_FAILED")
    }

    @Test("external process drains stdout and stderr while the process is running")
    func externalProcessDrainsBothStreams() async throws {
        let runner = FoundationRTLExternalToolProcessRunner()
        let output = try await runner.run(
            executableURL: URL(filePath: "/bin/sh"),
            arguments: [
                "-c",
                "i=0; while [ $i -lt 4096 ]; do printf 'stdout-%s\\n' \"$i\"; printf 'stderr-%s\\n' \"$i\" >&2; i=$((i+1)); done; cat >/dev/null; printf 'complete\\n'"
            ],
            standardInput: Data(repeating: 0x61, count: 256 * 1024),
            timeout: 5
        )
        #expect(String(decoding: output, as: UTF8.self).hasSuffix("complete\n"))
    }

    @Test("external process timeout terminates its process tree")
    func externalProcessTimeoutTerminatesTree() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "rtl-process-tree-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let childPIDPath = directory.appending(path: "child.pid")
        let command = "sleep 10 & child=$!; printf '%s' \"$child\" > \"\(childPIDPath.path(percentEncoded: false))\"; wait"
        do {
            _ = try await FoundationRTLExternalToolProcessRunner().run(
                executableURL: URL(filePath: "/bin/sh"),
                arguments: ["-c", command],
                standardInput: Data(),
                timeout: 0.2
            )
            Issue.record("The process tree fixture must time out.")
        } catch is RTLVerificationExecutionError {
            // Expected timeout.
        }
        let childPIDText = try String(contentsOf: childPIDPath, encoding: .utf8)
        let childPID = try #require(pid_t(childPIDText))
        #expect(kill(childPID, 0) == -1)
        #expect(errno == ESRCH)
    }

    @Test("external process cancellation terminates its process tree")
    func externalProcessCancellationTerminatesTree() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "rtl-process-cancellation-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let childPIDPath = directory.appending(path: "child.pid")
        let command = "sleep 10 & child=$!; printf '%s' \"$child\" > \"\(childPIDPath.path(percentEncoded: false))\"; wait"
        let task = Task {
            try await FoundationRTLExternalToolProcessRunner().run(
                executableURL: URL(filePath: "/bin/sh"),
                arguments: ["-c", command],
                standardInput: Data(),
                timeout: 30
            )
        }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: childPIDPath.path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelling the external process task must throw CancellationError.")
        } catch is CancellationError {
            // Expected cancellation after process-tree cleanup.
        }
        let childPIDText = try String(contentsOf: childPIDPath, encoding: .utf8)
        let childPID = try #require(pid_t(childPIDText))
        #expect(kill(childPID, 0) == -1)
        #expect(errno == ESRCH)
    }

    @Test("independent oracle executor binds the oracle to the native request")
    func independentOracleExecutorBindsNativeRequest() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-oracle",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let native = try makeEnvelope(
            request: request,
            implementationID: "native-rtl-verification"
        )
        let oracle = try makeEnvelope(
            request: request,
            implementationID: "independent-oracle"
        )
        let executor = ExternalRTLVerificationOracleExecutor(
            descriptor: RTLExternalToolDescriptor(
                toolID: "independent-oracle",
                executablePath: "/qualified/oracle",
                version: "1",
                supportedAnalyses: [.lint],
            ),
            trustDecision: ToolTrustDecision(toolID: "independent-oracle", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(oracle))
        )

        let result = try await executor.execute(request, native: native)

        #expect(result.provenance.producer.identifier == "independent-oracle")
        #expect(result.payload.requestDigest == native.payload.requestDigest)
    }

    @Test("independent oracle executor rejects self-correlation")
    func independentOracleExecutorRejectsSelfCorrelation() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-oracle-self",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        let native = try makeEnvelope(request: request, implementationID: "same-tool")
        let oracle = try makeEnvelope(request: request, implementationID: "same-tool")
        let executor = ExternalRTLVerificationOracleExecutor(
            descriptor: RTLExternalToolDescriptor(
                toolID: "same-tool",
                executablePath: "/qualified/oracle",
                version: "1",
                supportedAnalyses: [.lint],
            ),
            trustDecision: ToolTrustDecision(toolID: "same-tool", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(oracle))
        )

        do {
            _ = try await executor.execute(request, native: native)
            Issue.record("An oracle must not use the native implementation.")
        } catch let error as RTLVerificationExecutionError {
            #expect(error == .invalidArtifact(
                "Oracle result implementation must be independent from the native implementation."
            ))
        }
    }

    @Test("solver-backed external proof requires a digest-bound proof artifact")
    func solverBackedExternalProofRequiresArtifact() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-solver-artifact",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .formalEquivalence,
            proofView: .rtlToSynthesized
        )
        let output = try makeEnvelope(
            request: request,
            implementationID: "qualified-solver"
        )
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-solver",
                executablePath: "/qualified/solver",
                version: "1",
                supportedAnalyses: [.formalEquivalence],
                supportedProofViews: [.rtlToSynthesized],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-solver", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output))
        )

        do {
            _ = try await engine.execute(request)
            Issue.record("A solver-backed proof without a retained certificate must be rejected.")
        } catch let error as RTLVerificationExecutionError {
            #expect(error == .invalidArtifact(
                "A solver-backed proof result must identify at least one unique proof artifact."
            ))
        }
    }

    @Test("solver-backed external proof accepts a digest-bound proof artifact")
    func solverBackedExternalProofAcceptsArtifact() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-solver-artifact-valid",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .formalEquivalence,
            proofView: .rtlToSynthesized
        )
        let proofData = Data("verified-proof".utf8)
        let proofBinding = makeTestArtifactBinding(
            artifactID: "solver-proof-certificate",
            path: "proof/certificate.json",
            kind: .report,
            format: .json,
            role: .output,
            sha256: SHA256ContentDigester().sha256(data: proofData),
            byteCount: Int64(proofData.count)
        )
        var output = try makeEnvelope(
            request: request,
            implementationID: "qualified-solver",
            artifactBindings: [proofBinding]
        )
        output.payload.proofArtifactIDs = [proofBinding.logicalID]
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-solver",
                executablePath: "/qualified/solver",
                version: "1",
                supportedAnalyses: [.formalEquivalence],
                supportedProofViews: [.rtlToSynthesized],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-solver", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output)),
            artifactReader: InMemoryRTLArtifactReader(
                bindings: [proofBinding],
                dataByLogicalID: [proofBinding.logicalID: proofData]
            )
        )

        let result = try await engine.execute(request)

        #expect(result.status == .completed)
        #expect(result.artifactBindings.first?.logicalID == "solver-proof-certificate")
    }

    @Test("solver-backed external proof rejects bytes that do not match the retained artifact")
    func solverBackedExternalProofRejectsTamperedArtifact() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-solver-artifact-tampered",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .formalEquivalence,
            proofView: .rtlToSynthesized
        )
        let declaredData = Data("declared-proof".utf8)
        let tamperedData = Data("tampered-proof".utf8)
        let proofBinding = makeTestArtifactBinding(
            artifactID: "solver-proof-certificate",
            path: "proof/certificate.json",
            kind: .report,
            format: .json,
            role: .output,
            sha256: SHA256ContentDigester().sha256(data: declaredData),
            byteCount: Int64(declaredData.count)
        )
        var output = try makeEnvelope(
            request: request,
            implementationID: "qualified-solver",
            artifactBindings: [proofBinding]
        )
        output.payload.proofArtifactIDs = [proofBinding.logicalID]
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-solver",
                executablePath: "/qualified/solver",
                version: "1",
                supportedAnalyses: [.formalEquivalence],
                supportedProofViews: [.rtlToSynthesized],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-solver", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output)),
            artifactReader: InMemoryRTLArtifactReader(
                bindings: [proofBinding],
                dataByLogicalID: [proofBinding.logicalID: tamperedData]
            )
        )

        do {
            _ = try await engine.execute(request)
            Issue.record("Tampered proof bytes must be rejected.")
        } catch is RTLVerificationExecutionError {
            // Expected typed integrity failure.
        }
    }

    private func makeEnvelope(
        request: RTLVerificationRequest,
        implementationID: String = "qualified-tool",
        implementationVersion: String = "1",
        artifactBindings: [RTLArtifactBinding] = []
    ) throws -> RTLVerificationResult {
        let now = Date(timeIntervalSince1970: 1)
        return try RTLVerificationResult(
            schemaVersion: RTLVerificationRequest.currentSchemaVersion,
            runID: request.runID,
            status: .completed,
            artifactBindings: artifactBindings,
            provenance: try makeRTLTestProvenance(
                engineID: request.analysis.stageID,
                implementationID: implementationID,
                implementationVersion: implementationVersion,
                startedAt: now,
                completedAt: now
            ),
            payload: RTLVerificationPayload(
                findingCount: 0,
                requestDigest: try RTLVerificationRequestDigest.make(request),
                proofStatus: request.analysis == .formalEquivalence ? "proved" : nil,
                analysis: request.analysis,
                record: RTLVerificationEvidenceAssessment(
                    implementationID: implementationID,
                    implementationVersion: implementationVersion,
                    maturity: .unassessed
                ),
                proofView: request.proofView,
                assumptions: request.assumptions
            )
        )
    }

    @Test("external results must bind to the exact request digest")
    func externalRequestDigestMismatchIsRejected() async throws {
        let artifactBinding = makeTestArtifactBinding(
            artifactID: "rtl-input",
            path: "top.sv",
            kind: .rtl,
            format: .systemVerilog
        )
        let artifact = artifactBinding.reference
        let request = RTLVerificationRequest(
            runID: "external-request-digest-mismatch",
            inputBindings: [artifactBinding],
            design: LogicDesignReference(
                artifact: artifact,
                topDesignName: "top",
                designDigest: "digest"
            ),
            analysis: .lint
        )
        var output = try makeEnvelope(request: request)
        output.payload.requestDigest = "wrong-request-digest"
        let engine = ExternalRTLVerificationEngine(
            descriptor: RTLExternalToolDescriptor(
                toolID: "qualified-tool",
                executablePath: "/qualified/tool",
                version: "1",
                supportedAnalyses: [.lint],
            ),
            trustDecision: ToolTrustDecision(toolID: "qualified-tool", status: .eligible),
            runner: StaticOutputRunner(output: try JSONEncoder().encode(output))
        )

        do {
            _ = try await engine.execute(request)
            Issue.record("An external result for another request must be rejected.")
        } catch let error as RTLVerificationExecutionError {
            #expect(error == .invalidArtifact("External result request digest does not match the request."))
        }
    }

    private struct NeverCalledRunner: RTLExternalToolProcessRunning {
        func run(executableURL: URL, arguments: [String], standardInput: Data) async throws -> Data {
            throw RTLVerificationExecutionError.externalToolFailed(
                tool: executableURL.path,
                reason: "The runner must not be called for an unqualified tool."
            )
        }
    }

    private struct StaticOutputRunner: RTLExternalToolProcessRunning {
        let output: Data

        func run(executableURL: URL, arguments: [String], standardInput: Data) async throws -> Data {
            output
        }
    }

    private struct TimeoutAssertingRunner: RTLExternalToolProcessRunningWithTimeout {
        let expectedTimeout: TimeInterval
        let output: Data

        func run(
            executableURL: URL,
            arguments: [String],
            standardInput: Data,
            timeout: TimeInterval
        ) async throws -> Data {
            guard timeout == expectedTimeout else {
                throw RTLVerificationExecutionError.externalToolFailed(
                    tool: executableURL.path,
                    reason: "The configured timeout was not forwarded."
                )
            }
            return output
        }

        func run(executableURL: URL, arguments: [String], standardInput: Data) async throws -> Data {
            output
        }
    }
}
