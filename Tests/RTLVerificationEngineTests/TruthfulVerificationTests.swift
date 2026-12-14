import CDCAnalysis
import FormalEquivalence
import Foundation
import LogicIR
import RTLLint
import RTLVerificationCore
import RTLVerificationEngine
import Testing

@Suite(.timeLimit(.minutes(1)))
struct TruthfulVerificationTests {
    private func execute(_ source: String, analysis: RTLVerificationAnalysis, reference: String? = nil) async throws -> RTLVerificationResult {
        let data = Data(source.utf8)
        let binding = makeTestArtifactBinding(path: "top.sv", kind: .rtl, format: .systemVerilog, data: data)
        var artifacts = [binding.path: data]
        var references: [RTLArtifactBinding] = []
        if let reference {
            let bytes = Data(reference.utf8)
            let bound = makeTestArtifactBinding(path: "reference.sv", kind: .rtl, format: .systemVerilog, data: bytes)
            references = [bound]; artifacts[bound.path] = bytes
        }
        let request = RTLVerificationRequest(runID: "truthful", inputBindings: [binding],
            design: LogicDesignReference(artifact: binding.reference, topDesignName: "top", designDigest: binding.reference.digest.hexadecimalValue),
            referenceDesign: references.first.map { LogicDesignReference(artifact: $0.reference, topDesignName: "top", designDigest: $0.reference.digest.hexadecimalValue) },
            referenceInputBindings: references, analysis: analysis)
        return try await RTLVerificationEngine(environment: .init(reader: InMemoryRTLArtifactReader(artifacts: artifacts), writer: InMemoryRTLArtifactStore())).execute(request)
    }

    @Test func genericEdgeProcessesPreserveClockCoverage() async throws {
        let crossing = try await execute("""
        module top(input clk1,clk2,d,output reg q);
          reg a;
          always @(posedge clk1) a <= d;
          always @(posedge clk2) q <= a;
        endmodule
        """, analysis: .cdc)
        #expect(crossing.status == .failed)
        #expect(crossing.payload.coverage.clockDomains == ["clk1", "clk2"])
        #expect(crossing.payload.findings.contains { $0.code == "CDC_UNSAFE_CROSSING" })
        let sync = try await execute("""
        module top(input c,d,output reg q);
          reg a;
          always @(negedge c) begin a <= d; q <= a; end
        endmodule
        """, analysis: .cdc)
        #expect(sync.payload.findings.contains { $0.code == "CDC_SYNCHRONIZER_RECOGNIZED" })
        let reset = try await execute("""
        module top(input c,rst_n,d,output reg q);
          always @(negedge rst_n or posedge c) if (!rst_n) q <= 0; else q <= d;
        endmodule
        """, analysis: .rdc)
        #expect(reset.payload.coverage.clockDomains == ["c"])
        #expect(reset.payload.coverage.resetDomains == ["rst_n@c"])
    }

    @Test func genericEventsRespectClockBoundaries() async throws {
        let lint = try await execute("module top(input c,d,output reg q);always @(posedge c) q=d;endmodule", analysis: .lint)
        #expect(lint.payload.findings.contains { $0.code == "RTL_SEQUENTIAL_BLOCKING_ASSIGNMENT" })
        let level = try await execute("module top(input c,d,output reg q);always @(c or d) q=d;endmodule", analysis: .cdc)
        #expect(level.payload.coverage.clockDomains.isEmpty)
        for events in ["posedge a or negedge b", "posedge a or b"] {
            let source = "module top(input a,b,d,output reg q);always @(\(events)) q<=d;endmodule"
            let ambiguous = try await execute(source, analysis: .cdc)
            #expect(ambiguous.status == .blocked)
        }
    }

    @Test(arguments: [
        "always_comb begin if (a) q = b; else q = a; end",
        "always_comb begin q = a; q = ~q; end",
        "always_ff @(posedge clk) begin if (a) q <= b; else q <= a; end"
    ])
    func oneProcessOwnsOneDriver(_ body: String) async throws {
        let result = try await execute("module top(input logic clk,a,b,output logic q); \(body) endmodule", analysis: .lint)
        #expect(result.status == .completed)
        #expect(!result.payload.findings.contains { $0.code == "RTL_MULTIPLE_DRIVER" || $0.code == "RTL_COMBINATIONAL_LOOP" })
    }

    @Test(arguments: ["always_comb begin q = ~q; end", "always_comb begin x = q; q = x; end", "assign x=q; always_comb q=x;"])
    func combinationalProcessesRetainFeedback(_ body: String) async throws {
        let result = try await execute("module top(output logic q); logic x; \(body) endmodule", analysis: .lint)
        #expect(result.status == .failed)
        #expect(result.payload.findings.contains { $0.code == "RTL_COMBINATIONAL_LOOP" })
    }

    @Test(arguments: [
        "always_ff @(posedge clk) begin s1 = async_in; s2 = s1; end",
        "always_ff @(posedge clk) begin if (enable) s1 <= async_in; else s2 <= s1; end",
        "always_ff @(posedge clk) s1 <= async_in; always_ff @(negedge clk) s2 <= s1;"
    ])
    func unsafePipelineNeverBecomesRecognized(_ body: String) async throws {
        let result = try await execute("module top(input logic clk,async_in,enable,output logic q); logic s1,s2; \(body) assign q=s2; endmodule", analysis: .cdc)
        #expect(result.status == .failed)
        #expect(!result.payload.findings.contains { $0.code == "CDC_SYNCHRONIZER_RECOGNIZED" })
        #expect(result.payload.findings.contains { $0.code == "CDC_ASYNCHRONOUS_INPUT" })
    }

    @Test(arguments: [
        "always_ff @(posedge clk) begin s1 <= async_in; s2 <= s1; end",
        "always_ff @(posedge clk) s1 <= async_in; always_ff @(posedge clk) s2 <= s1;",
        "always_ff @(posedge clk or negedge rst_n) begin if (!rst_n) begin s1<=1'b0; s2<=1'b0; end else begin s1<=async_in; s2<=s1; end end"
    ])
    func actualClockedPipelinesRemainSupported(_ body: String) async throws {
        let result = try await execute("module top(input logic clk,async_in,rst_n,output logic q); logic s1,s2; \(body) assign q=s2; endmodule", analysis: .cdc)
        #expect(result.status == .completed)
        #expect(result.payload.findings.contains { $0.code == "CDC_SYNCHRONIZER_RECOGNIZED" })
    }

    @Test(arguments: [
        ["always_ff @(posedge clk) q<=a;", "always_ff @(negedge clk) q<=a;"],
        ["always_comb if (select) q=a; else q=b;", "always_comb if (select) q=b; else q=a;"],
        ["always_comb begin x=a; q=x; end", "always_comb begin q=x; x=a; end"]
    ])
    func structuralComparisonPreservesProcessMeaning(_ pair: [String]) async throws {
        let prefix = "module top(input logic clk,select,a,b,output logic q); logic x; "
        let result = try await execute(prefix + pair[0] + " endmodule", analysis: .formalEquivalence, reference: prefix + pair[1] + " endmodule")
        #expect(result.status == .blocked)
        #expect(result.payload.proofStatus == "unproven")
        #expect(!result.payload.counterexampleArtifactIDs.isEmpty)
    }

    @Test func structuralSuccessNeverClaimsFunctionalProof() async throws {
        let source = "module top(input logic a,output logic q); assign q=a; endmodule"
        let result = try await execute(source, analysis: .formalEquivalence, reference: source)
        #expect(result.status == .completed)
        #expect(result.payload.proofStatus == "structurallyEquivalent")
        #expect(result.payload.proofEvidenceKind == .structuralComparison)
        #expect(result.payload.proofArtifactIDs.isEmpty)
    }

    @Test func boundedAndStructuralEvidenceCannotSatisfyFunctionalProof() {
        #expect(!RTLVerificationExecutionSupport.proofSatisfiesView(status: "proved", kind: .boundedTrace, view: .rtlToSynthesized))
        #expect(!RTLVerificationExecutionSupport.proofSatisfiesView(status: "proved", kind: .structuralComparison, view: .rtlToSynthesized))
        #expect(!RTLVerificationExecutionSupport.proofSatisfiesView(status: "structurallyEquivalent", kind: .structuralComparison, view: .rtlToSynthesized))
        #expect(!RTLVerificationExecutionSupport.proofSatisfiesView(status: "structurallyEquivalent", kind: nil, view: .rtlToRtlStructural))
    }

    @Test func oracleCorrelationPreservesEvidenceKind() async throws {
        let source = "module top(input logic a,output logic q);assign q=a;endmodule"
        let native = try await execute(source, analysis: .formalEquivalence, reference: source)
        var oracle = try replacingRTLTestProducer(in: native, implementationID: "independent-fixture", implementationVersion: "fixture")
        oracle.payload.proofEvidenceKind = .boundedTrace
        let correlation = RTLVerificationOracleCorrelator().correlate(caseID: "different-kind", native: native, oracle: oracle)
        #expect(!correlation.matched)
        #expect(correlation.mismatches.contains { $0.kind == .proofStatus })
    }
}
