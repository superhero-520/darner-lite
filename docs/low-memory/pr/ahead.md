# [pr-fix][memory] Release unissued ahead buffers when commit becomes critical

The ahead worker went to sleep with both stores full before observing critical commit pressure. A partially filled store stopped creating buffers but also kept its unused handles during the pause. Check critical pressure even when the stores are full, detach the unused entries under the store lock, then drop their handles after releasing it. Existing owners keep their issued buffers and each allocation lane retains its retry deadline.

The isolated worker used 64 KiB synthetic handles. At 512 entries per lane, it released 64 MiB of nominal idle resources; explicitly selecting 4,096 entries per lane released 512 MiB. Both configurations retained issued handles and refilled after pressure subsided. Windows commit, actual residency and the cost of refilling are pending hardware measurement.

Regression on Windows: `cargo test --locked -p darner-gpu --lib full_stores_release_only_unissued_buffers_when_commit_turns_critical`. Replayed commit `95124ba`. [A/B revisions and results](../HANDOFF.md)
