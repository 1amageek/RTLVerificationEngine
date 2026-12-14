import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFoundation
import Foundation
import FormalEquivalence
import LogicEngineCore
import LogicKernelCore
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ActualCellProofTests {
    static let liberty = """
    library(L){cell(AND){area:2;pin(B){direction:input;}pin(Z){direction:output;function:"A B";}pin(A){direction:input;}}
    cell(INV){area:1;pin(Z){direction:output;function:"!A";}pin(A){direction:input;}}
    cell(FF){area:3;ff(S,SN){next_state:"D";clocked_on:"C";clear:"!RN";}pin(Q){direction:output;function:"S";}
    pin(D){direction:input;}pin(C){direction:input;}pin(RN){direction:input;}}
    cell(LATCH){area:3;latch(S,SN){data_in:"D";enable:"G";}pin(Q){direction:output;function:"S";}pin(D){direction:input;}pin(G){direction:input;}}
    cell(TIE){area:1;pin(LO){direction:output;function:"0";}pin(HI){direction:output;function:"!0";}}}
    """
    func limits(work: UInt64 = 1_000_000_000, output: UInt64 = 10_000_000, timeout: UInt64 = 10_000_000_000) -> LogicRuntimeLimits {
        var maximums = Dictionary(uniqueKeysWithValues: LogicResource.allCases.map { ($0.rawValue, UInt64(1_000_000_000)) })
        maximums[LogicResource.workUnits.rawValue] = work
        return .init(kernelMaximums: maximums, maximumInputBytes: 50_000_000, maximumOutputBytes: output,
            timeoutNanoseconds: timeout, maximumTokens: 10_000, maximumTableEntries: 500,
            maximumNesting: 64, maximumCutInputs: 3, maximumCellInputs: 4, maximumCutsPerNode: 8,
            firstLibraryEntityID: 100_000, firstMappedEntityID: 1_000_000)
    }
    func input(_ data: Data, name: String, format: ArtifactFormat, root: URL) throws -> LogicArtifactBinding {
        let url = root.appending(path: name); try data.write(to: url)
        return try .local(reference: .init(digest: SHA256ContentDigester().digest(data: data, using: .sha256),
            byteCount: UInt64(data.count), descriptor: .init(role: .input, kind: .rtl, format: format)), fileURL: url)
    }
    func request(root: URL, source: String = "module top(input [7:0] a,b,output [7:0] y);assign y=a&b;endmodule",
                 limits: LogicRuntimeLimits? = nil, constraints: LogicSynthesisConstraints = .init(),
                 policy: LogicSynthesisRealizationPolicy = .standardNetlist) throws -> LogicEngineRuntime.LogicSynthesisRequest {
        let source = try input(Data(source.utf8), name: "top.sv", format: .systemVerilog, root: root)
        let library = try input(Data(Self.liberty.utf8), name: "cells.lib", format: .liberty, root: root)
        return .init(runID: "actual-runtime", sources: [.init(logicalName: "top.sv", artifact: source)],
            roots: ["top.sv"], top: "top", library: library, limits: limits ?? self.limits(), constraints: constraints, realizationPolicy: policy)
    }
    func temporary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "logic-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    @Test func functionalExportsCheckActualCellsAndRejectModifiedProof() async throws {
        let root = try temporary(); defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
        let store = FileSystemLogicArtifactStore(rootDirectory: root)
        let synthesis = try await NativeLogicSynthesisEngine(artifactStore: store).execute(request(root: root))
        let checker: any LogicEquivalenceExecuting = NativeLogicEquivalenceEngine(artifactStore: store)
        let check = LogicEquivalenceRequest(runID: "formal-check", receipt: synthesis.receipt, limits: limits())
        let result = try await checker.execute(check)
        #expect(result.equivalent && result.proofKind == "combinational-rup")
        try Data("corrupt".utf8).write(to: synthesis.payload.proof.localFileURL(relativeTo: root, outputRoot: nil))
        await #expect(throws: (any Error).self) { try await checker.execute(check) }
    }

    @Test func currentReceiptsRetainRealizationAndIndependentProofKinds() async throws {
        let retained = ProcessInfo.processInfo.environment["RTL11R_FIXTURE_ROOT"]
        let root: URL
        if let retained { root = URL(fileURLWithPath: retained, isDirectory: true) }
        else { root = try temporary() }
        if retained != nil { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        defer { if retained == nil { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } } }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let fixtures: [(String, String, LogicSynthesisRealizationPolicy, String)] = [
            ("combinational", "module top(input a,b,output y);assign y=a&b;endmodule", .standardNetlist, "combinational-rup"),
            ("inductive", "module top(input clk,rst_n,d,output reg q);always @(posedge clk or negedge rst_n) if(!rst_n) q<=1'b0;else q<=d;endmodule", .standardNetlist, "state-preserving-induction-rup"),
            ("physical-tie", "module top(output y);assign y=1'b0;endmodule", .physicalCells, "combinational-rup")
        ]
        for (name, source, policy, proofKind) in fixtures {
            let directory = root.appending(path: name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let store = FileSystemLogicArtifactStore(rootDirectory: directory)
            let producer: any LogicEngineRuntime.LogicSynthesisExecuting = NativeLogicSynthesisEngine(artifactStore: store)
            let synthesis = try await producer.execute(request(root: directory, source: source, policy: policy))
            #expect(synthesis.payload.schemaVersion == 4)
            #expect(synthesis.payload.algorithm == "logic.actual-cell.synthesis.v7")
            #expect(synthesis.payload.producer.identifier == "logic.actual-cell.synthesis")
            #expect(synthesis.payload.producer.version == "1.5.0")
            #expect(synthesis.payload.producer.build != nil)
            #expect(synthesis.payload.realizationPolicy == policy)
            #expect(synthesis.payload.proofKind == proofKind)
            let consumer: any LogicEquivalenceExecuting = NativeLogicEquivalenceEngine(artifactStore: store)
            let check = LogicEquivalenceRequest(runID: "rtl-consumer-\(name)", receipt: synthesis.receipt, limits: limits())
            let replay = try await consumer.execute(check)
            #expect(replay.equivalent && replay.proofKind == proofKind)
            let loader: any LogicSynthesisArtifactLoading = NativeLogicSynthesisEngine(artifactStore: store)
            let checked = try await loader.load(synthesis.receipt, limits: limits())
            try checked.equivalence.requireBinding(to: checked.problem)
            try encoder.encode(check).write(to: directory.appending(path: "check.json"))
            try encoder.encode(synthesis).write(to: directory.appending(path: "synthesis.json"))
            try Data(synthesis.payload.proof.localFileURL(relativeTo: directory, outputRoot: nil).path.utf8)
                .write(to: directory.appending(path: "proof-path.txt"))
            if name == "combinational" {
                var old = try #require(JSONSerialization.jsonObject(with: encoder.encode(synthesis.payload)) as? [String: Any])
                old["algorithm"] = "logic.actual-cell.synthesis.v4"
                let bytes = try JSONSerialization.data(withJSONObject: old, options: [.sortedKeys])
                let url = directory.appending(path: "old-receipt.json"); try bytes.write(to: url)
                let binding = try LogicArtifactBinding.local(reference: ArtifactReference(
                    digest: SHA256ContentDigester().digest(data: bytes), byteCount: UInt64(bytes.count),
                    descriptor: synthesis.receipt.descriptor), fileURL: url)
                let oldCheck = LogicEquivalenceRequest(runID: "rtl-old-receipt", receipt: binding, limits: limits())
                await #expect(throws: LogicKernelError.invalidInput("Unsupported actual-cell receipt or algorithm")) {
                    try await consumer.execute(oldCheck)
                }
                try encoder.encode(oldCheck).write(to: directory.appending(path: "old-check.json"))
            }
        }
        let startup = root.appending(path: "startup-refusal")
        try FileManager.default.createDirectory(at: startup, withIntermediateDirectories: false)
        let source = "module top(input clk,d,output q);reg state=1'b0;always @(posedge clk) state<=d;assign q=state;endmodule"
        let engine = NativeLogicSynthesisEngine(artifactStore: FileSystemLogicArtifactStore(rootDirectory: startup))
        await #expect(throws: (any Error).self) { try await engine.execute(request(root: startup, source: source)) }
    }
}
