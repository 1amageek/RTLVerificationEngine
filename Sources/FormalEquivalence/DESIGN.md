# FormalEquivalence

## Purpose and Scope
Parent: [Package](../../DESIGN.md). Child: [ActualCellProof](ActualCellProof/DESIGN.md).
Retained structural comparisons and exact functional proof consumption.

## Responsibilities and Boundaries
Consume Runtime proof authority directly. Retained structural backends own only
canonical draft comparisons. No mapper, SAT, certificate checker or generic wrapper.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Verification scope | Domain host | No qualification |
| [ActualCellProof](ActualCellProof/DESIGN.md) | child | Existing Runtime exports | Functional entry point | Current receipt only |

## Architecture
```text
RTLVerificationRequest structural view -> draft comparator -> structural report
LogicEquivalenceRequest v3 -> Runtime Engine -> source/cell/RUP checked observation
```

## Contracts and Invariants
Structural evidence does not become actual-cell equivalence. Runtime owns checked
proof construction, exact source/library/pin/state binding and typed refusal.

Structural RTL comparison preserves continuous/procedural ownership, clock events,
process kind, statement order and branch/case structure. A structural mismatch
persists a structural difference artifact, not a functional waveform witness.
Structural success uses `structurallyEquivalent` and `structuralComparison`; it
does not emit generic functional proved findings or functional proof artifact IDs.
`rtlToRtlStructural` is the only Native structural selector. The deprecated mapped
execution selector, checker and document comparator are retired. Callers compare
canonical RTL snapshots or source sets with separate implementation/reference
bindings. Historical `mappedExecutionGraph` difference values remain decodable as
report DTOs and provide no execution path. Solver views remain external contracts.

The direct CLI actual-cell request uses the same exported `LogicEquivalenceRequest`
and `NativeLogicEquivalenceEngine` as API consumers. Current receipt schema4,
algorithm7 and producer1.5.0 are lower-owner contracts. The checker independently
reloads sources/library/netlist/certificate; old receipts require resynthesis.
Bounded traces, canonical comparisons and decoded equivalent flags cannot replace
that reload. Standard-netlist and physicalCells/TIE realization/startup policy are
preserved exactly by the lower request/receipt; this module adds no policy fallback.

## Verification and Change Impact
ContractTests verifies matching canonical RTL snapshots, AND-to-OR structural
difference, exact input lineage and retired selector decoding refusal. The CLI
rejects the retired selector through its typed invalid-request path.
ActualCellProofTests uses exported APIs for source synthesis, save, functional
reload and corrupt proof rejection. Existing tests retain structural comparisons.
TruthfulVerificationTests identifies edge/branch/order structural mismatches. The
actual CLI executes valid current combinational and inductive receipts and refuses
old schemas and corrupted proof bindings. Lower checked-owner construction remains
owned by LogicProof and Runtime.
