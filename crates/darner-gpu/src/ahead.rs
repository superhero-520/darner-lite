//! Buffers of 64 KiB made ahead of the title's need for them.
//!
//! Every title buffer gets a copy of the host's, rounded up to 64 KiB, and with
//! `DARNER_CARD_BUFFERS` a second one in the card's memory. Making one pair takes about
//! 0.8 ms (two committed resources, each waited for until its memory is there), and the title
//! asks for thousands in the frame a scene starts in: the first frame with a 3D scene of a new
//! game made 3,450 of them and stood for 2.8 s of its 4 s over them alone (run full1,
//! 2026-11-27, RTX 4070 SUPER + Ryzen 7 7800X3D), and while a scene streams in about a
//! thousand a second are made by the threads a frame waits for.
//!
//! A thread of low priority makes them while the title shows its logos and keeps some in
//! store afterwards (`DARNER_BUFFERS_AHEAD=<n>`: that many at first, at most 1024 kept
//! afterwards; default 4096; `0`: none, every buffer is made when it is asked for, as before).
//! A buffer taken from here is what [`crate::host::Host::shared_buffer`] or
//! [`crate::host::Host::uav_buffer`] would have made then: new, zeroed, its memory there.

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::ID3D12Resource;

/// The size of the buffers made ahead: what a title buffer of up to 64 KiB is rounded to.
pub(crate) const SIZE: u64 = 1 << 16;

/// Kept in store once the first lot is made (`DARNER_BUFFERS_KEPT=<n>`;
/// 1024 by default, at most 16384).
fn kept() -> usize {
    static N: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
    *N.get_or_init(|| std::env::var("DARNER_BUFFERS_KEPT").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(1024).min(16384))
}

/// The share of the card's budget (hundredths) under which the store goes on
/// making buffers on the card (`DARNER_AHEAD_CARD_PCT`; 70 by default).
/// With the texture queue filling the card to 95% the store was never
/// filled again once a world had loaded at 70: every title buffer of 64 KiB
/// asked for while driving was made when asked for, in the frame (an RTX
/// 5090 run: the frames over 100 ms came with 35 such buffers a second
/// against 6 in the others). The title's own copies are let up to 97%.
fn card_pct() -> u64 {
    static N: std::sync::OnceLock<u64> = std::sync::OnceLock::new();
    *N.get_or_init(|| std::env::var("DARNER_AHEAD_CARD_PCT").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(70).clamp(10, 97))
}

/// A buffer the CPU maps, and where.
struct Shared(ID3D12Resource, usize);

// SAFETY: D3D12 objects are free-threaded; the address is of the buffer's own mapping, which
// lives as long as it does.
unsafe impl Send for Shared {}

struct Card(ID3D12Resource);

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Card {}

static SHARED: Mutex<Vec<Shared>> = Mutex::new(Vec::new());
static CARD: Mutex<Vec<Card>> = Mutex::new(Vec::new());
/// Whether the title's buffers get a side in the card's memory (seen by `crate::shadow`).
static CARD_WANTED: AtomicBool = AtomicBool::new(false);
/// Taken from the store: buffers the CPU maps, buffers on the card.
static TAKEN: [AtomicUsize; 2] = [AtomicUsize::new(0), AtomicUsize::new(0)];

fn first() -> usize {
    static N: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
    *N.get_or_init(|| {
        // A fraction on a small host: these are L0 buffers, and with under
        // 24 GiB of RAM the L0 caches of ours add up past the 8 GiB Windows
        // gives the card (issue #1520). A switch decides as before.
        crate::residency::scaled_default(
            std::env::var("DARNER_BUFFERS_AHEAD").ok().and_then(|v| v.trim().parse::<u64>().ok()),
            512,
            4096,
        )
        .min(16384) as usize
    })
}

/// Starts the thread that makes the buffers, once. Called when the first title buffer of any
/// size gets a copy in the card's memory ([`want_card`]), which is in a run's first second:
/// the store is full long before the first frame with a scene (started at the first buffer of
/// [`SIZE`], as until run v1q of 2026-11-27, it was 46 s into the run and 2 s before that
/// frame: 1,806 of its 3,674 buffers were still made when asked for).
///
/// Not at the first buffer of ours of any kind: the tools make such buffers too, and `darner
/// warm` starts a process for every 40 pipelines. With 4,096 buffers made in each of them it
/// compiled 18 pipelines a second in place of 350 (2026-11-27, 88,604 pipelines).
pub(crate) fn start() {
    if first() == 0 {
        return;
    }
    static STARTED: std::sync::Once = std::sync::Once::new();
    STARTED.call_once(|| {
        if std::thread::Builder::new().name("darner-ahead".into()).spawn(fill).is_err() {
            tracing::warn!("no thread for the buffers made ahead: each is made when it is asked for");
        }
    });
}

/// Says that the title's buffers get a side in the card's memory, so such buffers are made
/// ahead from now on.
pub(crate) fn want_card() {
    CARD_WANTED.store(true, Ordering::Relaxed);
    start();
}

/// A buffer of [`SIZE`] the CPU maps, if one is in store.
pub(crate) fn shared() -> Option<(ID3D12Resource, *mut u8)> {
    if first() == 0 {
        return None;
    }
    let made = SHARED.lock().unwrap_or_else(|e| e.into_inner()).pop()?;
    TAKEN[0].fetch_add(1, Ordering::Relaxed);
    Some((made.0, made.1 as *mut u8))
}

/// A buffer of [`SIZE`] in the card's memory, if one is in store. Asking says that the
/// title's buffers get such a side, so they are made ahead from now on.
pub(crate) fn card() -> Option<ID3D12Resource> {
    if first() == 0 {
        return None;
    }
    CARD_WANTED.store(true, Ordering::Relaxed);
    let made = CARD.lock().unwrap_or_else(|e| e.into_inner()).pop()?;
    TAKEN[1].fetch_add(1, Ordering::Relaxed);
    Some(made.0)
}

// Opt-in: only idle, never-issued buffers are affected. The original path is unchanged.
fn adaptive() -> bool {
    std::env::var_os("DARNER_LOWSPEC_ADAPTIVE").is_some_and(|v| v == "1")
}

const GIB: u64 = 1 << 30;

fn ram_pressure(was: bool, physical: u64, commit_free: u64) -> bool {
    if was {
        physical < 3 * GIB || commit_free < 2 * GIB
    } else {
        physical < 2 * GIB || commit_free < GIB
    }
}

fn card_pressure(was: bool, budget: u64, used: u64) -> bool {
    budget == 0 || used >= budget / 100 * if was { 65 } else { 80 }
}

// A shared buffer made ahead is CPU-visible L0 storage. A healthy local segment does
// not mean the PC has room for more. Sample these limits on the worker, once a second.
// Trim at 85% (the default ceiling for new parked L0 heaps), reopen below 75%,
// and only refill up to 80% so our own refill doesn't immediately trigger a trim.
#[derive(Default)]
struct SharedReserve {
    nonlocal_high: bool,
    physical_low: bool,
    bytes_left: Option<u64>,
    physical_left: Option<u64>,
}

impl SharedReserve {
    fn sample(&mut self, memory: Option<[u64; 4]>, physical: Option<u64>) {
        if let Some(free) = physical {
            self.physical_low = free < if self.physical_low { 3 * GIB } else { 2 * GIB };
            self.physical_left = Some(free.saturating_sub(2 * GIB));
        }
        if let Some([_, _, budget, used]) = memory {
            // UMA adapters can report no separate non-local budget. Physical RAM
            // and critical commit still apply. A failed query keeps the last state.
            if budget == 0 {
                self.nonlocal_high = used != 0;
                self.bytes_left = None;
            } else {
                let percent = |pct: u64| budget / 100 * pct + budget % 100 * pct / 100;
                self.nonlocal_high = used >= percent(if self.nonlocal_high { 75 } else { 85 });
                self.bytes_left = Some(percent(80).saturating_sub(used));
            }
        }
    }

    fn pressured(&self) -> bool {
        self.nonlocal_high || self.physical_low
    }

    fn allows(&self) -> bool {
        !self.pressured()
            && self.bytes_left.is_none_or(|bytes| bytes >= SIZE)
            && self.physical_left.is_none_or(|bytes| bytes >= SIZE)
    }

    fn allocated(&mut self) {
        // Charge the requested resource size. The driver can commit backing in larger
        // increments; the next OS sample incorporates those and other allocators.
        for bytes in [&mut self.bytes_left, &mut self.physical_left].into_iter().flatten() {
            *bytes = bytes.saturating_sub(SIZE);
        }
    }
}

/// Query the adapter only if the worker could add a card buffer to the store.
fn wants_card_buffer(
    wanted: bool,
    stored: usize,
    goal: usize,
    room: impl FnOnce() -> bool,
) -> bool {
    wanted && stored < goal && room()
}

fn system_commit_free() -> Option<u64> {
    use crate::memcalls::ps::{K32GetPerformanceInfo, PERFORMANCE_INFORMATION};
    let mut info = PERFORMANCE_INFORMATION {
        cb: std::mem::size_of::<PERFORMANCE_INFORMATION>() as u32,
        ..Default::default()
    };
    // SAFETY: the structure and length describe writable storage.
    if unsafe { K32GetPerformanceInfo(&mut info, info.cb) } == 0 {
        return None;
    }
    Some((info.CommitLimit.saturating_sub(info.CommitTotal) as u64).saturating_mul(info.PageSize as u64))
}

/// With `DARNER_AHEAD_CARD_KEEP=<n>` (unset: as before, the store refills
/// to [`kept`] and keeps what it has), once the first lot is made the store
/// on the card is kept to what is taken: twice the most taken in one second
/// of the last [`RATE_SECONDS`], at least `n`, at most [`kept`]; what is
/// past that goes once a second. The card ledger's "ahead-store" held
/// 57-256 MB of them, 900-4,000 buffers of 64 KiB, with the card over its
/// budget (2026-11-30, RTX 5070, Series X 1440p). They were never handed
/// out: nothing reads them.
fn card_keep_floor() -> Option<usize> {
    static N: std::sync::OnceLock<Option<usize>> = std::sync::OnceLock::new();
    *N.get_or_init(|| {
        let n = std::env::var("DARNER_AHEAD_CARD_KEEP").ok().and_then(|v| v.trim().parse::<usize>().ok());
        if let Some(n) = n {
            tracing::info!(floor = n, "buffers made ahead on the card are kept to what is taken (DARNER_AHEAD_CARD_KEEP)");
        }
        n
    })
}

/// The seconds [`card_keep`] looks back over.
const RATE_SECONDS: usize = 8;

/// How many buffers the card's store keeps: twice the most of `taken` (one
/// count a second), at least `floor`, at most `most`.
fn card_keep(floor: usize, taken: &[usize], most: usize) -> usize {
    let busiest = taken.iter().copied().max().unwrap_or(0);
    busiest.saturating_mul(2).max(floor).min(most.max(floor))
}

fn trim_idle<T>(pool: &Mutex<Vec<T>>, keep: usize) -> usize {
    trim_idle_batch(pool, keep, usize::MAX)
}

fn trim_idle_batch<T>(pool: &Mutex<Vec<T>>, keep: usize, limit: usize) -> usize {
    let gone = {
        let mut pool = pool.lock().unwrap_or_else(|e| e.into_inner());
        let keep = keep.max(pool.len().saturating_sub(limit));
        if keep == 0 {
            std::mem::take(&mut *pool)
        } else {
            let keep = keep.min(pool.len());
            pool.split_off(keep)
        }
    };
    // Release COM resources outside the lock. These have never been handed to a title list.
    let count = gone.len();
    drop(gone);
    count
}

// Look before the full-store sleep as well as before a refill. Idle stores need at most one
// look per pause, while each allocation pass still sees a fresh E_OUTOFMEMORY notification.
const PRESSURE_PAUSE: Duration = Duration::from_millis(200);
// At most 16 MiB of never-issued shared buffers per non-critical sample. A real
// E_OUTOFMEMORY or critical commit still drains both stores immediately.
const SHARED_TRIM_BATCH: usize = 256;

fn trim_on_critical<S, C>(
    shared: &Mutex<Vec<S>>, card: &Mutex<Vec<C>>, filling: bool, checked: &mut Option<Instant>,
    now: Instant, critical: impl FnOnce() -> bool,
) -> bool {
    if !filling && checked.is_some_and(|at| now - at < PRESSURE_PAUSE) {
        return false;
    }
    *checked = Some(now);
    if !critical() {
        return false;
    }
    let shared = trim_idle(shared, 0);
    let card = trim_idle(card, 0);
    if shared + card > 0 {
        tracing::info!(shared, card, "idle buffers of 64 KiB made ahead released under critical commit pressure");
    }
    true
}

/// A buffer of [`SIZE`] in the card's memory, if [`CARD_WANTED`] is already set and one is
/// in store. Never starts [`fill`], so tools like `darner warm` do not spawn it.
pub(crate) fn card_if_ready() -> Option<ID3D12Resource> {
    if first() == 0 || !CARD_WANTED.load(Ordering::Relaxed) {
        return None;
    }
    let made = CARD.lock().unwrap_or_else(|e| e.into_inner()).pop()?;
    TAKEN[1].fetch_add(1, Ordering::Relaxed);
    Some(made.0)
}

// A failing speculative allocation must not turn the refill worker into a
// tight retry loop. Keep the CPU-visible and card-local lanes independent.
const RETRY_DELAY: Duration = Duration::from_millis(50);

#[derive(Default)]
struct RetryGate(Option<Instant>);

impl RetryGate {
    fn ready(&self, needed: bool, now: Instant) -> bool {
        needed && self.0.is_none_or(|at| now >= at)
    }

    fn completed(&mut self, now: Instant, success: bool) {
        self.0 = if success { None } else { Some(now + RETRY_DELAY) };
    }
}

fn fill() {
    crate::cores::keep_off_the_frames_cores("darner-ahead");
    #[cfg(windows)]
    {
        use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_BELOW_NORMAL, THREAD_PRIORITY_NORMAL};
        // Below normal by default; `DARNER_AHEAD_NORMAL=1`: normal, so a
        // busy frame's threads do not starve the refill while a scene streams.
        let priority = if std::env::var_os("DARNER_AHEAD_NORMAL").is_some_and(|v| v == "1") {
            THREAD_PRIORITY_NORMAL
        } else {
            THREAD_PRIORITY_BELOW_NORMAL
        };
        // SAFETY: this thread's own priority.
        unsafe { SetThreadPriority(GetCurrentThread(), priority) };
    }
    // (The first buffer may be asked for while the host is still being set up.)
    let mut waited = 0;
    let host = loop {
        if let Some(host) = crate::host::host() {
            break host;
        }
        waited += 1;
        if waited > 1200 {
            return;
        }
        std::thread::sleep(std::time::Duration::from_millis(50));
    };
    let began = std::time::Instant::now();
    let mut want = first();
    let mut said = false;
    let adaptive = adaptive();
    let mut ram_high = false;
    let mut card_high = false;
    let mut shared_reserve = SharedReserve::default();
    let mut sampled = None::<std::time::Instant>;
    let mut commit_checked = None;
    let mut shared_retry = RetryGate::default();
    let mut card_retry = RetryGate::default();
    // (`DARNER_AHEAD_CARD_KEEP`: what the card's store keeps, once the first
    // lot is made; the takes of the last seconds; when they were last looked at.)
    let mut card_want = want;
    let mut taken_ring = std::collections::VecDeque::<usize>::with_capacity(RATE_SECONDS);
    let mut taken_before = 0usize;
    let mut looked = Instant::now();
    loop {
        if said
            && let Some(floor) = card_keep_floor()
            && looked.elapsed() >= Duration::from_secs(1)
        {
            looked = Instant::now();
            let taken = TAKEN[1].load(Ordering::Relaxed);
            if taken_ring.len() == RATE_SECONDS {
                taken_ring.pop_front();
            }
            taken_ring.push_back(taken.saturating_sub(taken_before));
            taken_before = taken;
            card_want = card_keep(floor, taken_ring.make_contiguous(), want);
            trim_idle(&CARD, card_want);
        } else if !said {
            card_want = want;
            taken_before = TAKEN[1].load(Ordering::Relaxed);
        }
        if sampled.is_none_or(|t| t.elapsed().as_secs() >= 1) {
            let physical = crate::host::available_physical_ram();
            let memory = host.video_memory();
            let was = shared_reserve.pressured();
            shared_reserve.sample(memory, physical);
            if was != shared_reserve.pressured() {
                tracing::info!(?physical, ?memory, shared_pressure = shared_reserve.pressured(),
                    "shared buffers made ahead: memory pressure changed (bytes)");
            }
            if adaptive {
                let commit = system_commit_free();
                let next_ram = match (physical, commit) {
                    (Some(p), Some(c)) => ram_pressure(ram_high, p, c),
                    _ => true,
                };
                let next_card = memory.is_none_or(|[budget, used, ..]| card_pressure(card_high, budget, used));
                if sampled.is_none() || next_ram != ram_high || next_card != card_high {
                    tracing::info!(?physical, ?commit, ?memory, ram_pressure = next_ram, card_pressure = next_card,
                        "lowspec ahead pool pressure (bytes)");
                }
                ram_high = next_ram;
                card_high = next_card;
                if ram_high {
                    trim_idle(&SHARED, 0);
                }
                if ram_high || card_high {
                    trim_idle(&CARD, 0);
                }
            }
            if !ram_high && shared_reserve.pressured() {
                trim_idle_batch(&SHARED, 0, SHARED_TRIM_BATCH);
            }
            sampled = Some(std::time::Instant::now());
        }
        let shared = SHARED.lock().unwrap_or_else(|e| e.into_inner()).len();
        let card = CARD.lock().unwrap_or_else(|e| e.into_inner()).len();
        let card_wanted = CARD_WANTED.load(Ordering::Relaxed);
        // On the card only while it has room to spare: a store there must not take what
        // textures need (seven tenths of the budget; the title's own copies stop at eight).
        let refill_card = wants_card_buffer(card_wanted, card, card_want, || {
            host.video_memory()
                .is_none_or(|[budget, used, ..]| used + SIZE <= budget / 100 * card_pct())
        });
        let (more_shared, more_card) = (
            shared < want && !ram_high,
            refill_card && !ram_high && !card_high,
        );
        let more_shared = more_shared && shared_reserve.allows();
        if trim_on_critical(
            &SHARED, &CARD, more_shared || more_card, &mut commit_checked, Instant::now(), crate::residency::critical_commit,
        ) {
            std::thread::sleep(PRESSURE_PAUSE);
            continue;
        }
        if !more_shared && !more_card {
            // Until the first lot is complete, card_want equals want.
            if !said && shared >= want && !refill_card && card_wanted {
                said = true;
                tracing::info!(
                    "buffers of 64 KiB made ahead (DARNER_BUFFERS_AHEAD={}): {} the CPU maps, {} on the card, in store {:.1} s after \
                     the first title buffer got its copy on the card; taken meanwhile {} and {}; from now on {} are kept",
                    first(),
                    shared,
                    card,
                    began.elapsed().as_secs_f64(),
                    TAKEN[0].load(Ordering::Relaxed),
                    TAKEN[1].load(Ordering::Relaxed),
                    first().min(kept())
                );
                want = first().min(kept());
                card_want = want;
            }
            std::thread::sleep(std::time::Duration::from_millis(if said { 20 } else { 50 }));
            continue;
        }
        // Under host memory pressure the store fills no further: what is made
        // sits in L0 whole, and filling it under pressure helped a 16 GB PC's
        // commit reach its cap in ~95 s of world load (issue #1520). What is
        // there keeps being served; the loop comes back once the pressure is
        // gone.
        if crate::residency::pressured() {
            std::thread::sleep(PRESSURE_PAUSE);
            continue;
        }
        let try_shared = shared_retry.ready(more_shared, Instant::now());
        if try_shared {
            let made = host.shared_buffer_now(SIZE);
            shared_retry.completed(Instant::now(), made.is_some());
            if let Some((buffer, data)) = made {
                shared_reserve.allocated();
                SHARED.lock().unwrap_or_else(|e| e.into_inner()).push(Shared(buffer, data as usize));
            }
        }
        let try_card = card_retry.ready(more_card, Instant::now());
        if try_card {
            let made = host.uav_buffer_now(SIZE);
            card_retry.completed(Instant::now(), made.is_some());
            if let Some(buffer) = made {
                crate::cardledger::retag(&buffer, crate::cardledger::Kind::AheadStore);
                CARD.lock().unwrap_or_else(|e| e.into_inner()).push(Card(buffer));
            }
        }
        if !try_shared && !try_card {
            // Work is wanted, but every eligible lane is cooling down.
            // Sleep instead of polling memory budgets and locks in a spin.
            std::thread::sleep(Duration::from_millis(10));
        }
        if adaptive {
            // Back off if allocation fails rather than repeatedly hammering the driver.
            let shared_now = SHARED.lock().unwrap_or_else(|e| e.into_inner()).len();
            let card_now = CARD.lock().unwrap_or_else(|e| e.into_inner()).len();
            if shared_now <= shared && card_now <= card {
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_full_card_store_needs_no_refill_budget_query() {
        let reads = std::cell::Cell::new(0);
        let room = |enough| {
            reads.set(reads.get() + 1);
            enough
        };
        for _ in 0..50 {
            assert!(!wants_card_buffer(true, 512, 512, || room(true)));
            assert!(!wants_card_buffer(true, 512, 64, || room(true)));
            assert!(!wants_card_buffer(false, 511, 512, || room(true)));
        }
        assert_eq!(reads.get(), 0);
        // A take or a higher goal makes admission consult the current budget again.
        assert!(!wants_card_buffer(true, 511, 512, || room(false)));
        assert!(wants_card_buffer(true, 511, 512, || room(true)));
        assert_eq!(reads.get(), 2);
    }

    #[test]
    fn ram_pressure_has_hysteresis() {
        assert!(ram_pressure(false, GIB, 4 * GIB));
        assert!(ram_pressure(false, 4 * GIB, GIB - 1));
        assert!(ram_pressure(true, 2 * GIB, 3 * GIB));
        assert!(!ram_pressure(true, 3 * GIB, 2 * GIB));
        assert!(!ram_pressure(false, 2 * GIB, GIB));
    }

    #[test]
    fn shared_reserve_tracks_physical_and_nonlocal_pressure_independently() {
        let mut store = SharedReserve::default();
        let mib = 1 << 20;
        for (usage, free, allows) in [
            (79, 4 * GIB, true), (85, 4 * GIB, false),
            (80, 4 * GIB, false), (75, 4 * GIB, false), (74, 4 * GIB, true),
            (72, GIB, false), (72, 2 * GIB, false), (72, 3 * GIB, true),
        ] {
            // Local is full throughout. It cannot close the shared lane.
            store.sample(Some([4 * GIB, 4 * GIB, 100 * mib, usage * mib]), Some(free));
            assert_eq!(store.allows(), allows);
        }
        store.sample(Some([4 * GIB, 0, 100 * mib, 95 * mib]), None);
        store.sample(None, None);
        assert!(!store.allows(), "a missing sample cannot clear observed pressure");
        store.sample(Some([4 * GIB, 0, 0, 0]), Some(4 * GIB));
        assert!(store.allows(), "no separate NonLocal segment on UMA");
        store.sample(None, Some(GIB));
        assert!(!store.allows(), "low physical RAM still applies on UMA");
        store.sample(Some([4 * GIB, 0, 0, SIZE]), Some(4 * GIB));
        assert!(!store.allows(), "zero budget with outstanding usage");
    }

    #[test]
    fn shared_reserve_accounts_for_growth_between_samples() {
        let mut store = SharedReserve::default();
        let budget = 100 * SIZE;
        store.sample(Some([0, 0, budget, 78 * SIZE]), Some(8 * GIB));
        for _ in 0..2 {
            assert!(store.allows());
            store.allocated();
        }
        assert!(!store.allows());
        store.sample(None, None);
        assert!(!store.allows());
        // Exhausting this worker's allowance doesn't trigger a trim/reload cycle.
        assert!(!store.pressured());
        store.sample(Some([0, 0, budget, 80 * SIZE - SIZE + 1]), None);
        assert!(!store.allows(), "the entire next resource must fit");
        store.sample(Some([0, 0, budget, 79 * SIZE]), Some(2 * GIB + SIZE - 1));
        assert!(!store.allows(), "leave the physical RAM floor intact");
        store.sample(None, Some(8 * GIB));
        assert!(store.allows());
        store.sample(Some([0, 0, u64::MAX, u64::MAX]), None);
        assert!(store.pressured());
    }

    #[test]
    fn shared_reserve_reclaims_in_batches_without_touching_issued_buffers() {
        let owner = std::sync::Arc::new(());
        let shared = Mutex::new(vec![owner.clone(); 2 * SHARED_TRIM_BATCH + 1]);
        let issued = shared.lock().unwrap().pop().unwrap();
        for count in [SHARED_TRIM_BATCH, SHARED_TRIM_BATCH, 0] {
            assert_eq!(trim_idle_batch(&shared, 0, SHARED_TRIM_BATCH), count);
        }
        assert_eq!(std::sync::Arc::strong_count(&owner), 2);
        drop(issued);
        assert_eq!(std::sync::Arc::strong_count(&owner), 1);
    }

    #[test]
    fn card_pressure_has_hysteresis() {
        assert!(card_pressure(false, 1000, 800));
        assert!(card_pressure(true, 1000, 700));
        assert!(!card_pressure(true, 1000, 649));
        assert!(card_pressure(false, 0, 0));
    }

    #[test]
    fn the_card_store_keeps_twice_the_busiest_second_between_its_floor_and_its_most() {
        // Nothing taken: the floor.
        assert_eq!(card_keep(64, &[], 1024), 64);
        assert_eq!(card_keep(64, &[0, 0, 0], 1024), 64);
        // Twice the busiest of the seconds looked at.
        assert_eq!(card_keep(64, &[10, 200, 35], 1024), 400);
        // Never past the most kept, unless the floor asks for more.
        assert_eq!(card_keep(64, &[900], 1024), 1024);
        assert_eq!(card_keep(2048, &[900], 1024), 2048);
        assert_eq!(card_keep(0, &[usize::MAX], 1024), 1024);
    }

    #[test]
    fn only_idle_pool_is_trimmed() {
        let pool = Mutex::new(vec![1, 2, 3]);
        trim_idle(&pool, 1);
        assert_eq!(*pool.lock().unwrap(), vec![1]);
        trim_idle(&pool, 0);
        assert!(pool.lock().unwrap().is_empty());
    }

    #[test]
    fn full_stores_release_only_unissued_buffers_when_commit_turns_critical() {
        let owner = std::sync::Arc::new(());
        let shared = Mutex::new(vec![owner.clone(); 512]);
        let card = Mutex::new(vec![owner.clone(); 512]);
        let borrowed = card.lock().unwrap().pop().unwrap();
        card.lock().unwrap().push(owner.clone());
        let start = Instant::now();
        let mut checked = None;
        assert!(!trim_on_critical(&shared, &card, false, &mut checked, start, || false));
        assert!(!trim_on_critical(&shared, &card, false, &mut checked, start, || panic!("idle poll repeated")));
        assert_eq!(shared.lock().unwrap().len(), 512);
        assert_eq!(card.lock().unwrap().len(), 512);

        let due = start + PRESSURE_PAUSE;
        assert!(trim_on_critical(&shared, &card, false, &mut checked, due, || true));
        assert!(shared.lock().unwrap().is_empty());
        assert!(card.lock().unwrap().is_empty());
        assert_eq!(std::sync::Arc::strong_count(&owner), 2);
        drop(borrowed);
        assert_eq!(std::sync::Arc::strong_count(&owner), 1);
        // A refill checks immediately, even within the idle sampling interval.
        assert!(trim_on_critical(&shared, &card, true, &mut checked, due, || true));
        assert!(!trim_on_critical(&shared, &card, true, &mut checked, due, || false));
    }
}

#[cfg(test)]
mod card_tests {
    use super::*;

    #[test]
    fn card_if_ready_stays_inert_without_starting_ahead_thread() {
        if !CARD_WANTED.load(Ordering::Relaxed) {
            assert!(card_if_ready().is_none());
            assert!(!CARD_WANTED.load(Ordering::Relaxed));
        }
    }
}

#[cfg(test)]
mod retry_tests {
    use super::*;

    #[test]
    fn failed_refills_are_rate_limited_and_success_clears_the_gate() {
        let start = Instant::now();
        let mut gate = RetryGate::default();
        let mut calls = 0;
        // Deterministic virtual time; no sleeps or GPU needed.
        for ms in 0..1000 {
            let now = start + Duration::from_millis(ms);
            if gate.ready(true, now) {
                calls += 1;
                gate.completed(now, false);
            }
        }
        assert_eq!(calls, 20);
        let now = start + Duration::from_secs(1);
        assert!(gate.ready(true, now));
        gate.completed(now, true);
        assert!(gate.ready(true, now));
        assert!(!gate.ready(false, now));
    }

    #[test]
    fn failing_one_refill_lane_does_not_throttle_the_other() {
        let start = Instant::now();
        let mut shared = RetryGate::default();
        let mut card = RetryGate::default();
        shared.completed(start, false);
        let before = start + RETRY_DELAY - Duration::from_millis(1);
        assert!(!shared.ready(true, before));
        for _ in 0..400 {
            assert!(card.ready(true, before));
            card.completed(before, true);
        }
        assert!(shared.ready(true, start + RETRY_DELAY));
        card.completed(start + RETRY_DELAY, false);
        assert!(!card.ready(true, start + RETRY_DELAY));
        assert!(shared.ready(true, start + RETRY_DELAY));
    }
}
