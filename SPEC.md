# RTL verification compatibility

The runtime version fixed in Package.swift owns receipt identity and validation.
Replay current combinational, inductive and physical tie-cell evidence through
the API and CLI. Refuse older identities, changed certificates and an insufficient
request byte limit. Structural comparison must confer no functional proof.

## Clocked process coverage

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
