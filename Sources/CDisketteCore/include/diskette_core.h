#ifndef DISKETTE_CORE_H
#define DISKETTE_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum : uint8_t {
    DISKETTE_METRIC_FINDER = 0,
    DISKETTE_METRIC_STRICT = 1
} DiskMetricModeC;

typedef enum : uint8_t {
    DISKETTE_PRESSURE_NORMAL = 0,
    DISKETTE_PRESSURE_SOFT_WARNING = 1,
    DISKETTE_PRESSURE_HARD_WARNING = 2
} DiskPressureLevelC;

typedef enum : uint8_t {
    DISKETTE_ALERT_NONE = 0,
    DISKETTE_ALERT_SOFT_WARNING = 1,
    DISKETTE_ALERT_HARD_WARNING = 2
} AlertTriggerC;

typedef struct {
    uint8_t soft_percent;
    uint8_t hard_percent;
} ThresholdConfigC;

typedef struct {
    uint64_t total_bytes;
    uint64_t strict_available_bytes;
    uint64_t finder_available_bytes;
    uint64_t purgeable_bytes;
    uint64_t strict_used_bytes;
    uint64_t finder_used_bytes;
    double strict_used_ratio;
    double finder_used_ratio;
    uint8_t strict_used_percent;
    uint8_t finder_used_percent;
    DiskPressureLevelC strict_level;
    DiskPressureLevelC finder_level;
    bool ok;
} DiskSnapshotC;

typedef struct {
    uint32_t user;
    uint32_t system;
    uint32_t idle;
    uint32_t nice;
    bool ok;
} CpuTicksC;

typedef struct {
    uint8_t soft_percent;
    uint8_t hard_percent;
    uint64_t cooldown_seconds;
    uint8_t hysteresis_percent;
} AlertPolicyC;

typedef struct {
    bool soft_armed;
    bool hard_armed;
    bool has_last_soft;
    uint64_t last_soft_timestamp_secs;
    bool has_last_hard;
    uint64_t last_hard_timestamp_secs;
} AlertStateC;

typedef struct {
    char *path;
    char *name;
    bool read_only;
} DisketteVolumeInfoC;

typedef struct {
    DisketteVolumeInfoC *items;
    size_t len;
    size_t cap;
} DisketteVolumeListC;

DiskSnapshotC diskette_read_snapshot(const char *path, ThresholdConfigC thresholds);

DiskSnapshotC diskette_compute_snapshot(
    uint64_t total_bytes,
    uint64_t strict_available_bytes,
    uint64_t finder_available_bytes,
    ThresholdConfigC thresholds
);

uint8_t diskette_snapshot_percent(DiskSnapshotC snapshot, DiskMetricModeC mode);

double diskette_snapshot_ratio(DiskSnapshotC snapshot, DiskMetricModeC mode);

DiskPressureLevelC diskette_snapshot_level(DiskSnapshotC snapshot, DiskMetricModeC mode);

ThresholdConfigC diskette_normalize_thresholds(ThresholdConfigC thresholds);

CpuTicksC diskette_read_cpu_ticks(void);

double diskette_compute_cpu_utilization(CpuTicksC previous, CpuTicksC current);

uint64_t diskette_compute_poll_interval_seconds(double cpu_load);

AlertStateC diskette_alert_state_new(void);

AlertTriggerC diskette_evaluate_alert(
    AlertStateC *state,
    uint8_t used_percent,
    uint64_t now_secs,
    AlertPolicyC policy
);

DisketteVolumeListC diskette_list_volumes(void);

void diskette_free_volumes(DisketteVolumeListC list);

#ifdef __cplusplus
}
#endif

#endif
