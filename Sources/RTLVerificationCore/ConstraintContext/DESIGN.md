# ConstraintContext

## Purpose and Scope
Own RTL audit projection of parsed timing constraints. Parent: [RTLVerificationCore](../DESIGN.md).
No children. STA interpretation remains owned by TimingCore/STAEngine.

## Responsibilities and Boundaries
Retain typed exception facts for audit and source identity. Legacy string fields
are display/compatibility projections only; they never establish path semantics,
functional equivalence, or reset/clock-safety waivers.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [RTLVerificationCore](../DESIGN.md) | parent | Shared audit DTO | CDC/RDC consumption | No safety waiver |
| [PathConstraints](../../../../TimingEngine/Sources/TimingCore/PathConstraints/DESIGN.md) | depends on | Typed SDC facts | Preserve object/scope/order | Do not reconstruct from flattened labels |

## Architecture
```text
parsed SDC -> complete typed exception facts + legacy display names
 -> RTL audit context -> CDC/RDC diagnostics, never waiver admission
```

## Contracts and Invariants
combine retains original typed selector kinds, ordered through groups, check scope
and clock reference. The optional fact field decodes absent in old audit DTOs;
legacy labels are not upgraded to new STA proof. Signal references use exact
port/net/name selectors; clock/instance namespaces cannot become reset signals.
This audit query does not evaluate timing routes or resolve physical pins to RTL.

## State, Ownership, and Lifecycle
All state is invocation-local Sendable value storage. No shared mutable state.

## Verification and Change Impact
ContractTests checks typed audit JSON round-trip and namespace separation; CDC/RDC
regressions verify that exceptions never waive safety. ActualCellProofTests checks
independent functional receipt consumption. Timing fact changes require these consumers.
