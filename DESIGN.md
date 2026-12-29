# RTLVerificationEngine Design

## Purpose

Static RTL quality, clock/reset-domain analysis and formal equivalence contracts.

## Responsibility boundary

This package owns the schemas and engine protocols listed in its public products. It must remain usable without UI state and without the Xcircuite runtime. [SPEC.md](SPEC.md) defines what the caller decides and what this package returns.

## Non-responsibilities

- Mutating RTL or mapped netlists
- Functional waveform simulation
- Scan insertion
- Proposing design changes, backends, retries or next steps

## Dependency direction

```text
standard artifacts / canonical references
                 ↓
RTLVerificationEngine protocols and result schemas
                 ↓
native or external-tool backends
                 ↓
Xcircuite stage integration
                 ↓
DesignFlowKernel and .xcircuite artifacts
```

Backends may depend on lower-level data packages. This package must never import `Xcircuite` or `circuit-studio`.

The package has two backend forms behind the same product protocols:

```mermaid
flowchart LR
  Protocol["RTLLintExecuting / CDCAnalyzing / RDCAnalyzing / FormalEquivalenceChecking"]
  Protocol --> Native["Native IR backend"]
  Protocol --> External["External JSON result executor"]
  Native --> Result["RTLVerificationResult"]
  External --> Result
  Result --> Gate["Flow stage gate"]
```

The native frontend is subset-scoped by design and consumes `SystemVerilogFrontend` through the verification contract. It records ordered implementation/reference source sets, include provenance, unsupported constructs, source artifact digests and preprocessing coverage, and blocks when the request policy does not allow them. The canonical subset includes parameters, case statements, hierarchy and generate blocks; complete IEEE preprocessing and elaboration remain outside the current boundary. The external executor accepts a result only when its descriptor declares the requested analysis/proof view and its injected ToolQualification decision is eligible.

## Trust model

Kernel availability, corpus validation, oracle correlation, process-scoped qualification and release approval are distinct states. The package reports capability and evidence; Xcircuite and ToolQualification apply flow policy.

## Artifact requirements

All outputs are immutable run artifacts with format, digest, producer metadata and the input design/PDK revision needed to reproduce the result.

`FileSystemRTLArtifactStore` receives an artifact root and
`RTLArtifactNamespace`. It validates every namespace, run, and artifact path
segments, rejects traversal and symbolic-link escapes, and creates each path
once using a completed temporary file and an atomic hard-link create. The root
is revalidated before and after directory creation so a late symbolic-link or
non-directory replacement is rejected. Repeating identical bytes is a typed duplicate error; different bytes at
the same path are a typed conflict. `InMemoryRTLArtifactStore` enforces the same
immutability contract. Neither implementation owns `.xcircuite`, project
manifests, run ledgers, approval, or resume state.

Every execution persists a JSON report. Formal mismatches additionally persist counterexample JSON through the injected artifact writer. The report includes the canonical input references, raw findings, domain waiver matches, proof view, assumptions, raw evidence assessment, and semantic/constraint coverage. It does not encode a release verdict or an applied waiver disposition.

## Exact Timing Dependency Adoption

[Package.swift](Package.swift) owns the exact dependency revisions shared with
Xcircuite. This closure adopts verified TimingEngine source contracts, including
[TimingCore strict source characterization](../TimingEngine/Sources/TimingCore/DESIGN.md),
and the verified standard-format dependency closure. It preserves this package's
domain source bytes; it does not claim dependency source or behavior is unchanged.
Manifest inspection checks every exact pin before the composing host resolves,
compiles and exercises the consumed products. Process qualification remains a
separate owner contract.

## Exact PDK Identity Dependency Adoption

[Package.swift](Package.swift) owns the exact revisions consumed by this package.
This adoption consumes the updated PDKCore product directly or transitively.
[Checked PDK identity values](../../Foundation/PDKKit/Sources/PDKCore/Identity/DESIGN.md)
and their immutable schema-2 representation remain owned by the lower contract.
Manifest discovery/exact loading remains owned by
[PDKDiscovery](../../Foundation/PDKKit/Sources/PDKDiscovery/ManifestLoading/DESIGN.md).
Transitive revisions must agree with the composing Xcircuite graph without overrides.
This dependency change preserves this package's domain implementation; lower
behavioral evidence and host identity/provenance tests establish the consumed
contract, not process qualification or unexecuted domain test coverage.

## Verification and Change Impact

The package manifest consumes the [CoreSpice host deployment contract](../CoreSpice/DESIGN.md#responsibilities-and-boundaries) through its exact dependency closure. Changes to that contract require resolution and affected host-product verification.

## Actual-Cell Proof Consumption

[FormalEquivalence](Sources/FormalEquivalence/DESIGN.md) reexports the existing
LogicEngineRuntime schema-v3 equivalence Engine and current schema-4,
algorithm-v7, producer-1.5.0 checked receipt loader.
Consumers execute that contract directly for actual-cell functional proof.
The RTLVerificationRequest `rtlToRtlStructural` view remains separate evidence
and cannot construct a CheckedLogicEquivalence or certify actual-cell behavior.
No new engine facade, solver or artifact codec is introduced by this package.

## Stage III Verification Semantics

The fixed correction owns process-driver identity, procedural combinational
dependencies, conservative clocked CDC storage, and truthful structural evidence.
The package composes [RTLLint](Sources/RTLLint/DESIGN.md),
[CDCAnalysis](Sources/CDCAnalysis/DESIGN.md), [RTLVerificationCore](Sources/RTLVerificationCore/DESIGN.md),
and [FormalEquivalence](Sources/FormalEquivalence/DESIGN.md). RDC behavior and
qualification are unchanged. Valid declared source subsets and structural views
remain available; correcting a false safety/proof judgment does not reduce them.

```text
source -> canonical frontend -> lint/CDC -> findings and immutable report
source/reference -> structural comparator -> structural comparison and differences
current LogicEquivalenceRequest -> exported Runtime checker -> checked replay observation
```

[RTLVerificationCLI](Sources/RTLVerificationCLI/DESIGN.md) owns bounded bootstrap
discovery and lower Runtime invocation. It never converts a structural report or
decoded claimed result into functional proof authority. API, actual CLI, failure
and counterexample evidence are scoped to the executed Native path.

## Final Foundation Floor Compatibility

[Package.swift](Package.swift) selects the final Foundation, LogicDesign, Timing,
ToolQualification and LogicEngine floor. That compatibility adoption kept
production source, tests and declared profiles byte-identical to the
truthful-verification candidate; its 112-method evidence remains valid for unchanged
domain premises. The retirement contract below owns the later metadata cleanup. The bounded
Native Swift 6.4 compatibility check executes the structural CLI and independently
reloads a current valid inductive receipt through the exported Runtime checker,
retaining old-algorithm, corrupt-certificate and bootstrap byte-cap refusal.
Structural success remains `structurallyEquivalent` / `structuralComparison` with
empty functional proof artifact IDs. Only the lower checked receipt contract
establishes functional proof; replay observations do not grant checked ownership,
qualification or release. Other platforms and cumulative integration remain
separate evidence scopes.

[RTLVerificationCore](Sources/RTLVerificationCore/DESIGN.md) owns shared verification
records; its ConstraintContext child preserves typed timing exception audit facts.

## Retired Mapped Metadata Execution

[FormalEquivalence](Sources/FormalEquivalence/DESIGN.md) owns retirement of the old
mapped metadata selector, checker and document comparator. Canonical RTL structural
callers retain separate exact snapshot/source bindings and structural-only evidence.
[RTLVerificationCore](Sources/RTLVerificationCore/DESIGN.md) owns raw-value/Codable
refusal; [CLI](Sources/RTLVerificationCLI/DESIGN.md) owns typed selector refusal.
Current Runtime actual-cell/RUP and external solver contracts remain unchanged.
Historical difference DTO decoding provides no execution or conversion authority.

## Public dependency compatibility

Use the published LogicDesign and LogicEngine dependency graph without
local overrides. Require exact resolved inputs and evidence from the current
checked actual-cell loader. Retain structural and functional results separately.
Verify native CLI status, exact structural differences, selector refusal,
checked receipt replay and refusal of corrupt proofs. Host adoption and external
qualification require separate verification.
