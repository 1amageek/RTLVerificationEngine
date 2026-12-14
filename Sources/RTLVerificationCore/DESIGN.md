# RTLVerificationCore

## Purpose and Scope
Shared verification values, protocols, source loading and audit contracts. Parent:
[RTLVerificationEngine](../../DESIGN.md). Child: [ConstraintContext](ConstraintContext/DESIGN.md).

## Responsibilities and Boundaries
Own shared verification records and source/admission interfaces. Analysis belongs
to lint/CDC/RDC/formal modules. Timing semantics belong to TimingCore/STAEngine.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Verification ownership | Shared product | No release authority |
| [ConstraintContext](ConstraintContext/DESIGN.md) | child | Typed audit projection | Constraint records | No implicit waivers |

## Architecture
```text
source/constraint readers -> shared records -> domain analysis -> raw evidence
```

## Contracts and Invariants
Shared records preserve source identity and diagnostics. Audit facts do not grant
formal proof or safety authority. Domain analyzers own their completion judgments.

Formal reports carry an optional typed `proofEvidenceKind`: structural comparison,
bounded trace, combinational certificate or inductive certificate. Missing legacy
kind never grants new authority. Native structural success is
`structurallyEquivalent`, retains its report as comparison evidence, and does not
populate functional `proofArtifactIDs`. Required-proof policy accepts that status
only with structural kind and structural view; bounded evidence cannot satisfy
unbounded functional proof. A field in a decoded result is still a raw observation,
not a checked Logic proof owner.

`RTLVerificationProofView` admits only `rtlToRtlStructural`, `rtlToSynthesized` and
`synthesizedToDFT`. The retired mapped metadata selector is absent from raw-value
and Codable admission; old requests fail decoding rather than changing proof
meaning. Structural success requires the sole Native structural view.

## Verification and Change Impact
ContractTests owns shared request/record/source behavior; actual-cell proof tests
own consumption of LogicEngine checked receipts. Changes must preserve both.

## Edge-triggered generic processes

The public parser retains plain always as generic and records each event edge.
Preserve the process for structural comparison. A package-scoped analysis
predicate admits sequential processes and generic processes carrying edges.
Resolve a generic clock only from an unambiguous event list, independent of
event order. CDC and RDC report unresolved clock coverage for ambiguous inputs.
The classification is read-only and linear in the sensitivity list.
