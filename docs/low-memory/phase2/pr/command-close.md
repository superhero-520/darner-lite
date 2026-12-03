# [pr-diagnostics][memory][rendering] Report the HRESULT returned by command list Close

## What it changes

The crash report attributed every non-OOM list Close failure to an invalid recorded command, including device removal, a device hang and unspecified driver errors. For OOM it said that the PC had run out of memory based solely on the HRESULT.

Use the original operation and HRESULT in the report. Name E_INVALIDARG, E_OUTOFMEMORY, DXGI_ERROR_DEVICE_REMOVED and DXGI_ERROR_DEVICE_HUNG explicitly. For OOM, use the same current available RAM, commit and local/non-local DXGI sampling as the existing allocator-reset report. If the attempted empty-list recovery fails as well, its message records the first Close error and the recovery error separately. Successful empty recovery still reports the dropped work. Device removal details come from the existing GetDeviceRemovedReason and DRED reporting paths.

## How it was tested

- `cargo test --locked --target x86_64-pc-windows-msvc -p darner-gpu --lib list_close_reports_the_returned_hresult_without_guessing_the_cause` passed under Wine with Rust 1.98.1. The test exercises the production formatter for those four HRESULTs plus E_FAIL and checks the original Windows error. With the message from base `43eaf14` extracted into the same formatter, the test failed on the generic invalid-command message.
- The production message has an OOM-only gate for sampling. Unavailable OS or adapter counters leave the original HRESULT in the report. Windows counters and removal reports on a physical RTX 3060 still need an on-device check.
- The change runs on failure paths. A successful Close performs its original work.

## Checklist

- [x] One diagnostic change with a device-free regression.
- [x] Source and synthetic tests follow the asset policy.
- Depends on: none.

## Checked for overlap

A CodeFloe search for command-list close, device removal and OOM found #28 and other crash reports. The observed HRESULT qualifies the operation that failed. This change does not establish a cause for any reported scene.
