import Foundation
import LogicIR
import LogicDesignSerialization
import RTLVerificationCore

public struct NativeCDCAnalyzer: CDCAnalyzing {
    public var environment: RTLVerificationEnvironment

    public init(environment: RTLVerificationEnvironment) {
        self.environment = environment
    }

    public init(
        reader: any RTLArtifactReading,
        writer: any RTLArtifactWriting = InMemoryRTLArtifactStore(),
        parser: any RTLVerificationDesignParsing = SystemVerilogRTLParser()
    ) {
        self.environment = RTLVerificationEnvironment(reader: reader, writer: writer, parser: parser)
    }

    public func execute(
        _ request: RTLVerificationRequest
    ) async throws -> RTLVerificationResult {
        let startedAt = Date()
        guard request.analysis == .cdc else {
            return try await RTLVerificationExecutionSupport.blockedResult(
                request: request,
                environment: environment,
                startedAt: startedAt,
                error: .invalidRequest("CDC analysis requires analysis=cdc.")
            )
        }
        do {
            let parsed = try await RTLVerificationDesignLoader(reader: environment.reader, parser: environment.parser).load(request)
            let constraintContext: RTLVerificationConstraintContext
            if let constraints = request.constraints {
                constraintContext = try await RTLVerificationConstraintLoader(reader: environment.reader).load(
                    constraints,
                    request: request
                )
            } else {
                constraintContext = RTLVerificationConstraintContext()
            }
            let analysis = analyze(parsed.design, constraintContext: constraintContext)
            let clockDomains = Array(Set(analysis.clockDomains + constraintContext.clockNames)).sorted()
            let coverage = RTLVerificationCoverage(
                totalConstructs: parsed.constructCount,
                analyzedConstructs: parsed.analyzedConstructCount,
                unsupportedConstructs: parsed.unsupportedConstructs,
                clockDomains: clockDomains,
                resetDomains: [],
                proofScope: "clock-domain-crossing",
                limitations: parsed.unsupportedConstructs.map { "Unsupported construct: \($0)" }
                    + (constraintContext.exceptionCount > 0
                        ? ["SDC path exceptions are recorded for audit; native CDC does not treat them as safety waivers."]
                        : []),
                sourceArtifacts: parsed.sourceArtifacts + (constraintContext.sourceArtifact.map { [$0] } ?? []),
                constraintModes: constraintContext.modeIDs,
                constrainedClockDomains: constraintContext.clockNames,
                constraintExceptionCount: constraintContext.exceptionCount,
                constraintExceptionKinds: constraintContext.exceptionKinds,
                asynchronousClockGroups: constraintContext.asynchronousClockGroups
            )
            let requestedStatus: RTLExecutionStatus = analysis.hasUnresolvedClock ? .blocked : .completed
            let diagnostics = analysis.hasUnresolvedClock ? [RTLDiagnostic(
                severity: .error,
                code: "CDC_CLOCK_DOMAIN_UNRESOLVED",
                message: "At least one sequential process has no resolvable clock domain.",
                suggestedActions: ["declare_clock_event", "add_clock_constraint"]
            )] : []
            return try await RTLVerificationExecutionSupport.finalize(
                request: request,
                environment: environment,
                startedAt: startedAt,
                requestedStatus: requestedStatus,
                diagnostics: diagnostics,
                analysisResult: RTLVerificationAnalysisResult(findings: analysis.findings, coverage: coverage)
            )
        } catch let error as RTLVerificationExecutionError {
            return try await RTLVerificationExecutionSupport.blockedResult(
                request: request,
                environment: environment,
                startedAt: startedAt,
                error: error
            )
        }
    }

    private struct Analysis {
        var findings: [RTLVerificationFinding]
        var clockDomains: [String]
        var hasUnresolvedClock: Bool
    }

    private func analyze(
        _ design: RTLDesign,
        constraintContext: RTLVerificationConstraintContext
    ) -> Analysis {
        var findings: [RTLVerificationFinding] = []
        var clockDomains: Set<String> = []
        var unresolvedClock = false

        for module in design.modules {
            let signalDomains = signalDomains(in: module)
            let candidates = stageAssignments(in: module)
            let owners = driverOwners(in: module)
            for (processIndex, process) in module.processes.enumerated() {
                guard RTLVerificationAnalysisHelpers.isClocked(process) else { continue }
                guard let clock = RTLVerificationAnalysisHelpers.clockName(for: process) else {
                    unresolvedClock = true
                    continue
                }
                let domain = clockDomain(for: process)
                clockDomains.insert(clock)
                if !constraintContext.clockNames.isEmpty,
                   !constraintContext.containsClock(clock) {
                    findings.append(RTLVerificationFinding(
                        severity: .error,
                        code: "CDC_CLOCK_UNCONSTRAINED",
                        message: "The inferred clock is not declared in the supplied timing constraints.",
                        entity: "\(module.name).\(clock)",
                        suggestedActions: ["declare_clock_in_sdc", "verify_clock_source"]
                    ))
                }
                for stage in candidates where stage.processIndex == processIndex {
                    let assignment = stage.assignment
                    guard let target = RTLVerificationAnalysisHelpers.expressionBaseName(assignment.target) else { continue }
                    let sourceNames = RTLVerificationAnalysisHelpers.expressionNames(assignment.value)
                    for source in sourceNames {
                        guard source != clock, source != "" else { continue }
                        if let sourceDomains = signalDomains[source], sourceDomains.count == 1,
                           sourceDomains.first == domain, owners[source]?.count == 1 {
                            continue
                        }
                        let isExternal = signalDomains[source] == nil
                        let hasSecondStage = recognizesPipeline(stage, candidates: candidates, owners: owners)
                        if hasSecondStage {
                            findings.append(RTLVerificationFinding(
                                severity: .info,
                                code: "CDC_SYNCHRONIZER_RECOGNIZED",
                                message: "A two-stage destination-domain synchronizer pattern was recognized.",
                                entity: "\(module.name).\(target)",
                                suggestedActions: ["retain_synchronizer_structure"]
                            ))
                        } else {
                            findings.append(RTLVerificationFinding(
                                severity: .error,
                                code: isExternal ? "CDC_ASYNCHRONOUS_INPUT" : "CDC_UNSAFE_CROSSING",
                                message: isExternal ? "An asynchronous signal enters a clock domain without a recognized synchronizer." : "A signal crosses clock domains without a recognized synchronizer.",
                                entity: "\(module.name).\(target)",
                                location: RTLVerificationExecutionSupport.sourceLocation(assignment.source),
                                suggestedActions: ["add_two_stage_synchronizer", "declare_clock_domain"]
                            ))
                        }
                    }
                }
            }

            for process in module.processes where RTLVerificationAnalysisHelpers.isClocked(process) {
                guard let destinationClock = RTLVerificationAnalysisHelpers.clockName(for: process) else { continue }
                let assignments = RTLVerificationAnalysisHelpers.assignments(in: process.statements)
                let externalSources = assignments.flatMap { RTLVerificationAnalysisHelpers.expressionNames($0.value) }
                    .filter { signalDomains[$0] == nil && $0 != destinationClock }
                if Set(externalSources).count > 1 {
                    findings.append(RTLVerificationFinding(
                        severity: .error,
                        code: "CDC_RECONVERGENCE",
                        message: "Multiple asynchronous sources reconverge in one destination clock domain.",
                        entity: "\(module.name).\(destinationClock)",
                        suggestedActions: ["synchronize_sources_independently", "avoid_reconvergence"]
                    ))
                }
            }
        }

        return Analysis(findings: findings, clockDomains: Array(clockDomains), hasUnresolvedClock: unresolvedClock)
    }

    private struct ClockDomain: Hashable {
        let clock: String
        let edge: RTLClockEdge?
    }

    private struct StageAssignment {
        let assignment: RTLAssignment
        let processIndex: Int
        let domain: ClockDomain
        let branches: [Int: Int]
    }

    private func clockDomain(for process: RTLProcess) -> ClockDomain? {
        guard let clock = RTLVerificationAnalysisHelpers.clockName(for: process) else { return nil }
        return ClockDomain(clock: clock, edge: process.events.first { $0.signal == clock }?.edge ?? process.clockEdge)
    }

    private func stageAssignments(in module: RTLModule) -> [StageAssignment] {
        var result: [StageAssignment] = []
        for (index, process) in module.processes.enumerated() where RTLVerificationAnalysisHelpers.isClocked(process) {
            guard let domain = clockDomain(for: process) else { continue }
            var nextBranch = 0
            collectStages(process.statements, processIndex: index, domain: domain, branches: [:], nextBranch: &nextBranch, into: &result)
        }
        return result
    }

    private func collectStages(_ statements: [RTLStatement], processIndex: Int, domain: ClockDomain,
                               branches: [Int: Int], nextBranch: inout Int, into result: inout [StageAssignment]) {
        for statement in statements {
            switch statement {
            case .assignment(let assignment):
                result.append(StageAssignment(assignment: assignment, processIndex: processIndex, domain: domain, branches: branches))
            case .block(let children):
                collectStages(children, processIndex: processIndex, domain: domain, branches: branches, nextBranch: &nextBranch, into: &result)
            case .conditional(_, let ifTrue, let ifFalse):
                let branchID = nextBranch; nextBranch += 1
                for (choice, children) in [ifTrue, ifFalse].enumerated() {
                    var path = branches; path[branchID] = choice
                    collectStages(children, processIndex: processIndex, domain: domain, branches: path, nextBranch: &nextBranch, into: &result)
                }
            case .typedCaseStatement(_, _, let items, let defaults):
                let branchID = nextBranch; nextBranch += 1
                for (choice, children) in (items.map(\.statements) + [defaults]).enumerated() {
                    var path = branches; path[branchID] = choice
                    collectStages(children, processIndex: processIndex, domain: domain, branches: path, nextBranch: &nextBranch, into: &result)
                }
            case .null:
                break
            }
        }
    }

    private func driverOwners(in module: RTLModule) -> [String: Set<Int>] {
        var result: [String: Set<Int>] = [:]
        for (index, assignment) in module.assignments.enumerated() {
            if let target = RTLVerificationAnalysisHelpers.expressionBaseName(assignment.target) { result[target, default: []].insert(-index - 1) }
        }
        for (index, process) in module.processes.enumerated() {
            for assignment in RTLVerificationAnalysisHelpers.assignments(in: process.statements) {
                if let target = RTLVerificationAnalysisHelpers.expressionBaseName(assignment.target) { result[target, default: []].insert(index) }
            }
        }
        return result
    }

    private func recognizesPipeline(_ first: StageAssignment, candidates: [StageAssignment], owners: [String: Set<Int>]) -> Bool {
        guard first.domain.edge != nil, first.assignment.nonBlocking,
              case .identifier(let target) = first.assignment.target,
              case .identifier = first.assignment.value, owners[target]?.count == 1,
              candidates.filter({ RTLVerificationAnalysisHelpers.expressionBaseName($0.assignment.target) == target }).allSatisfy({ $0.assignment.nonBlocking }) else { return false }
        return candidates.contains { second in
            guard second.domain == first.domain, second.assignment.nonBlocking,
                  case .identifier(let destination) = second.assignment.target, destination != target,
                  case .identifier(let source) = second.assignment.value, source == target,
                  owners[destination]?.count == 1,
                  candidates.filter({ RTLVerificationAnalysisHelpers.expressionBaseName($0.assignment.target) == destination }).allSatisfy({ $0.assignment.nonBlocking }) else { return false }
            if first.processIndex == second.processIndex {
                for (branch, choice) in first.branches {
                    if let other = second.branches[branch], other != choice { return false }
                }
            }
            return true
        }
    }

    private func signalDomains(in module: RTLModule) -> [String: Set<ClockDomain>] {
        var result: [String: Set<ClockDomain>] = [:]
        for process in module.processes where RTLVerificationAnalysisHelpers.isClocked(process) {
            guard let domain = clockDomain(for: process) else { continue }
            for assignment in RTLVerificationAnalysisHelpers.assignments(in: process.statements) {
                if let target = RTLVerificationAnalysisHelpers.expressionBaseName(assignment.target) {
                    result[target, default: []].insert(domain)
                }
            }
        }
        return result
    }
}
