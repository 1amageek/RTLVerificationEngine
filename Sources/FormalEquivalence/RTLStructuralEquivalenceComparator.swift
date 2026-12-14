import LogicIR
import RTLVerificationCore

struct RTLStructuralEquivalenceComparator: Sendable {
    struct Comparison: Sendable, Hashable {
        var mismatches: [String]
        var affectedEntities: [String]
        var differences: [RTLFormalCounterexampleDifference]
    }

    func compare(_ implementation: RTLDesign, _ reference: RTLDesign) -> Comparison {
        var mismatches: [String] = []
        var entities: [String] = []
        var differences: [RTLFormalCounterexampleDifference] = []
        if implementation.topModuleName != reference.topModuleName {
            let message = "Top module differs: \(implementation.topModuleName) != \(reference.topModuleName)"
            mismatches.append(message)
            entities.append(implementation.topModuleName)
            differences.append(RTLFormalCounterexampleDifference(
                kind: .topModule,
                entity: implementation.topModuleName,
                implementationValue: implementation.topModuleName,
                referenceValue: reference.topModuleName,
                message: message
            ))
        }
        let implementationModules = Dictionary(uniqueKeysWithValues: implementation.modules.map { ($0.name, canonicalModule($0)) })
        let referenceModules = Dictionary(uniqueKeysWithValues: reference.modules.map { ($0.name, canonicalModule($0)) })
        for name in Set(implementationModules.keys).union(referenceModules.keys).sorted() {
            let lhs = implementationModules[name]
            let rhs = referenceModules[name]
            guard let lhs, let rhs else {
                let message = "Module presence differs: \(name)"
                mismatches.append(message)
                entities.append(name)
                differences.append(RTLFormalCounterexampleDifference(
                    kind: .modulePresence,
                    entity: name,
                    implementationValue: lhs,
                    referenceValue: rhs,
                    message: message
                ))
                continue
            }
            if lhs != rhs {
                let message = "Canonical module differs: \(name)"
                mismatches.append(message)
                entities.append(name)
                differences.append(RTLFormalCounterexampleDifference(
                    kind: .moduleStructure,
                    entity: name,
                    implementationValue: lhs,
                    referenceValue: rhs,
                    message: message
                ))
            }
        }
        return Comparison(
            mismatches: mismatches,
            affectedEntities: entities,
            differences: differences
        )
    }

    private func canonicalModule(_ module: RTLModule) -> String {
        let ports = module.ports.map {
            "port:\($0.name):\($0.direction.rawValue):\($0.dataType.rawValue):\($0.range?.msb ?? 0):\($0.range?.lsb ?? 0)"
        }.sorted().joined(separator: "|")
        let signals = module.signals.map {
            "signal:\($0.name):\($0.dataType.rawValue):\($0.storage.rawValue):\($0.range?.msb ?? 0):\($0.range?.lsb ?? 0)"
        }.sorted().joined(separator: "|")
        let assignments = module.assignments.map { assignment in
            "\(expressionText(assignment.target))=\(expressionText(assignment.value)):\(assignment.nonBlocking)"
        }.sorted().joined(separator: "|")
        let processes = module.processes.map { process in
            let events = process.events.map { "\($0.signal):\($0.edge?.rawValue ?? "none")" }.sorted().joined(separator: ",")
            return "process:\(process.kind.rawValue):\(process.clockEdge?.rawValue ?? "none"):\(process.sensitivity.sorted().joined(separator: ",")):\(events):\(statementsText(process.statements))"
        }.sorted().joined(separator: "|")
        let instances = module.instances.map { instance in
            "instance:\(instance.moduleName):\(instance.instanceName):\(instance.connections.map { "\($0.portName)=\(expressionText($0.expression))" }.sorted().joined(separator: ","))"
        }.sorted().joined(separator: "|")
        return "\(module.name);\(ports);\(signals);\(assignments);\(processes);\(instances)"
    }

    private func statementsText(_ statements: [RTLStatement]) -> String {
        statements.map { statement in
            switch statement {
            case .assignment(let assignment):
                return "assign(\(expressionText(assignment.target)),\(expressionText(assignment.value)),\(assignment.nonBlocking))"
            case .block(let children):
                return "block(\(statementsText(children)))"
            case .conditional(let condition, let ifTrue, let ifFalse):
                return "if(\(expressionText(condition)),\(statementsText(ifTrue)),\(statementsText(ifFalse)))"
            case .typedCaseStatement(let kind, let expression, let items, let defaults):
                let branches = items.map { "item(\($0.matches.map(expressionText).joined(separator: ",")),\(statementsText($0.statements)))" }.joined(separator: ";")
                return "case(\(kind.rawValue),\(expressionText(expression)),\(branches),default(\(statementsText(defaults))))"
            case .null:
                return "null"
            }
        }.joined(separator: ";")
    }

    private func expressionText(_ expression: RTLExpression) -> String {
        switch expression {
        case .identifier(let name): return name
        case .integer(let value, let width, let isSigned): return "integer:\(value):\(width ?? 0):\(isSigned)"
        case .string(let value): return "string:\(value)"
        case .unary(let op, let operand): return "(\(op)\(expressionText(operand)))"
        case .binary(let op, let left, let right): return "(\(expressionText(left))\(op)\(expressionText(right)))"
        case .ternary(let condition, let ifTrue, let ifFalse): return "(\(expressionText(condition))?\(expressionText(ifTrue)):\(expressionText(ifFalse)))"
        case .concatenate(let values): return "{\(values.map(expressionText).joined(separator: ","))}"
        case .index(let value, let index): return "\(expressionText(value))[\(expressionText(index))]"
        case .partSelect(let value, let msb, let lsb): return "\(expressionText(value))[\(expressionText(msb)): \(expressionText(lsb))]"
        }
    }
}
