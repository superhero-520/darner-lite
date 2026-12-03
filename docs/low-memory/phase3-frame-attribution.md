# Diagnosing frame times on Windows

Use the same scene, observed output size, settings, cache state and save on each revision. For a 1080p comparison, verify that each run presents at 1920 × 1080. The collector checks that frame generation, asynchronous Present and queued Present are off. Preserve run.json and all raw CSVs for failed runs as well as complete windows. With a severe stall, an engine can remain active after the last Present. The sampler runs outside Darner and continues to observe that process during the measurement window.

| Question | Evidence | Interpretation |
| --- | --- | --- |
| Which frames are slow? | Contiguous successful host Presents in frames.csv. Compare-Darner.ps1 reports rendered FPS, the interval percentiles and sample counts. | Use the raw intervals to locate a spike. An extended interval can include CPU, GPU, scheduler, display and I/O waits. |
| Is the guest executing or waiting? | The title runs x86-64 code natively in darner-loader. Profile CPU stacks and scheduling per thread. Check the darner-list, darner-submit, title-main and pipeline worker threads. | Instruction translation in darner-shader applies to GPU programs. Mean process CPU cores is the CPU time of *all* process threads divided by elapsed wall time between the first and last memory samples. A single fully occupied thread can limit the frame. |
| Is the process feeding the adapter? | gpu-engines.csv records 100 ns busy counter deltas per PID, adapter LUID, physical adapter and engine from the Windows raw GPUEngine provider. | Compare concurrent 3D, compute and copy engines separately. The reported peak is the maximum individual process engine sample within the window. Intervals average around two seconds and the first observation primes the counter. The peak includes all adapters used by the process on a system with hybrid graphics. |
| Where did submission wait? | submit_before_prep_ms, prep_ms, worked_ms, waited_card_ms and settle_ms in frames.csv. Use WPR context switches and ready-thread stacks to locate individual waits. | Before-prep time includes the lock and work before preparation. Fence waits can be nested. The CSV books completed work across threads, so adding all fields overstates elapsed time. |
| Are shader or pipeline operations on the path? | pipe_queued, pipe_wait_ms, pipe_made_ms, pipe_loaded_ms, pipe_waits_without_pipeline, shader_hits, shader_misses and dropped. | PSO creation time includes library work and locking. Confirm that the blocked thread prevents a queue submission in the same interval. Compare cold and warm cache separately. |
| What was copied? | copies_mb and copies_ms for CPU host-copy refresh, copyback_mb for changed bytes copied back, tex_refresh_read_mb for bytes scanned, tex_uploaded_mb for texture uploads. | Several refreshes can occur within one row. A count of nonzero rows does not measure copy calls. CSVs before 6e6208f round each MB delta to 0.1 MB, including sub-50 kB copies rounded to zero. |
| Was the GPU busy? | Compare the WDDM engine intervals with card_lists_ms, card_sync_ms and card_check_ms, booked when the timestamp ring is read. card_read_upto_present gives a submission-side watermark. | GPU time booked on a host row belongs to work recorded earlier. sum_card_lists_ms is the sum booked during the window. GPU work can span multiple rows and engines. Time each individual queue packet with a GPU trace when identifying a P99 spike. |
| Did low memory or RT stall the frame? | Fresh DXGI Local and Non-Local budget/usage, process commit, alloc/trim/remake logs, RT fault/pool diagnostics and a GPU activity trace. | Budget reduction, copy-engine activity and high memory use alone cannot establish WDDM migration. Match VidMm paging packets or faults and queue gaps to the same interval. Keep device removal/HUNG, OOM and unclassified failures distinct. |

## Collect a trace for a repeatable spike

Start with the ordinary A/B/C runs. For a separate diagnostic repetition, open an elevated terminal with Windows Performance Recorder and list its installed profiles. On a system with the CPU and GPU profiles installed, run the following commands around a short reproduction. Keep the ETL outside the checkout. Make sure no other recording is active before starting. Save only the session you started.

```powershell
wpr -status
wpr -profiles
wpr -start CPU -start GPU -filemode
# Launch the same test scenario and reproduce the slow interval.
wpr -stop "$env:TEMP\darner-frame.etl"
```

Open the trace in Windows Performance Analyzer or GPUView. Select the measured darner.exe PID and the physical adapter by LUID. Locate the long host Present and inspect CPU running, ready and wait stacks, D3D queue packets, copy engines and VidMm activity over that interval. Use process start and Present events to align with run.json and frames.csv. Capture a separate diagnostic run if more instrumentation is needed. The built-in diagnostics sampler in darner-loader/src/sampler.rs suspends each selected thread to capture its stack and records per-thread processor time. Retain private traces locally, including symbol names and paths.

## Data coverage

A first engine sample, a disappearing PID/engine, a changed or invalid timestamp and a provider failure have distinct statuses or empty utilization. A missing gpu-engines.csv remains readable as a legacy run. n_gpu_engine_samples counts valid engine-interval rows wholly inside the measurement window. Zero means that coverage is missing. A sampled, genuinely idle engine reports 0%. The synthetic checks do not measure driver polling or PowerShell overhead. A hardware run must capture CPU stacks, GPU queue timing and memory budgets, and check the rendered scene.

## Measured local results

The frame writer rounded an exact per-row 4,096-byte transfer to 0.0 MB. On revised builds that cell is 0.004096 MB. Gauges retain their existing precision. The fix is confined to the asynchronous CSV writer and adds no GPU queries or synchronization. Comparisons of small transfer totals across old and revised writers need matching writer precision on both sides.

The default card timestamp meter labels each closed title list with the names of up to two bound pipelines. Formatting previously allocated intermediate strings for both prefixes in addition to the final label. In a synthetic release-style Rust 1.98.1 microbenchmark, 100,000 labels built from one 81-character name used 500,000 allocator calls before and 200,000 after. Two such names used 1,000,000 before and 400,000 after. The empty-name path used 100,000 on both revisions. The totals include reallocations. The generated output sizes were identical. This measures allocator traffic in one function. Measuring rendered FPS, P99 frame time, memory peaks and the share of frame time spent formatting labels requires a hardware run.

```powershell
python docs/low-memory/count-list-label-allocations.py e01f9e8 469cc98
cargo test --locked -p darner-gpu --lib cardmeter::tests
cargo test --locked -p darner-gpu --lib bench::tests
./docs/low-memory/Test-DarnerGpuEngine.ps1
./docs/low-memory/Test-Analysis.ps1
```

## English review drafts

**[pr-fix][memory] Preserve small transfer deltas in frame CSV totals**

The benchmark writer rounds each transfer delta independently. At 4 KiB per row the resulting CSV reports zero bytes for arbitrarily many host copies. Keep decimal MB units and column names, and write byte precision for transfer deltas. Tests exercise one byte, page sizes, crossings of a decimal MB and the largest u64. The Linux-hosted module suite went from a failing round-trip regression to nine passing tests. This change affects diagnostic output size and historical comparisons with rounded values.

**[pr-diagnostics][rendering] Record per-process GPU engines in Windows captures**

Sample WDDM engine busy counters and process CPU time in the existing external memory sampler. Keep adapter identity, per-engine intervals and missing/reset status. Extend the window summary with the maximum observed single-engine rate, mean process CPU cores and submission/pipeline counters. Synthetic PowerShell fixtures cover simultaneous engines, a hybrid GPU, dropped instances, invalid deltas, unavailable counters, legacy runs and measurement boundaries. Native WDDM sampling and the overhead of the collector still require a hardware run.

**[pr-performance][rendering] Avoid temporary strings when labeling GPU command lists**

Format the two truncated names directly into the list label, preserving the original character limit, Unicode handling and empty/single/multiple-pipeline spellings. In the two-name synthetic workload, allocations including reallocations fell from ten to four per close. Existing ASCII checks and the new multibyte boundary regression ran on extracted production functions. There is no measured end-to-end frame-rate result yet. The card timestamp query and reuse protocol is outside this formatting change.
