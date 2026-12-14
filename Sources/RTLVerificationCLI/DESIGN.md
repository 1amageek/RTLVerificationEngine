# RTLVerificationCLI

## Purpose and Scope
Parent: [Package](../../DESIGN.md). No children. Own developer/agent command entry
points for Native RTL analyses and direct checked actual-cell replay.

## Responsibilities and Boundaries
Parse options, admit bounded bootstrap request bytes, invoke existing public
engines, print raw results/typed causes and choose exit status. No solver, checker,
receipt codec, qualification gate, source mutation or wrapper service is added.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | CLI composition | Domain entry point | Structural reports are not functional proof |
| [FormalEquivalence](../FormalEquivalence/DESIGN.md) | depends on | Exported actual-cell Runtime Engine | Functional replay | Current receipt/request only |
| [Source discovery](../../../../Foundation/CircuiteFoundation/Sources/CircuiteFoundationFileSystem/SourceDiscovery/DESIGN.md) | depends on | Root capability/discover/close | Digest-unknown bootstrap | Bytes admitted before read/hash |

## Architecture
```text
analysis options -> Native RTL engine -> RTL report -> stdout + status
actual-cell options -> bounded source discovery -> close root -> decode Runtime request
  -> existing Runtime checker -> raw replay observation -> stdout
```

## Contracts and Invariants
`--actual-cell-request RELATIVE_JSON --artifact-root DIRECTORY
--maximum-request-bytes POSITIVE_COUNT --request-read-timeout-nanoseconds
POSITIVE_COUNT` supplies every bootstrap operational budget. The root owner rejects
nonregular files/symlinks/escape, admits bytes before hashing, checks generation and
closes the file. Page/work upper caps are derived from caller byte cap and path
traversal with checked arithmetic. No input cap or deadline is silently guessed.
Lower request limits govern actual-cell reload; structural flags cannot weaken it.
`--proof-view` admits the current public enum only. The retired mapped metadata
selector produces a typed invalid request, with no lowering or conversion into
actual-cell input. Current Runtime replay and solver selectors retain their scopes.

## Runtime Flows
Discovery and root termination complete before JSON decoding and replay. Successful
replay exits zero. Source discovery, schema, receipt, digest and certificate refusals
exit two with structured `RTL_CLI_FAILED` and the original cause representation.
Legacy analysis status retains exit zero for completed and one for failed/blocked.

## State, Ownership, and Lifecycle
Each invocation owns one root capability; success and failure join `close().wait()`.
Descriptor ownership/generation validation remain entirely in the existing lower
owner. JSONDecoder requires one materialization from retained source pages into
Data. Peak payload bytes are bounded by twice the byte cap; page/container overhead
is separately bounded by page cap. No zero-copy claim is made.

## Failure, Concurrency, and Constraints
Primary discovery errors propagate unchanged after successful close. If both fail,
the existing typed RTL read error preserves both cause representations. Caller
byte/deadline/work budgets govern source discovery; Runtime retains its own typed
resource limits. There is no shared mutable state or process invocation here.

## Verification and Change Impact
Actual CLI evidence executes lint/CDC/formal success and refusal, exact current
combinational/inductive/physical-TIE receipts, corrupt/old receipt refusal, byte
budget/FIFO/escape/symlink refusal. API fixtures are produced by the real Native
synthesis Engine and independently checked through the exported consumer API.
