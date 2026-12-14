# RTLVerificationEngine Implementation Plan

## Order

The work is intentionally staged around trust boundaries. The first implementation slice is not considered the product endpoint.

1. Contract integrity and explicit evidence maturity (M0)
2. Multi-file frontend, preprocessing policy, elaboration and provenance (M1)
3. Versioned lint semantics and repair diagnostics (M2)
4. Constraint-aware CDC/RDC graphs (M3)
5. RTL-to-gate/DFT proof views, assumptions and counterexamples (M4)
6. Independent corpus and oracle correlation (M5)
7. ToolQualification trust handoff and process-scoped evidence (M6)
8. Xcircuite artifact ledger, review, resume and approval loop (M7)
9. Reproducible release profile and audit packet (M8)

## Implemented native slice

- Shared typed request, payload, finding, waiver, coverage, report and capability contracts.
- Versioned native lint rule catalog with stable finding codes, severity and repair actions.
- Canonical `SystemVerilogFrontend` adapter into `LogicIR.RTLDesign`, with deterministic source-set preprocessing, generate expansion, connected hierarchy flattening and provenance mapping.
- Multi-file implementation and reference source sets with deterministic defines, `ifdef`/`ifndef`/`elsif`/`else` conditional compilation, include resolution, include-cycle diagnostics and source provenance.
- Native lint, CDC, RDC, canonical RTL structural comparison and direct current Runtime actual-cell proof consumption.
- Artifact-bound RDC reset/power intent with exact polarity, assertion mode, release-depth and power-domain scope checks; typed static and external-evidence exceptions; explicit SDC reset-waiver rejection.
- Counterexample artifact persistence through the injected artifact writer.
- Positive/negative retained fixtures, source-set formal fixtures, canonical RTL snapshot pass/mismatch fixtures, corpus expectation evaluation and oracle-correlation tests.
- Deterministic `rtl-verify` CLI with repeated RTL/reference inputs, SDC, frontend policy and `--record-input` artifact loading.
- Xcircuite `RTLVerificationFlowStageExecutor` with input digest verification, review/audit persistence and resumable stage-result mapping.
- Evidence maturity and observations are part of the public result contract.
  Native execution remains `unassessed` until retained evidence is attached;
  ToolQualification decisions are injected separately for external backends.

## External evidence and trust slice still required

- Execute and retain native/external results against an independently retained reference oracle; the typed correlator, persisted oracle-evidence builder, artifact-bound evidence record and independence guard are implemented, but external evidence is not supplied.
- Record process-specific evidence for every supported PDK and solver configuration; the process scope/record enforces freshness, but no PDK evidence is supplied.
- Supply those evidence records to ToolQualification before an integrating flow accepts the external implementation.
- Enforce bounded external process execution and retain timeout failures as structured diagnostics.
- Extend the declared frontend boundary toward complete SystemVerilog preprocessing/elaboration and publish the language coverage matrix; the current adapter covers parameters, case statements, hierarchy and generate blocks in the declared subset.
- Add proof-view identity, assumptions and trace semantics for RTL-to-synthesized and synthesized-to-DFT equivalence.
- Extend the persisted corpus-run artifact pattern to oracle and process evidence,
  then let Xcircuite bind those immutable artifacts to its audit packet. Typed
  corpus results and the aggregate `RTLVerificationCorpusRun` are persisted by
  the native runner.

## Completion gates

- Public APIs remain protocol-first and Sendable.
- Every unsupported semantic produces a structured blocked result.
- Native and external backends produce the same result schema.
- No UI type enters a public contract.
- No result claims ToolQualification acceptance or release eligibility.
- Xcircuite can execute, persist, review and resume the stage without circuit-studio once the workspace-wide dependency compile is green.
