use std::ffi::{CStr, c_char, c_int, c_void};
use std::ptr;

use crate::metrics::VolumeCapacity;
use crate::throttle::CpuTicks;

const CF_NUMBER_SINT64_TYPE: isize = 4;
const CF_STRING_ENCODING_UTF8: u32 = 0x0800_0100;
const MNT_RDONLY: u32 = 0x0000_0001;
const MNT_DONTBROWSE: u32 = 0x0010_0000;
const MNT_NOWAIT: c_int = 2;
const HOST_CPU_LOAD_INFO: c_int = 3;
const HOST_CPU_LOAD_INFO_COUNT: u32 = 4;
const KERN_SUCCESS: c_int = 0;

type CFAllocatorRef = *const c_void;
type CFURLRef = *const c_void;
type CFStringRef = *const c_void;
type CFNumberRef = *const c_void;
type CFErrorRef = *const c_void;
type CFTypeRef = *const c_void;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MountedVolume {
    pub path: String,
    pub name: String,
    pub read_only: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct Fsid {
    val: [i32; 2],
}

#[repr(C)]
#[derive(Clone, Copy)]
struct StatFs {
    f_bsize: u32,
    f_iosize: i32,
    f_blocks: u64,
    f_bfree: u64,
    f_bavail: u64,
    f_files: u64,
    f_ffree: u64,
    f_fsid: Fsid,
    f_owner: u32,
    f_type: u32,
    f_flags: u32,
    f_fssubtype: u32,
    f_fstypename: [c_char; 16],
    f_mntonname: [c_char; 1024],
    f_mntfromname: [c_char; 1024],
    f_flags_ext: u32,
    f_reserved: [u32; 7],
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct HostCpuLoadInfo {
    cpu_ticks: [u32; 4],
}

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    static kCFURLVolumeTotalCapacityKey: CFStringRef;
    static kCFURLVolumeAvailableCapacityKey: CFStringRef;
    static kCFURLVolumeAvailableCapacityForImportantUsageKey: CFStringRef;
    static kCFURLVolumeLocalizedNameKey: CFStringRef;

    fn CFURLCreateFromFileSystemRepresentation(
        allocator: CFAllocatorRef,
        buffer: *const u8,
        buf_len: isize,
        is_directory: u8,
    ) -> CFURLRef;

    fn CFURLCopyResourcePropertyForKey(
        url: CFURLRef,
        key: CFStringRef,
        property_value_type_ref_ptr: *mut CFTypeRef,
        error: *mut CFErrorRef,
    ) -> u8;

    fn CFNumberGetValue(number: CFNumberRef, the_type: isize, value_ptr: *mut c_void) -> u8;

    fn CFStringGetCString(
        the_string: CFStringRef,
        buffer: *mut c_char,
        buffer_size: isize,
        encoding: u32,
    ) -> u8;

    fn CFRelease(cf: CFTypeRef);
}

unsafe extern "C" {
    #[cfg_attr(target_arch = "x86_64", link_name = "getfsstat$INODE64")]
    fn getfsstat(buf: *mut StatFs, bufsize: c_int, flags: c_int) -> c_int;

    fn mach_host_self() -> u32;

    fn host_statistics(
        host_priv: u32,
        flavor: c_int,
        host_info_out: *mut c_int,
        host_info_out_cnt: *mut u32,
    ) -> c_int;
}

pub fn read_volume_capacity(path: &str) -> Option<VolumeCapacity> {
    if path.is_empty() {
        return None;
    }

    let url = create_file_url(path)?;
    let total_bytes = unsafe { read_capacity_key(url.as_ptr(), kCFURLVolumeTotalCapacityKey) }?;
    let strict_available_bytes =
        unsafe { read_capacity_key(url.as_ptr(), kCFURLVolumeAvailableCapacityKey) }?;
    let finder_available_bytes = unsafe {
        read_capacity_key(
            url.as_ptr(),
            kCFURLVolumeAvailableCapacityForImportantUsageKey,
        )
    }
    .unwrap_or(strict_available_bytes);

    Some(VolumeCapacity {
        total_bytes,
        strict_available_bytes,
        finder_available_bytes,
    })
}

pub fn list_mounted_volumes() -> Vec<MountedVolume> {
    let count = unsafe { getfsstat(ptr::null_mut(), 0, MNT_NOWAIT) };
    if count <= 0 {
        return Vec::new();
    }

    let capacity = count as usize + 8;
    let mut entries: Vec<StatFs> = vec![unsafe { std::mem::zeroed() }; capacity];
    let byte_len = (capacity * std::mem::size_of::<StatFs>()) as c_int;
    let written = unsafe { getfsstat(entries.as_mut_ptr(), byte_len, MNT_NOWAIT) };
    if written <= 0 {
        return Vec::new();
    }

    let mut volumes = Vec::new();
    for entry in entries.into_iter().take(written as usize) {
        if (entry.f_flags & MNT_DONTBROWSE) != 0 {
            continue;
        }

        let path = c_char_array_to_string(&entry.f_mntonname);
        if path.is_empty() {
            continue;
        }

        let name = read_volume_name(&path).unwrap_or_else(|| fallback_volume_name(&path));
        volumes.push(MountedVolume {
            path,
            name,
            read_only: (entry.f_flags & MNT_RDONLY) != 0,
        });
    }

    volumes.sort_by(|a, b| match (a.path == "/", b.path == "/") {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => a.name.to_lowercase().cmp(&b.name.to_lowercase()),
    });

    volumes
}

pub fn read_host_cpu_ticks() -> CpuTicks {
    let mut info = HostCpuLoadInfo::default();
    let mut count = HOST_CPU_LOAD_INFO_COUNT;
    let status = unsafe {
        host_statistics(
            mach_host_self(),
            HOST_CPU_LOAD_INFO,
            (&mut info as *mut HostCpuLoadInfo).cast::<c_int>(),
            &mut count,
        )
    };

    if status != KERN_SUCCESS {
        return CpuTicks::empty_error();
    }

    CpuTicks {
        user: info.cpu_ticks[0],
        system: info.cpu_ticks[1],
        idle: info.cpu_ticks[2],
        nice: info.cpu_ticks[3],
        ok: true,
    }
}

fn read_volume_name(path: &str) -> Option<String> {
    let url = create_file_url(path)?;
    let mut value_ref: CFTypeRef = ptr::null();
    let mut error_ref: CFErrorRef = ptr::null();

    let ok = unsafe {
        CFURLCopyResourcePropertyForKey(
            url.as_ptr(),
            kCFURLVolumeLocalizedNameKey,
            &mut value_ref,
            &mut error_ref,
        )
    };
    let _error_guard = OwnedCFRef::new(error_ref);
    let value_guard = OwnedCFRef::new(value_ref)?;
    if ok == 0 {
        return None;
    }

    let mut buffer = [0 as c_char; 512];
    let converted = unsafe {
        CFStringGetCString(
            value_guard.as_ptr(),
            buffer.as_mut_ptr(),
            buffer.len() as isize,
            CF_STRING_ENCODING_UTF8,
        )
    };
    if converted == 0 {
        return None;
    }

    let value = c_char_array_to_string(&buffer);
    if value.is_empty() { None } else { Some(value) }
}

fn fallback_volume_name(path: &str) -> String {
    if path == "/" {
        return String::from("Macintosh HD");
    }
    path.rsplit('/').next().unwrap_or(path).to_string()
}

fn create_file_url(path: &str) -> Option<OwnedCFRef> {
    let bytes = path.as_bytes();
    let raw = unsafe {
        CFURLCreateFromFileSystemRepresentation(
            ptr::null(),
            bytes.as_ptr(),
            bytes.len() as isize,
            1,
        )
    };
    OwnedCFRef::new(raw)
}

unsafe fn read_capacity_key(url: CFURLRef, key: CFStringRef) -> Option<u64> {
    let mut value_ref: CFTypeRef = ptr::null();
    let mut error_ref: CFErrorRef = ptr::null();

    let ok = unsafe { CFURLCopyResourcePropertyForKey(url, key, &mut value_ref, &mut error_ref) };
    let _error_guard = OwnedCFRef::new(error_ref);
    let value_guard = OwnedCFRef::new(value_ref)?;

    if ok == 0 {
        return None;
    }

    let mut value: i64 = 0;
    let converted = unsafe {
        CFNumberGetValue(
            value_guard.as_ptr(),
            CF_NUMBER_SINT64_TYPE,
            (&mut value as *mut i64).cast::<c_void>(),
        )
    };

    if converted == 0 || value < 0 {
        return None;
    }

    Some(value as u64)
}

fn c_char_array_to_string(buffer: &[c_char]) -> String {
    let nul_pos = buffer.iter().position(|&b| b == 0).unwrap_or(buffer.len());
    let bytes: Vec<u8> = buffer[..nul_pos].iter().map(|&b| b as u8).collect();
    if let Ok(cstr) = CStr::from_bytes_until_nul(&[bytes.as_slice(), &[0]].concat()) {
        cstr.to_string_lossy().into_owned()
    } else {
        String::from_utf8_lossy(&bytes).into_owned()
    }
}

struct OwnedCFRef(CFTypeRef);

impl OwnedCFRef {
    fn new(ptr: CFTypeRef) -> Option<Self> {
        if ptr.is_null() {
            None
        } else {
            Some(Self(ptr))
        }
    }

    fn as_ptr(&self) -> CFTypeRef {
        self.0
    }
}

impl Drop for OwnedCFRef {
    fn drop(&mut self) {
        unsafe {
            CFRelease(self.0);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_root_volume_capacity_from_macos() {
        let capacity = read_volume_capacity("/").expect("root volume capacity should be readable");
        assert!(capacity.total_bytes > 0);
        assert!(capacity.strict_available_bytes <= capacity.total_bytes);
        assert!(capacity.finder_available_bytes <= capacity.total_bytes);
    }

    #[test]
    fn lists_root_volume_and_filters_internal_mounts() {
        let volumes = list_mounted_volumes();
        assert!(!volumes.is_empty());
        assert_eq!(volumes[0].path, "/");
        assert!(!volumes[0].name.is_empty());
        assert!(!volumes.iter().any(|v| v.path == "/System/Volumes/VM"));
        assert!(!volumes.iter().any(|v| v.path == "/dev"));
    }

    #[test]
    fn reads_host_cpu_ticks_from_mach() {
        let ticks = read_host_cpu_ticks();
        assert!(ticks.ok);
        let total = ticks.user as u64 + ticks.system as u64 + ticks.idle as u64 + ticks.nice as u64;
        assert!(total > 0);
    }

    #[test]
    fn returns_none_for_invalid_path() {
        assert!(read_volume_capacity("").is_none());
        assert!(read_volume_capacity("/nonexistent-diskette-volume-path").is_none());
    }
}
