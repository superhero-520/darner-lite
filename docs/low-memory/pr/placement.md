# [pr-diagnostics][memory] Restore the five-second memory placement report

The frame meter evaluated the placement-report gate roughly once per second. Each visit moved the stored timestamp forward, even when fewer than five seconds had passed. Steady rendering could therefore suppress the placement report indefinitely. Advance the timestamp when an interval is claimed, preserving the existing diagnostic enablement and memory ownership checks.

In the simulated 12-second sequence, the base emitted no periodic report. The repaired gate fired at seconds 5 and 10 and resumed normal spacing after a long gap. The additional DXGI queries and log line are subject to the report cadence; their cost on the target driver remains unmeasured.

Regression on Windows: `cargo test --locked -p darner-gpu --lib regular_frame_reports_do_not_postpone_the_placement_line`. Replayed commit `73c2124`. [A/B revisions and results](../HANDOFF.md)
