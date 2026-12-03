# [pr-performance][memory][shaders] Hash shader cache keys without joining the input buffers

Shader cache lookup allocated a vector and copied the 32-byte build fingerprint and complete container into it for a cache key. Update the existing hash with the two slices in the original order and pass the original borrowed container to the translator on a miss. The fingerprint, digest and on-disk entry format stay compatible with existing cache entries.

For a synthetic 1 MiB container, the base made one 1,048,608-byte temporary allocation on a miss and another 128 on 128 warm hits. The candidate made zero allocations of this size in either case. On the frozen branch, 24 paired Linux warm-cache batches had a median paired reduction of 13.47% in thread CPU time, with three slower pairs. This measures lookup on a synthetic input. A game frame-time comparison on the R9000P is pending.

Regression on Windows: `cargo test --locked -p darner-pipeline --lib hashing_separate_input_slices_keeps_the_contiguous_key`. Replayed commit `4fb474e`. [A/B revisions and results](../HANDOFF.md)
