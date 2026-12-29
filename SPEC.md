# RTLVerificationEngine Specification

[DESIGN.md](DESIGN.md) owns structure and dependencies. This document owns the
boundary between this package and its caller.

## Tool and agent responsibility

The caller decides; this package analyzes the supplied design and returns facts.

| Topic | Caller (developer, human or agent) | RTLVerificationEngine |
|---|---|---|
| Analysis, proof view, constraints, limits and waivers | Chooses and supplies them | Applies them as supplied and records them |
| Lint, CDC, RDC and equivalence result | Interprets it and decides what to change | Returns stable codes, severity, entity, location and measured values |
| Backend and tool trust | Selects the backend and supplies the trust decision | Executes it or refuses with the exact reason |
| Failure | Decides whether to run again and with which input | Returns the failed stage, cause and applied limit |
| Waiver disposition and release | Decides | Matches findings to supplied waivers without changing them |

- A finding is an observation about the design. It has no field for an action, and
  its message states no design change, preferred construct, solver or backend.
- `RTLVerificationLintRuleCatalog` defines code, severity, title and description.
- `RTLDiagnostic.suggestedActions` names at most one correction, and only when
  supplied input violates its own contract: `correct_request`,
  `correct_input_artifact`, `correct_design_input`, `correct_sdc_constraints`,
  `use_supported_analysis`, `use_supported_proof_view`, `correct_tool_timeout`.
- `correct_design_input` covers the supplied source and the top name and language
  that the request declares for it, because elaboration cannot tell which is wrong.
- Findings mirrored as diagnostics, unsupported semantics, failed proofs, rejected
  tool trust, external tool failures, output write failures and cancellation have
  no action.
- `ExternalRTLVerificationEngine` clears the actions of diagnostics decoded from a
  tool: the adapter cannot establish that they only correct input. The other
  diagnostic fields are retained unchanged.
- `RTLVerificationStageAuditRecord` records what was executed and retained. It has
  no next action.
- Capabilities list only analyses that this package executes. Coverage lists
  unsupported constructs and proposes no replacement.

## Encoded formats

| Format | Version | Reader |
|---|---|---|
| `RTLVerificationRequest` | 3 | Refuses other versions |
| `RTLVerificationResult` | 4: findings without `suggestedActions` | Refuses other versions |
| `RTLVerificationReport` | 2: findings without `suggestedActions` | Refuses other versions |
| `RTLVerificationStageAuditRecord` | 2: no `nextActions` | Refuses other versions |
| `RTLVerificationLintRuleCatalog` | 2: no `suggestedActions` | Compiled into the product |

## Acceptance

| Contract | Evidence |
|---|---|
| Lint, CDC, RDC and equivalence violations return facts and no proposal, in memory and in the encoded result and report | `ToolAgentBoundaryTests`: violation cases |
| A malformed request, artifact, design input, SDC or tool timeout, or an undeclared analysis or proof view, names its one correction | `ToolAgentBoundaryTests`: input contract cases |
| Unsupported semantics state the count and the applied limit | `ToolAgentBoundaryTests`: unsupported semantics |
| External trust, execution and proof failures and lint cancellation have no action; tool-supplied actions are cleared | `ToolAgentBoundaryTests`: external cases |
| Earlier result, report and audit versions are refused | `ToolAgentBoundaryTests`: superseded versions |
| Exact lint rule codes and catalog fields | `ToolAgentBoundaryTests`: catalog; `ContractTests.lintRuleCatalog` |
| Exact capability list | `ToolAgentBoundaryTests`: capabilities |

## RTL verification compatibility

The runtime version fixed in Package.swift owns receipt identity and validation.
Replay current combinational, inductive and physical tie-cell evidence through
the API and CLI. Refuse older identities, changed certificates and an insufficient
request byte limit. Structural comparison must confer no functional proof.

### Clocked process coverage

Static lint, CDC and RDC must inspect edge-triggered generic always processes
from the canonical frontend, including snapshot inputs. Keep the original process
kind for structural comparison. A single edge defines a clock. For multiple
events require one non-reset clock and distinct recognized reset edges.
Mixed level and edge events or ambiguous clocks cannot establish a clean CDC
or RDC result. Level-only and wildcard processes do not create clock domains.

Verify an unsafe crossing, a same-edge two-stage synchronizer, asynchronous
reset, blocking assignment, ambiguous clock, and level-sensitive control.
This change classifies immutable event lists and introduces no lifecycle,
shared mutable state, or transition protocol.
