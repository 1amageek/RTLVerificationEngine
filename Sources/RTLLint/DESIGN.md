# RTLLint

## Purpose and Scope
Parent: [Package](../../DESIGN.md). No children. Own static lint on the supported
canonical RTL subset, including process drivers and combinational feedback.

## Responsibilities and Boundaries
Use frontend IR and public LogicDesign validation. No source mutation, simulation,
metastability analysis, proof authority, waiver disposition or release decision.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Native verification | Composition | Scope-limited findings |
| [Core](../RTLVerificationCore/DESIGN.md) | depends on | Loader, findings, finalization | Artifact/report lifecycle | Unsupported semantics remain explicit |

## Architecture
```text
digest-bound source -> canonical frontend -> native lint -> immutable report
```

## Contracts and Invariants
One procedural process owns one driver per target regardless of branch or repeated
writes. Each continuous assignment is a separate driver; independent processes
remain separate. Combinational feedback includes continuous and combinational
processes. Procedural blocking order substitutes dependencies through prior writes;
branch merges retain control/old-value dependencies. Deferred writes do not replace
same-invocation reads. Sequential processes do not add combinational feedback edges.

## Failure, Concurrency, and Constraints
No shared mutable state. Input loading and immutable publication retain Core typed
failures and cancellation behavior. Native coverage remains frontend-scoped.

## Verification and Change Impact
TruthfulVerificationTests owns repeated/branch driver acceptance, independent driver
refusal, real feedback detection and ordered temporary acceptance. Changes require
native API and actual CLI findings/status checks, not just IR shape tests.
