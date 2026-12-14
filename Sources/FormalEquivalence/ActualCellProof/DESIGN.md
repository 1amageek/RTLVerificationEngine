# ActualCellProof

## Purpose and Scope
Parent: [FormalEquivalence](../DESIGN.md). No children. Export existing checked
actual-cell contracts to verification consumers without another facade.

## Responsibilities and Boundaries
Expose LogicEngineRuntime directly. The lower owner performs source regeneration,
real pin/function interpretation, independent RUP checking and persisted binding.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [FormalEquivalence](../DESIGN.md) | parent | Proof scope | Composition | Structural remains separate |
| [Runtime](../../../../LogicEngine/Sources/LogicEngineRuntime/DESIGN.md) | depends on | LogicEquivalenceExecuting / LogicSynthesisArtifactLoading | Exact functional authority | Decoded result alone grants no checked owner |

## Architecture
```text
verification consumer -> existing Runtime request/Engine/loader -> checked proof
```

## Contracts and Invariants
Only current schema-4 / algorithm-v7 / producer-1.5.0 actual-cell receipts are
admissible through schema-v3 equivalence requests. Legacy mapped labels and
structural equality cannot be upgraded. Functional proof does not grant release.

## Verification and Change Impact
ActualCellProofTests exercises success and corrupt persisted proof failure through
this module's exports. Lower algorithms retain their independent test owners.
The Native API and direct CLI additionally retain physical tie-cell realization,
inductive proof kind and explicit startup refusal. Raw observation flags remain
separate from the loaded checked owner and never grant qualification.
