use std::ffi::{CStr, CString, c_char};
use std::ptr;

use crate::alerts::{AlertPolicy, AlertState, AlertTrigger, evaluate_alert};
use crate::metrics::{
    DiskMetricMode, DiskPressureLevel, DiskSnapshot, ThresholdConfig, VolumeCapacity,
    compute_snapshot,
};
use crate::platform::{list_mounted_volumes, read_host_cpu_ticks};
use crate::read_disk_snapshot;
use crate::throttle::{CpuTicks, compute_cpu_utilization, compute_poll_interval_seconds};

#[repr(C)]
pub struct DisketteVolumeInfo {
    pub path: *mut c_char,
    pub name: *mut c_char,
    pub read_only: bool,
}

#[repr(C)]
pub struct DisketteVolumeList {
    pub items: *mut DisketteVolumeInfo,
    pub len: usize,
    pub cap: usize,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn diskette_read_snapshot(
    path: *const c_char,
    thresholds: ThresholdConfig,
) -> DiskSnapshot {
    if path.is_null() {
        return DiskSnapshot::empty_error();
    }

    let path_str = match unsafe { CStr::from_ptr(path) }.to_str() {
        Ok(value) => value,
        Err(_) => return DiskSnapshot::empty_error(),
    };

    read_disk_snapshot(path_str, thresholds)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_compute_snapshot(
    total_bytes: u64,
    strict_available_bytes: u64,
    finder_available_bytes: u64,
    thresholds: ThresholdConfig,
) -> DiskSnapshot {
    compute_snapshot(
        VolumeCapacity {
            total_bytes,
            strict_available_bytes,
            finder_available_bytes,
        },
        thresholds,
    )
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_snapshot_percent(snapshot: DiskSnapshot, mode: DiskMetricMode) -> u8 {
    snapshot.used_percent(mode)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_snapshot_ratio(snapshot: DiskSnapshot, mode: DiskMetricMode) -> f64 {
    snapshot.used_ratio(mode)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_snapshot_level(
    snapshot: DiskSnapshot,
    mode: DiskMetricMode,
) -> DiskPressureLevel {
    snapshot.pressure_level(mode)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_normalize_thresholds(thresholds: ThresholdConfig) -> ThresholdConfig {
    thresholds.normalized()
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_read_cpu_ticks() -> CpuTicks {
    read_host_cpu_ticks()
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_compute_cpu_utilization(previous: CpuTicks, current: CpuTicks) -> f64 {
    compute_cpu_utilization(previous, current)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_compute_poll_interval_seconds(cpu_load: f64) -> u64 {
    compute_poll_interval_seconds(cpu_load)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_alert_state_new() -> AlertState {
    AlertState::new()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn diskette_evaluate_alert(
    state: *mut AlertState,
    used_percent: u8,
    now_secs: u64,
    policy: AlertPolicy,
) -> AlertTrigger {
    if state.is_null() {
        return AlertTrigger::None;
    }
    evaluate_alert(unsafe { &mut *state }, used_percent, now_secs, policy)
}

#[unsafe(no_mangle)]
pub extern "C" fn diskette_list_volumes() -> DisketteVolumeList {
    let volumes = list_mounted_volumes();
    let mut items = Vec::with_capacity(volumes.len());

    for volume in volumes {
        let path = CString::new(volume.path).unwrap_or_default().into_raw();
        let name = CString::new(volume.name).unwrap_or_default().into_raw();
        items.push(DisketteVolumeInfo {
            path,
            name,
            read_only: volume.read_only,
        });
    }

    let len = items.len();
    let cap = items.capacity();
    let ptr = if items.is_empty() {
        ptr::null_mut()
    } else {
        let raw = items.as_mut_ptr();
        std::mem::forget(items);
        raw
    };

    DisketteVolumeList {
        items: ptr,
        len,
        cap,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn diskette_free_volumes(list: DisketteVolumeList) {
    if list.items.is_null() || list.cap == 0 {
        return;
    }

    let items = unsafe { Vec::from_raw_parts(list.items, list.len, list.cap) };
    for item in items {
        if !item.path.is_null() {
            let _ = unsafe { CString::from_raw(item.path) };
        }
        if !item.name.is_null() {
            let _ = unsafe { CString::from_raw(item.name) };
        }
    }
}
