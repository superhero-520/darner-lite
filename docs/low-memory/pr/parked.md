# [pr-fix][memory] Respect the parked pool's empty-block limit when making heaps ahead

The parked allocator could speculate a new empty heap under host memory pressure even though its own spare limit had fallen to zero. Reclaim discarded it and the next allocation could repeat the cycle. Bound speculative growth by the same spare limit used by reclaim. Actual allocation requests can still grow the pool. Already pending creations count toward the bound.

With independent 4, 6 and 8 GiB Local budgets, 7 GiB of shared budget and a 16 GiB RAM model, each 4,096-request workload created 16 redundant 64 MiB heaps on the base and zero on the candidate. This counts cumulative heap requests. Real allocation latency, working set and texture arrival after pressure subsides require a Windows run.

Regression on Windows: `cargo test --locked -p darner-gpu --lib parked_pool_only_makes_ahead_the_empty_blocks_it_will_keep`. Replayed commit `e293380`. [A/B revisions and results](../HANDOFF.md)
