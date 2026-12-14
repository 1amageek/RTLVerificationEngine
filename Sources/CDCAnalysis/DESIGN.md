# CDCAnalysis

## Purpose and Scope
Parent: [Package](../../DESIGN.md). No children. Own supported clock-domain
crossing analysis and structural synchronizer recognition.

## Responsibilities and Boundaries
Recognize clocked storage from canonical IR. Clock names alone, assignment order,
or a later use of a target do not establish a two-stage synchronizer. No analog
metastability guarantee, timing waiver or release authority is inferred.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Native CDC | Composition | Findings preserve unsafe crossings |
| [Core](../RTLVerificationCore/DESIGN.md) | depends on | Frontend, constraints, findings | Audit and publication | SDC exceptions are not safety waivers |

## Architecture
```text
canonical processes -> unique storage owners + clock edges + branch paths
  -> asynchronous crossing -> actual two-stage candidate -> findings/report
```

## Contracts and Invariants
Recognized stages are distinct targets with unique procedural owners, nonblocking
writes, a direct first-stage input and direct second-stage read, and the same known
clock edge. All stage writes preserve nonblocking storage. Within one process,
mutually exclusive branch paths cannot form a pipeline; flattening does not prove
coexistence. Separate same-edge processes remain supported. Opposite edges and
ambiguous source driver domains cannot silently become same-domain safe crossings.

## Failure, Concurrency, and Constraints
Analysis state is invocation-local. Core owns input validation, cancellation,
immutable artifact lifecycle and typed failures. Structural safety does not certify
physical settling or process qualification.

## Verification and Change Impact
TruthfulVerificationTests executes blocking, exclusive-branch, opposite-edge and
real same-edge/reset pipeline fixtures through the public Native API. Actual CLI
checks preserve refusals and recognized valid profiles.

All stage, domain, crossing and reconvergence passes consume Core's clocked
process classification. The same storage rules apply to edge-triggered plain
always and always_ff. No level-only event establishes a storage stage.
