pub mod alerts;
pub mod ffi;
pub mod metrics;
pub mod platform;
pub mod throttle;

pub use alerts::{AlertPolicy, AlertState, AlertTrigger, evaluate_alert};
pub use metrics::{
    DEFAULT_HARD_THRESHOLD_PERCENT, DEFAULT_SOFT_THRESHOLD_PERCENT, DiskMetricMode,
    DiskPressureLevel, DiskSnapshot, ThresholdConfig, VolumeCapacity, compute_snapshot,
};
pub use platform::{MountedVolume, list_mounted_volumes, read_host_cpu_ticks};
pub use throttle::{
    BASE_POLL_INTERVAL_SECONDS, CPU_THROTTLE_BASELINE, CpuTicks, MAX_POLL_INTERVAL_SECONDS,
    compute_cpu_utilization, compute_poll_interval_seconds,
};

pub fn read_disk_snapshot(path: &str, thresholds: ThresholdConfig) -> DiskSnapshot {
    match platform::read_volume_capacity(path) {
        Some(capacity) => compute_snapshot(capacity, thresholds),
        None => DiskSnapshot::empty_error(),
    }
}
