import Darwin
import Foundation
import LogicIR
import LogicDesignSerialization
import PowerIntent
import RTLVerificationCore
import RTLVerificationEngine
import TimingCore
import CircuiteFoundation
import FormalEquivalence
import LogicEngineCore
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem

@main
struct RTLVerificationCLI {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            if arguments.first == "--actual-cell-request" {
                try await checkActualCell(arguments: arguments)
                return
            }
            let result = try await run(arguments: arguments)
            let data = try encode(result)
            print(String(decoding: data, as: UTF8.self))
            if result.status != .completed {
                exit(1)
            }
        } catch {
            let output: [String: String] = [
                "code": "RTL_CLI_FAILED",
                "cause": String(describing: error),
                "message": error.localizedDescription
            ]
            do {
                let data = try encode(output)
                FileHandle.standardError.write(data)
                FileHandle.standardError.write(Data("\n".utf8))
            } catch {
                FileHandle.standardError.write(Data("{\"code\":\"RTL_CLI_FAILED\"}\n".utf8))
            }
            exit(2)
        }
    }

    private static func checkActualCell(arguments: [String]) async throws {
        guard arguments.count == 8, arguments[2] == "--artifact-root",
              arguments[4] == "--maximum-request-bytes",
              let maximum = UInt64(arguments[5]), maximum > 0, maximum < UInt64(Int.max),
              arguments[6] == "--request-read-timeout-nanoseconds",
              let duration = UInt64(arguments[7]), duration > 0 else {
            throw RTLVerificationExecutionError.invalidRequest(
                "Use --actual-cell-request RELATIVE_JSON --artifact-root DIRECTORY --maximum-request-bytes POSITIVE_COUNT --request-read-timeout-nanoseconds POSITIVE_COUNT."
            )
        }
        let root = URL(fileURLWithPath: arguments[3], isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let data = try await readActualCellRequest(arguments[1], root: root, maximum: maximum, duration: duration)
        let request = try JSONDecoder().decode(LogicEquivalenceRequest.self, from: data)
        let checker: any LogicEquivalenceExecuting = NativeLogicEquivalenceEngine(
            artifactStore: FileSystemLogicArtifactStore(rootDirectory: root))
        let result = try await checker.execute(request)
        print(String(decoding: try encode(result), as: UTF8.self))
    }

    private static func readActualCellRequest(_ path: String, root: URL, maximum: UInt64, duration: UInt64) async throws -> Data {
        guard !path.hasPrefix("/") else { throw RTLVerificationExecutionError.invalidRequest("Actual-cell request must be root-relative.") }
        let relative = try ArtifactRelativePath(segments: path.split(separator: "/").map(String.init))
        let doubled = maximum.multipliedReportingOverflow(by: 2)
        let work = doubled.partialValue.addingReportingOverflow(UInt64(relative.segments.count) + 4)
        guard !doubled.overflow, !work.overflow else {
            throw RTLVerificationExecutionError.invalidRequest("Actual-cell request byte budget cannot form a bounded discovery work budget.")
        }
        let rootID = try ArtifactRootID(rawValue: "rtl-actual-cell-request")
        let budget = try ArtifactAccessBudget(maximumPageByteCount: maximum,
            maximumTotalByteCount: maximum, maximumPageCount: maximum,
            maximumWorkUnitCount: work.partialValue, maximumDurationNanoseconds: duration)
        let capability = try ArtifactRootCapability(rootID: rootID, directoryURL: root, digester: SHA256ContentDigester())
        let data: Data
        do {
            let source = try await capability.discover(ArtifactSourceDiscoveryIntent(rootID: rootID,
                relativePath: relative, descriptor: ArtifactDescriptor(role: .input, kind: .evidence, format: .json), budget: budget))
            // JSONDecoder needs Data: one bounded materialization from retained
            // source pages; peak payload retention is at most twice the byte cap.
            var bytes = Data()
            bytes.reserveCapacity(Int(source.byteCount))
            source.withUnsafeBytePages { bytes.append(contentsOf: $0) }
            data = bytes
        } catch let primaryError {
            do { _ = try await capability.close().wait() }
            catch { throw RTLVerificationExecutionError.artifactReadFailed(path: path, reason: "discovery failed: \(primaryError); root close failed: \(error)") }
            throw primaryError
        }
        _ = try await capability.close().wait()
        return data
    }

    private static func run(
        arguments: [String]
    ) async throws -> RTLVerificationResult {
        let options = try Options(arguments: arguments)
        if options.help {
            return try RTLVerificationResult(
                schemaVersion: RTLVerificationRequest.currentSchemaVersion,
                runID: "help",
                status: .completed,
                diagnostics: [RTLDiagnostic(
                    severity: .info,
                    code: "RTL_CLI_HELP",
                message: "Use --analysis, --project-root, repeated --rtl/--reference, --top, --run-id, optional --constraint, paired --reset-intent/--power-intent, frontend options, structural proof view, waivers, assumptions and --record-input. For checked actual-cell replay use --actual-cell-request RELATIVE_JSON --artifact-root DIRECTORY --maximum-request-bytes POSITIVE_COUNT --request-read-timeout-nanoseconds POSITIVE_COUNT; the JSON is the current LogicEquivalenceRequest with explicit Runtime limits.",
                suggestedActions: ["run_rtl_verify"]
                )],
                provenance: try ExecutionProvenance(
                    producer: ProducerIdentity(
                        kind: .engine,
                        identifier: "rtl.cli",
                        version: RTLVerificationExecutionSupport.implementationVersion,
                        build: RTLVerificationExecutionSupport.implementationID
                    ),
                    invocation: ExecutionInvocation.inProcess(
                        entryPoint: "RTLVerificationCLI.run"
                    ),
                    startedAt: Date(),
                    completedAt: Date()
                ),
                payload: RTLVerificationPayload(findingCount: 0)
            )
        }

        let referenceBuilder = RTLArtifactReferenceBuilder()
        let inputPaths = try options.inputPaths(projectRoot: options.projectRoot)
        let rtlReferences = try inputPaths.enumerated().map { index, path in
            try referenceBuilder.reference(
                forProjectRelativePath: path,
                artifactID: index == 0 ? "rtl-input" : "rtl-input-\(index)",
                kind: .rtl,
                format: format(for: path),
                inProjectAt: options.projectRoot
            )
        }
        guard let rtlReference = rtlReferences.first else {
            throw RTLVerificationExecutionError.invalidRequest("At least one --rtl input is required.")
        }
        let design = LogicDesignReference(
            artifact: rtlReference.reference,
            topDesignName: options.topModule,
            designDigest: rtlReference.reference.digest.hexadecimalValue
        )
        let referenceReferences = try options.referencePaths.enumerated().map { index, referencePath in
            try referenceBuilder.reference(
                forProjectRelativePath: referencePath,
                artifactID: index == 0 ? "rtl-reference" : "rtl-reference-\(index)",
                kind: .rtl,
                format: format(for: referencePath),
                inProjectAt: options.projectRoot
            )
        }
        let referenceDesign: LogicDesignReference?
        if let reference = referenceReferences.first {
            referenceDesign = LogicDesignReference(
                artifact: reference.reference,
                topDesignName: options.topModule,
                designDigest: reference.reference.digest.hexadecimalValue
            )
        } else {
            referenceDesign = nil
        }
        let constraintBinding: RTLArtifactBinding?
        let constraintReference: RTLConstraintReference?
        if let constraintPath = options.constraintPath {
            let reference = try referenceBuilder.reference(
                forProjectRelativePath: constraintPath,
                artifactID: "rtl-constraints",
                kind: .constraint,
                format: .sdc,
                inProjectAt: options.projectRoot
            )
            constraintBinding = reference
            constraintReference = RTLConstraintReference(
                artifact: reference.reference,
                modeIDs: options.constraintModes
            )
        } else {
            constraintBinding = nil
            constraintReference = nil
        }
        let resetIntentBinding: RTLArtifactBinding?
        let powerIntentBinding: RTLArtifactBinding?
        let resetIntentReference: RTLResetIntentReference?
        let powerIntentReference: PowerIntentReference?
        if let resetIntentPath = options.resetIntentPath,
           let powerIntentPath = options.powerIntentPath {
            let resetArtifact = try referenceBuilder.reference(
                forProjectRelativePath: resetIntentPath,
                artifactID: "rtl-reset-intent",
                kind: .constraint,
                format: .json,
                inProjectAt: options.projectRoot
            )
            let powerArtifact = try referenceBuilder.reference(
                forProjectRelativePath: powerIntentPath,
                artifactID: "rtl-power-intent",
                kind: .powerIntent,
                format: .json,
                inProjectAt: options.projectRoot
            )
            resetIntentBinding = resetArtifact
            powerIntentBinding = powerArtifact
            resetIntentReference = RTLResetIntentReference(artifact: resetArtifact.reference)
            powerIntentReference = PowerIntentReference(
                artifact: powerArtifact.reference,
                designDigest: design.designDigest
            )
        } else if options.resetIntentPath != nil || options.powerIntentPath != nil {
            throw RTLVerificationExecutionError.invalidRequest(
                "--reset-intent and --power-intent must be supplied together."
            )
        } else {
            resetIntentBinding = nil
            powerIntentBinding = nil
            resetIntentReference = nil
            powerIntentReference = nil
        }
        let waivers = try options.waiversPath.map {
            try referenceBuilder.readJSON([RTLVerificationWaiver].self, named: $0, forProjectAt: options.projectRoot)
        } ?? []
        let assumptions = try options.assumptionsPath.map {
            try referenceBuilder.readJSON([RTLVerificationAssumption].self, named: $0, forProjectAt: options.projectRoot)
        } ?? []
        let evidenceInput = try options.evidenceInputPath.map {
            try referenceBuilder.readJSON(
                RTLVerificationEvidenceInput.self,
                named: $0,
                forProjectAt: options.projectRoot
            )
        }
        let optionalBindings = [constraintBinding, resetIntentBinding, powerIntentBinding]
            .compactMap { $0 }
        let inputBindings = rtlReferences + optionalBindings
        let request = RTLVerificationRequest(
            runID: options.runID,
            inputBindings: inputBindings,
            design: design,
            referenceDesign: referenceDesign,
            referenceInputBindings: referenceReferences,
            constraints: constraintReference,
            resetIntent: resetIntentReference,
            powerIntent: powerIntentReference,
            analysis: options.analysis,
            policy: RTLVerificationPolicy(
                requiredProof: options.requiredProof,
                maximumUnsupportedConstructs: options.maximumUnsupportedConstructs,
                allowWarnings: options.allowWarnings
            ),
            waivers: waivers,
            frontend: RTLVerificationFrontendOptions(
                language: options.language,
                preprocessorDefines: options.preprocessorDefines,
                includeDirectories: options.includeDirectories
            ),
            proofView: options.proofView,
            assumptions: assumptions,
            evidenceInput: evidenceInput
        )
        let environment = RTLVerificationEnvironment(
            reader: try FileSystemRTLArtifactReader(projectRoot: options.projectRoot),
            writer: try FileSystemRTLArtifactStore(
                artifactRoot: options.projectRoot,
                namespace: RTLArtifactNamespace(validating: "artifacts/rtl-verification")
            )
        )
        return try await RTLVerificationEngine(environment: environment).execute(request)
    }

    private static func format(for path: String) -> ArtifactFormat {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "sv", "svh": return .systemVerilog
        case "v", "vh": return .verilog
        case "json": return .json
        case "sdc": return .sdc
        default: return .text
        }
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    private struct Options {
        var analysis: RTLVerificationAnalysis = .lint
        var projectRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        var rtlPaths: [String] = []
        var referencePaths: [String] = []
        var constraintPath: String?
        var constraintModes: [String] = []
        var resetIntentPath: String?
        var powerIntentPath: String?
        var waiversPath: String?
        var assumptionsPath: String?
        var evidenceInputPath: String?
        var preprocessorDefines: [String: String] = [:]
        var includeDirectories: [String] = []
        var language = "systemVerilog"
        var proofView: RTLVerificationProofView = .rtlToRtlStructural
        var maximumUnsupportedConstructs = 0
        var allowWarnings = true
        var requiredProof = true
        var topModule = ""
        var runID = "rtl-run"
        var help = false

        init(arguments: [String]) throws {
            var index = 0
            while index < arguments.count {
                let argument = arguments[index]
                switch argument {
                case "--help", "-h":
                    help = true
                case "--analysis":
                    analysis = try parseAnalysis(next(arguments, index: &index))
                case "--project-root":
                    projectRoot = URL(fileURLWithPath: try next(arguments, index: &index), isDirectory: true)
                case "--rtl":
                    rtlPaths.append(try next(arguments, index: &index))
                case "--reference":
                    referencePaths.append(try next(arguments, index: &index))
                case "--constraint":
                    constraintPath = try next(arguments, index: &index)
                case "--constraint-mode":
                    constraintModes.append(try next(arguments, index: &index))
                case "--reset-intent":
                    resetIntentPath = try next(arguments, index: &index)
                case "--power-intent":
                    powerIntentPath = try next(arguments, index: &index)
                case "--waivers":
                    waiversPath = try next(arguments, index: &index)
                case "--assumptions":
                    assumptionsPath = try next(arguments, index: &index)
                case "--record-input":
                    evidenceInputPath = try next(arguments, index: &index)
                case "--define":
                    let definition = try parseDefinition(next(arguments, index: &index))
                    preprocessorDefines[definition.name] = definition.value
                case "--include-dir":
                    includeDirectories.append(try next(arguments, index: &index))
                case "--language":
                    language = try next(arguments, index: &index)
                case "--proof-view":
                    proofView = try parseProofView(next(arguments, index: &index))
                case "--max-unsupported":
                    maximumUnsupportedConstructs = try parseNonNegativeInt(next(arguments, index: &index))
                case "--deny-warnings":
                    allowWarnings = false
                case "--no-required-proof":
                    requiredProof = false
                case "--top":
                    topModule = try next(arguments, index: &index)
                case "--run-id":
                    runID = try next(arguments, index: &index)
                default:
                    throw RTLVerificationExecutionError.invalidRequest("Unknown CLI option \(argument).")
                }
                index += 1
            }
            if !help {
                guard !rtlPaths.isEmpty else { throw RTLVerificationExecutionError.invalidRequest("--rtl is required.") }
                guard !topModule.isEmpty else { throw RTLVerificationExecutionError.invalidRequest("--top is required.") }
            }
        }

        private func next(_ arguments: [String], index: inout Int) throws -> String {
            index += 1
            guard index < arguments.count else {
                throw RTLVerificationExecutionError.invalidRequest("Missing value for CLI option.")
            }
            return arguments[index]
        }

        private func parseAnalysis(_ value: String) throws -> RTLVerificationAnalysis {
            guard let analysis = RTLVerificationAnalysis(rawValue: value) else {
                throw RTLVerificationExecutionError.invalidRequest("Unsupported analysis \(value).")
            }
            return analysis
        }

        private func parseProofView(_ value: String) throws -> RTLVerificationProofView {
            guard let proofView = RTLVerificationProofView(rawValue: value) else {
                throw RTLVerificationExecutionError.invalidRequest("Unsupported proof view \(value).")
            }
            return proofView
        }

        private func parseNonNegativeInt(_ value: String) throws -> Int {
            guard let number = Int(value), number >= 0 else {
                throw RTLVerificationExecutionError.invalidRequest("Expected a non-negative integer, got \(value).")
            }
            return number
        }

        private func parseDefinition(_ value: String) throws -> (name: String, value: String) {
            let pieces = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let rawName = pieces.first, !rawName.isEmpty else {
                throw RTLVerificationExecutionError.invalidRequest("--define requires NAME or NAME=VALUE.")
            }
            let name = String(rawName)
            let macroValue = pieces.count == 2 ? String(pieces[1]) : "1"
            return (name: name, value: macroValue)
        }

        func inputPaths(projectRoot: URL) throws -> [String] {
            var paths = rtlPaths
            let rootPath = projectRoot.standardizedFileURL.path(percentEncoded: false)
            for directory in includeDirectories {
                let directoryURL = projectRoot.appending(path: directory).standardizedFileURL
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(
                    atPath: directoryURL.path(percentEncoded: false),
                    isDirectory: &isDirectory
                ), isDirectory.boolValue else {
                    throw RTLVerificationExecutionError.invalidRequest(
                        "Include directory does not exist: \(directory)."
                    )
                }
                guard let enumerator = FileManager.default.enumerator(
                    at: directoryURL,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) else {
                    throw RTLVerificationExecutionError.invalidRequest(
                        "Include directory cannot be enumerated: \(directory)."
                    )
                }
                for case let fileURL as URL in enumerator {
                    let extensionName = fileURL.pathExtension.lowercased()
                    guard extensionName == "svh" || extensionName == "vh" else { continue }
                    let filePath = fileURL.standardizedFileURL.path(percentEncoded: false)
                    guard filePath.hasPrefix(rootPath + "/") else {
                        throw RTLVerificationExecutionError.invalidRequest(
                            "Include file escapes the project root: \(filePath)."
                        )
                    }
                    let relativePath = String(filePath.dropFirst(rootPath.count + 1))
                    if !paths.contains(relativePath) {
                        paths.append(relativePath)
                    }
                }
            }
            return paths
        }
    }
}
