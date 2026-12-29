# RTLVerificationEngine

RTLVerificationEngine performs RTL lint, CDC, RDC, and formal-equivalence analysis
and retains exact implementation/reference evidence.

## Responsibility

| RTLVerificationEngine owns | RTLVerificationEngine does not own |
|---|---|
| RTL verification requests, findings, verdicts, and typed diagnostics | RTL authoring or canonical database state |
| Native lint/CDC/RDC/equivalence implementations | Logic synthesis or physical timing analysis |
| Separate implementation and reference input lineage | Workspace flow scheduling and approval |
| External provider protocols and raw proof evidence | Tool qualification or release authorization |

The package never treats duplicate file paths as independent sources and never mixes
implementation and reference bindings. Xcircuite binds each result to the exact
candidate and dependency graph.

## Public products

| Product group | Role |
|---|---|
| `RTLVerificationCore` | Requests, findings, verdicts, and evidence contracts |
| `RTLLint`, `CDCAnalysis`, `RDCAnalysis` | Verification analyses |
| `FormalEquivalence` | Equivalence proof boundary |
| `RTLVerificationEngine` | High-level composition |
| `rtl-verify` | Headless CLI |

## Start here

```bash
swift build
swift run rtl-verify --help
```

## Documentation

- [Detailed verification reference](docs/reference.md)
- [Design](DESIGN.md)
- [Current work](REMAINING_TASKS.md)
