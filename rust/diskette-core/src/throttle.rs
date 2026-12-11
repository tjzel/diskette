pub const BASE_POLL_INTERVAL_SECONDS: u64 = 60;
pub const MAX_POLL_INTERVAL_SECONDS: u64 = 600;
pub const CPU_THROTTLE_BASELINE: f64 = 0.20;

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CpuTicks {
    pub user: u32,
    pub system: u32,
    pub idle: u32,
    pub nice: u32,
    pub ok: bool,
}

impl CpuTicks {
    pub fn empty_error() -> Self {
        Self {
            user: 0,
            system: 0,
            idle: 0,
            nice: 0,
            ok: false,
        }
    }
}

pub fn compute_cpu_utilization(previous: CpuTicks, current: CpuTicks) -> f64 {
    if !previous.ok || !current.ok {
        return 0.0;
    }

    let delta_user = current.user.wrapping_sub(previous.user) as u64;
    let delta_system = current.system.wrapping_sub(previous.system) as u64;
    let delta_idle = current.idle.wrapping_sub(previous.idle) as u64;
    let delta_nice = current.nice.wrapping_sub(previous.nice) as u64;

    let delta_active = delta_user + delta_system + delta_nice;
    let delta_total = delta_active + delta_idle;
    if delta_total == 0 {
        return 0.0;
    }

    (delta_active as f64 / delta_total as f64).clamp(0.0, 1.0)
}

pub fn compute_poll_interval_seconds(cpu_load: f64) -> u64 {
    if !cpu_load.is_finite() || cpu_load <= CPU_THROTTLE_BASELINE {
        return BASE_POLL_INTERVAL_SECONDS;
    }

    let progress = ((cpu_load - CPU_THROTTLE_BASELINE) / (1.0 - CPU_THROTTLE_BASELINE)).clamp(0.0, 1.0);
    let span = (MAX_POLL_INTERVAL_SECONDS - BASE_POLL_INTERVAL_SECONDS) as f64;
    (BASE_POLL_INTERVAL_SECONDS as f64 + span * progress).round() as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn holds_base_interval_up_to_twenty_percent_cpu() {
        assert_eq!(compute_poll_interval_seconds(0.0), 60);
        assert_eq!(compute_poll_interval_seconds(0.10), 60);
        assert_eq!(compute_poll_interval_seconds(0.20), 60);
        assert_eq!(compute_poll_interval_seconds(-0.5), 60);
        assert_eq!(compute_poll_interval_seconds(f64::NAN), 60);
    }

    #[test]
    fn ramps_linearly_from_twenty_to_hundred_percent_cpu() {
        assert_eq!(compute_poll_interval_seconds(0.40), 195);
        assert_eq!(compute_poll_interval_seconds(0.60), 330);
        assert_eq!(compute_poll_interval_seconds(0.80), 465);
        assert_eq!(compute_poll_interval_seconds(1.00), 600);
        assert_eq!(compute_poll_interval_seconds(1.50), 600);
    }

    #[test]
    fn computes_cpu_utilization_from_tick_deltas_with_wrapping() {
        let prev = CpuTicks {
            user: u32::MAX - 9,
            system: 100,
            idle: 500,
            nice: 0,
            ok: true,
        };
        let curr = CpuTicks {
            user: 20,
            system: 120,
            idle: 550,
            nice: 0,
            ok: true,
        };

        let load = compute_cpu_utilization(prev, curr);
        assert!((load - 0.5).abs() < 1e-9);
    }

    #[test]
    fn returns_zero_utilization_on_empty_or_failed_ticks() {
        let ticks = CpuTicks {
            user: 10,
            system: 10,
            idle: 10,
            nice: 0,
            ok: true,
        };
        assert_eq!(compute_cpu_utilization(ticks, ticks), 0.0);
        assert_eq!(compute_cpu_utilization(CpuTicks::empty_error(), ticks), 0.0);
    }
}
