# [pr-fix][memory][RAYTRACING] Keep one packed-structure sweep slot per address

Replacing a packed RT structure at a live address appended another entry to the incremental sweep order. Entries referred to the same current structure, increasing header reads and the size of the order vector. Reuse the existing slot on replacement, release the page owners of the old structure using its former length, and retire invalid entries on the same sweep visit.

With two live addresses and 65,536 replacement rounds, the baseline finished with 65,537 slots and performed 513 header reads on the final sweep. The repair finished with two slots and one read. The regression also exercises disappearance and reuse of an address. Hardware RT rendering, long runs and fault-page admission at capacity remain separate verification items.

Regression on Windows: `cargo test --locked -p darner-gpu --lib replacement_structures_share_the_address_sweep_slot`. Replayed commit `b1ad4af`. [A/B revisions and results](../HANDOFF.md)
