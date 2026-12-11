pub const DEFAULT_SOFT_THRESHOLD_PERCENT: u8 = 80;
pub const DEFAULT_HARD_THRESHOLD_PERCENT: u8 = 95;

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiskMetricMode {
    Finder = 0,
    Strict = 1,
}

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiskPressureLevel {
    Normal = 0,
    SoftWarning = 1,
    HardWarning = 2,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ThresholdConfig {
    pub soft_percent: u8,
    pub hard_percent: u8,
}

impl Default for ThresholdConfig {
    fn default() -> Self {
        Self {
            soft_percent: DEFAULT_SOFT_THRESHOLD_PERCENT,
            hard_percent: DEFAULT_HARD_THRESHOLD_PERCENT,
        }
    }
}

impl ThresholdConfig {
    pub fn normalized(self) -> Self {
        let hard = self.hard_percent.clamp(2, 99);
        let soft = self.soft_percent.clamp(1, hard - 1);
        Self {
            soft_percent: soft,
            hard_percent: hard,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VolumeCapacity {
    pub total_bytes: u64,
    pub strict_available_bytes: u64,
    pub finder_available_bytes: u64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct DiskSnapshot {
    pub total_bytes: u64,
    pub strict_available_bytes: u64,
    pub finder_available_bytes: u64,
    pub purgeable_bytes: u64,
    pub strict_used_bytes: u64,
    pub finder_used_bytes: u64,
    pub strict_used_ratio: f64,
    pub finder_used_ratio: f64,
    pub strict_used_percent: u8,
    pub finder_used_percent: u8,
    pub strict_level: DiskPressureLevel,
    pub finder_level: DiskPressureLevel,
    pub ok: bool,
}

impl DiskSnapshot {
    pub fn empty_error() -> Self {
        Self {
            total_bytes: 0,
            strict_available_bytes: 0,
            finder_available_bytes: 0,
            purgeable_bytes: 0,
            strict_used_bytes: 0,
            finder_used_bytes: 0,
            strict_used_ratio: 0.0,
            finder_used_ratio: 0.0,
            strict_used_percent: 0,
            finder_used_percent: 0,
            strict_level: DiskPressureLevel::Normal,
            finder_level: DiskPressureLevel::Normal,
            ok: false,
        }
    }

    pub fn used_percent(&self, mode: DiskMetricMode) -> u8 {
        match mode {
            DiskMetricMode::Finder => self.finder_used_percent,
            DiskMetricMode::Strict => self.strict_used_percent,
        }
    }

    pub fn used_ratio(&self, mode: DiskMetricMode) -> f64 {
        match mode {
            DiskMetricMode::Finder => self.finder_used_ratio,
            DiskMetricMode::Strict => self.strict_used_ratio,
        }
    }

    pub fn pressure_level(&self, mode: DiskMetricMode) -> DiskPressureLevel {
        match mode {
            DiskMetricMode::Finder => self.finder_level,
            DiskMetricMode::Strict => self.strict_level,
        }
    }
}

pub fn compute_snapshot(capacity: VolumeCapacity, thresholds: ThresholdConfig) -> DiskSnapshot {
    let normalized = thresholds.normalized();
    let total = capacity.total_bytes;
    let strict_available = capacity.strict_available_bytes.min(total);
    let finder_available = capacity.finder_available_bytes.min(total);
    let purgeable = finder_available.saturating_sub(strict_available);
    let strict_used = total.saturating_sub(strict_available);
    let finder_used = total.saturating_sub(finder_available);

    let strict_ratio = compute_ratio(strict_used, total);
    let finder_ratio = compute_ratio(finder_used, total);
    let strict_percent = ratio_to_percent(strict_ratio);
    let finder_percent = ratio_to_percent(finder_ratio);

    DiskSnapshot {
        total_bytes: total,
        strict_available_bytes: strict_available,
        finder_available_bytes: finder_available,
        purgeable_bytes: purgeable,
        strict_used_bytes: strict_used,
        finder_used_bytes: finder_used,
        strict_used_ratio: strict_ratio,
        finder_used_ratio: finder_ratio,
        strict_used_percent: strict_percent,
        finder_used_percent: finder_percent,
        strict_level: classify_pressure(strict_percent, normalized),
        finder_level: classify_pressure(finder_percent, normalized),
        ok: true,
    }
}

pub fn classify_pressure(used_percent: u8, thresholds: ThresholdConfig) -> DiskPressureLevel {
    let normalized = thresholds.normalized();
    if used_percent >= normalized.hard_percent {
        DiskPressureLevel::HardWarning
    } else if used_percent >= normalized.soft_percent {
        DiskPressureLevel::SoftWarning
    } else {
        DiskPressureLevel::Normal
    }
}

fn compute_ratio(used: u64, total: u64) -> f64 {
    if total == 0 {
        return 0.0;
    }
    (used as f64 / total as f64).clamp(0.0, 1.0)
}

fn ratio_to_percent(ratio: f64) -> u8 {
    (ratio * 100.0).round().clamp(0.0, 100.0) as u8
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_finder_and_strict_metrics_with_purgeable_space() {
        let snapshot = compute_snapshot(
            VolumeCapacity {
                total_bytes: 1_000,
                strict_available_bytes: 200,
                finder_available_bytes: 350,
            },
            ThresholdConfig::default(),
        );

        assert!(snapshot.ok);
        assert_eq!(snapshot.total_bytes, 1_000);
        assert_eq!(snapshot.strict_available_bytes, 200);
        assert_eq!(snapshot.finder_available_bytes, 350);
        assert_eq!(snapshot.purgeable_bytes, 150);
        assert_eq!(snapshot.strict_used_bytes, 800);
        assert_eq!(snapshot.finder_used_bytes, 650);
        assert_eq!(snapshot.strict_used_percent, 80);
        assert_eq!(snapshot.finder_used_percent, 65);
        assert_eq!(snapshot.strict_level, DiskPressureLevel::SoftWarning);
        assert_eq!(snapshot.finder_level, DiskPressureLevel::Normal);
        assert_eq!(snapshot.used_percent(DiskMetricMode::Finder), 65);
        assert_eq!(snapshot.used_percent(DiskMetricMode::Strict), 80);
    }

    #[test]
    fn handles_zero_total_capacity_without_nan() {
        let snapshot = compute_snapshot(
            VolumeCapacity {
                total_bytes: 0,
                strict_available_bytes: 0,
                finder_available_bytes: 0,
            },
            ThresholdConfig::default(),
        );

        assert!(snapshot.ok);
        assert_eq!(snapshot.strict_used_ratio, 0.0);
        assert_eq!(snapshot.finder_used_ratio, 0.0);
        assert_eq!(snapshot.strict_used_percent, 0);
        assert_eq!(snapshot.finder_used_percent, 0);
        assert_eq!(snapshot.purgeable_bytes, 0);
    }

    #[test]
    fn clamps_available_exceeding_total() {
        let snapshot = compute_snapshot(
            VolumeCapacity {
                total_bytes: 500,
                strict_available_bytes: 700,
                finder_available_bytes: 900,
            },
            ThresholdConfig::default(),
        );

        assert_eq!(snapshot.strict_available_bytes, 500);
        assert_eq!(snapshot.finder_available_bytes, 500);
        assert_eq!(snapshot.strict_used_bytes, 0);
        assert_eq!(snapshot.finder_used_bytes, 0);
        assert_eq!(snapshot.purgeable_bytes, 0);
        assert_eq!(snapshot.strict_used_percent, 0);
    }

    #[test]
    fn saturates_purgeable_when_strict_exceeds_finder() {
        let snapshot = compute_snapshot(
            VolumeCapacity {
                total_bytes: 1_000,
                strict_available_bytes: 400,
                finder_available_bytes: 300,
            },
            ThresholdConfig::default(),
        );

        assert_eq!(snapshot.purgeable_bytes, 0);
        assert_eq!(snapshot.strict_used_percent, 60);
        assert_eq!(snapshot.finder_used_percent, 70);
    }

    #[test]
    fn normalizes_invalid_thresholds_and_classifies_custom_bounds() {
        let inverted = ThresholdConfig {
            soft_percent: 96,
            hard_percent: 90,
        }
        .normalized();
        assert_eq!(inverted.soft_percent, 89);
        assert_eq!(inverted.hard_percent, 90);

        let extreme = ThresholdConfig {
            soft_percent: 0,
            hard_percent: 100,
        }
        .normalized();
        assert_eq!(extreme.soft_percent, 1);
        assert_eq!(extreme.hard_percent, 99);

        let defaults = ThresholdConfig::default();
        assert_eq!(classify_pressure(79, defaults), DiskPressureLevel::Normal);
        assert_eq!(classify_pressure(80, defaults), DiskPressureLevel::SoftWarning);
        assert_eq!(classify_pressure(94, defaults), DiskPressureLevel::SoftWarning);
        assert_eq!(classify_pressure(95, defaults), DiskPressureLevel::HardWarning);
    }
}
