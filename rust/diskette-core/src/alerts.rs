use crate::metrics::{DEFAULT_HARD_THRESHOLD_PERCENT, DEFAULT_SOFT_THRESHOLD_PERCENT, ThresholdConfig};

pub const DEFAULT_COOLDOWN_SECONDS: u64 = 1_800;
pub const DEFAULT_HYSTERESIS_PERCENT: u8 = 2;

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AlertTrigger {
    None = 0,
    SoftWarning = 1,
    HardWarning = 2,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AlertPolicy {
    pub soft_percent: u8,
    pub hard_percent: u8,
    pub cooldown_seconds: u64,
    pub hysteresis_percent: u8,
}

impl Default for AlertPolicy {
    fn default() -> Self {
        Self {
            soft_percent: DEFAULT_SOFT_THRESHOLD_PERCENT,
            hard_percent: DEFAULT_HARD_THRESHOLD_PERCENT,
            cooldown_seconds: DEFAULT_COOLDOWN_SECONDS,
            hysteresis_percent: DEFAULT_HYSTERESIS_PERCENT,
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AlertState {
    pub soft_armed: bool,
    pub hard_armed: bool,
    pub has_last_soft: bool,
    pub last_soft_timestamp_secs: u64,
    pub has_last_hard: bool,
    pub last_hard_timestamp_secs: u64,
}

impl Default for AlertState {
    fn default() -> Self {
        Self::new()
    }
}

impl AlertState {
    pub fn new() -> Self {
        Self {
            soft_armed: true,
            hard_armed: true,
            has_last_soft: false,
            last_soft_timestamp_secs: 0,
            has_last_hard: false,
            last_hard_timestamp_secs: 0,
        }
    }
}

pub fn evaluate_alert(
    state: &mut AlertState,
    used_percent: u8,
    now_secs: u64,
    policy: AlertPolicy,
) -> AlertTrigger {
    let thresholds = ThresholdConfig {
        soft_percent: policy.soft_percent,
        hard_percent: policy.hard_percent,
    }
    .normalized();

    let soft_rearm = thresholds.soft_percent.saturating_sub(policy.hysteresis_percent);
    let hard_rearm = thresholds.hard_percent.saturating_sub(policy.hysteresis_percent);

    if used_percent <= soft_rearm {
        state.soft_armed = true;
    }
    if used_percent <= hard_rearm {
        state.hard_armed = true;
    }

    if used_percent >= thresholds.hard_percent {
        if state.hard_armed
            && cooldown_elapsed(
                state.has_last_hard,
                state.last_hard_timestamp_secs,
                now_secs,
                policy.cooldown_seconds,
            )
        {
            state.hard_armed = false;
            state.soft_armed = false;
            state.has_last_hard = true;
            state.last_hard_timestamp_secs = now_secs;
            return AlertTrigger::HardWarning;
        }
        return AlertTrigger::None;
    }

    if used_percent >= thresholds.soft_percent {
        if state.soft_armed
            && cooldown_elapsed(
                state.has_last_soft,
                state.last_soft_timestamp_secs,
                now_secs,
                policy.cooldown_seconds,
            )
        {
            state.soft_armed = false;
            state.has_last_soft = true;
            state.last_soft_timestamp_secs = now_secs;
            return AlertTrigger::SoftWarning;
        }
        return AlertTrigger::None;
    }

    AlertTrigger::None
}

fn cooldown_elapsed(has_last: bool, last_secs: u64, now_secs: u64, cooldown_secs: u64) -> bool {
    if !has_last {
        return true;
    }
    now_secs.saturating_sub(last_secs) >= cooldown_secs
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fires_soft_once_and_suppresses_oscillation_until_rearmed_and_cooled_down() {
        let policy = AlertPolicy::default();
        let mut state = AlertState::new();

        assert_eq!(evaluate_alert(&mut state, 79, 100, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 80, 120, policy), AlertTrigger::SoftWarning);
        assert_eq!(evaluate_alert(&mut state, 81, 180, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 79, 240, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 80, 300, policy), AlertTrigger::None);

        assert_eq!(evaluate_alert(&mut state, 78, 400, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 80, 500, policy), AlertTrigger::None);

        assert_eq!(evaluate_alert(&mut state, 78, 1_900, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 80, 1_920, policy), AlertTrigger::SoftWarning);
    }

    #[test]
    fn escalates_immediately_from_soft_to_hard_during_soft_cooldown() {
        let policy = AlertPolicy::default();
        let mut state = AlertState::new();

        assert_eq!(evaluate_alert(&mut state, 82, 100, policy), AlertTrigger::SoftWarning);
        assert_eq!(evaluate_alert(&mut state, 95, 160, policy), AlertTrigger::HardWarning);
        assert_eq!(evaluate_alert(&mut state, 96, 220, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 90, 280, policy), AlertTrigger::None);
    }

    #[test]
    fn does_not_fire_soft_right_after_dropping_from_hard_without_rearm() {
        let policy = AlertPolicy::default();
        let mut state = AlertState::new();

        assert_eq!(evaluate_alert(&mut state, 97, 100, policy), AlertTrigger::HardWarning);
        assert_eq!(evaluate_alert(&mut state, 90, 200, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 75, 2_000, policy), AlertTrigger::None);
        assert_eq!(evaluate_alert(&mut state, 82, 2_100, policy), AlertTrigger::SoftWarning);
    }
}
