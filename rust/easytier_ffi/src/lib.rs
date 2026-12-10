mod config;
mod info;

use std::cell::RefCell;
use std::collections::BTreeMap;
use std::ffi::{c_char, c_int, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

use dashmap::DashMap;
use easytier::common::config::{ConfigFileControl, TomlConfigLoader};
use easytier::instance::factory::{native_instance_manager_with_runtime, NativeInstanceManager};
use once_cell::sync::Lazy;
use tokio::runtime::{Builder, Runtime};
use uuid::Uuid;

use crate::config::build_toml_from_json;
use crate::info::{snapshot_from_running_info, NetworkInfosEnvelope};

struct RuntimeContext {
    runtime: Runtime,
    manager: NativeInstanceManager,
}

impl RuntimeContext {
    fn new() -> Self {
        let mut builder = Builder::new_multi_thread();
        // Keep worker threads compact on mobile (especially iOS NEPacketTunnelProvider 50MB cap).
        #[cfg(any(target_os = "ios", target_os = "android"))]
        builder.worker_threads(2);
        let runtime = builder
            .enable_all()
            .build()
            .expect("tokio runtime for easytier_ffi");
        let manager = native_instance_manager_with_runtime(runtime.handle().clone());
        Self { runtime, manager }
    }
}

static INSTANCE_MAP: Lazy<DashMap<String, Uuid>> = Lazy::new(DashMap::new);
static CTX: Lazy<RuntimeContext> = Lazy::new(RuntimeContext::new);

thread_local! {
    static LAST_ERROR: RefCell<Option<String>> = const { RefCell::new(None) };
}

fn set_last_error(msg: impl Into<String>) {
    LAST_ERROR.with(|slot| {
        *slot.borrow_mut() = Some(msg.into());
    });
}

fn clear_last_error() {
    LAST_ERROR.with(|slot| {
        *slot.borrow_mut() = None;
    });
}

fn into_c_string_ptr(s: String) -> *mut c_char {
    let sanitized = s.replace('\0', " ");
    match CString::new(sanitized) {
        Ok(cs) => cs.into_raw(),
        Err(_) => ptr::null_mut(),
    }
}

unsafe fn read_c_str(ptr: *const c_char, arg_name: &str) -> Result<String, String> {
    if ptr.is_null() {
        return Err(format!("{arg_name} is null"));
    }
    Ok(CStr::from_ptr(ptr).to_string_lossy().into_owned())
}

unsafe fn read_optional_c_str(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    let s = CStr::from_ptr(ptr).to_string_lossy().into_owned();
    if s.trim().is_empty() {
        None
    } else {
        Some(s)
    }
}

fn run_status_call<F>(f: F) -> i32
where
    F: FnOnce() -> Result<(), String>,
{
    clear_last_error();
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(())) => 0,
        Ok(Err(e)) => {
            set_last_error(e);
            -1
        }
        Err(_) => {
            set_last_error("rust panic across FFI boundary");
            -2
        }
    }
}

fn run_string_call<F>(f: F) -> *mut c_char
where
    F: FnOnce() -> Result<String, String>,
{
    clear_last_error();
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(s)) => into_c_string_ptr(s),
        Ok(Err(e)) => {
            set_last_error(e);
            ptr::null_mut()
        }
        Err(_) => {
            set_last_error("rust panic across FFI boundary");
            ptr::null_mut()
        }
    }
}

/// Free a string previously returned by an `et_*` function.
///
/// # Safety
/// `ptr` must either be NULL or a pointer previously returned by this library and not yet freed.
#[no_mangle]
pub unsafe extern "C" fn et_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    let _ = CString::from_raw(ptr);
}

/// Retrieve the last error message recorded on the calling thread, or NULL if none.
#[no_mangle]
pub extern "C" fn et_last_error() -> *mut c_char {
    LAST_ERROR.with(|slot| match slot.borrow().as_deref() {
        Some(msg) if !msg.is_empty() => into_c_string_ptr(msg.to_string()),
        _ => ptr::null_mut(),
    })
}

/// Return the embedded EasyTier version string.
#[no_mangle]
pub extern "C" fn et_version() -> *mut c_char {
    into_c_string_ptr(easytier::VERSION.to_string())
}

/// Convert WinSSH's EasyTier config JSON to a validated EasyTier TOML string.
///
/// # Safety
/// `config_json` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_build_config_toml(config_json: *const c_char) -> *mut c_char {
    run_string_call(|| {
        let raw = read_c_str(config_json, "config_json")?;
        build_toml_from_json(&raw)
    })
}

/// Validate an EasyTier TOML config string without launching an instance.
///
/// # Safety
/// `config_toml` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_parse_config(config_toml: *const c_char) -> i32 {
    run_status_call(|| {
        let raw = read_c_str(config_toml, "config_toml")?;
        TomlConfigLoader::new_from_str(&raw)
            .map(|_| ())
            .map_err(|e| format!("failed to parse config: {e}"))
    })
}

/// Start (or replace) a named EasyTier network instance.
///
/// # Safety
/// `instance_id` and `config_toml` must be valid NUL-terminated UTF-8 C strings.
#[no_mangle]
pub unsafe extern "C" fn et_start_instance(
    instance_id: *const c_char,
    config_toml: *const c_char,
) -> i32 {
    run_status_call(|| {
        let inst_key = read_c_str(instance_id, "instance_id")?;
        if inst_key.trim().is_empty() {
            return Err("instance_id cannot be empty".to_string());
        }
        let raw_toml = read_c_str(config_toml, "config_toml")?;
        let cfg = TomlConfigLoader::new_from_str(&raw_toml)
            .map_err(|e| format!("failed to parse config: {e}"))?;

        // If an instance with the same ID already exists, remove it before launching the new one.
        if INSTANCE_MAP.contains_key(&inst_key) {
            stop_instance_internal(&inst_key)?;
        }

        let uuid = CTX
            .manager
            .run_network_instance(cfg, ConfigFileControl::STATIC_CONFIG)
            .map_err(|e| format!("failed to start EasyTier instance: {e}"))?;

        INSTANCE_MAP.insert(inst_key, uuid);
        Ok(())
    })
}

fn stop_instance_internal(inst_key: &str) -> Result<(), String> {
    if INSTANCE_MAP.remove(inst_key).is_none() {
        return Ok(());
    }
    let keep_uuids: Vec<Uuid> = INSTANCE_MAP.iter().map(|entry| *entry.value()).collect();
    CTX.runtime
        .block_on(CTX.manager.retain_network_instances(&keep_uuids))
        .map(|_| ())
        .map_err(|e| format!("failed to stop instance '{inst_key}': {e}"))
}

/// Stop a running EasyTier instance by `instance_id`.
///
/// # Safety
/// `instance_id` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_stop_instance(instance_id: *const c_char) -> i32 {
    run_status_call(|| {
        let inst_key = read_c_str(instance_id, "instance_id")?;
        stop_instance_internal(&inst_key)
    })
}

/// Retain only the instance IDs listed in `keep_ids_json` (JSON string array) and stop all others.
/// Passing NULL or empty stops all instances.
///
/// # Safety
/// `keep_ids_json` must be NULL or a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_retain_instances(keep_ids_json: *const c_char) -> i32 {
    run_status_call(|| {
        let keep_names: Vec<String> = match read_optional_c_str(keep_ids_json) {
            None => Vec::new(),
            Some(raw) => serde_json::from_str(&raw)
                .map_err(|e| format!("invalid keep_ids_json array: {e}"))?,
        };

        let keep_uuids: Vec<Uuid> = keep_names
            .iter()
            .filter_map(|k| INSTANCE_MAP.get(k).map(|v| *v.value()))
            .collect();

        CTX.runtime
            .block_on(CTX.manager.retain_network_instances(&keep_uuids))
            .map_err(|e| format!("failed to retain instances: {e}"))?;

        INSTANCE_MAP.retain(|k, _| keep_names.contains(k));
        Ok(())
    })
}

/// Attach an externally created TUN file descriptor (Android VpnService / iOS utun fd) to a
/// running EasyTier instance.
///
/// # Safety
/// `instance_id` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_set_tun_fd(instance_id: *const c_char, fd: c_int) -> i32 {
    run_status_call(|| {
        let inst_key = read_c_str(instance_id, "instance_id")?;
        if fd < 0 {
            return Err(format!("invalid tun fd: {fd}"));
        }
        let uuid = INSTANCE_MAP
            .get(&inst_key)
            .map(|entry| *entry.value())
            .ok_or_else(|| format!("unknown EasyTier instance: {inst_key}"))?;

        CTX.manager
            .attach_tun_fd(uuid, fd)
            .map_err(|e| format!("failed to attach tun fd {fd}: {e}"))
    })
}

/// Collect normalized JSON runtime snapshots for a single `instance_id` or all instances
/// (when `instance_id` is NULL or empty).
///
/// # Safety
/// `instance_id` must be NULL or a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn et_collect_network_infos(instance_id: *const c_char) -> *mut c_char {
    run_string_call(|| {
        let filter_id = read_optional_c_str(instance_id);
        let collected = CTX
            .manager
            .collect_network_infos_sync()
            .map_err(|e| format!("failed to collect network infos: {e}"))?;

        // Build reverse map UUID -> instance_id so snapshots are keyed by WinSSH's instance_id.
        let mut uuid_to_key: BTreeMap<Uuid, String> = BTreeMap::new();
        for entry in INSTANCE_MAP.iter() {
            uuid_to_key.insert(*entry.value(), entry.key().clone());
        }

        let mut instances = BTreeMap::new();
        for (uuid, running_info) in &collected {
            let key = uuid_to_key
                .get(uuid)
                .cloned()
                .or_else(|| {
                    CTX.manager
                        .instance(*uuid)
                        .map(|inst| inst.instance_name().to_owned())
                })
                .unwrap_or_else(|| uuid.to_string());

            if let Some(ref target) = filter_id {
                if &key != target {
                    continue;
                }
            }

            instances.insert(key, snapshot_from_running_info(running_info));
        }

        serde_json::to_string(&NetworkInfosEnvelope { instances })
            .map_err(|e| format!("failed to serialize network infos: {e}"))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_version_and_config_roundtrip() {
        unsafe {
            let ver_ptr = et_version();
            assert!(!ver_ptr.is_null());
            let ver = CStr::from_ptr(ver_ptr).to_string_lossy().into_owned();
            et_free_string(ver_ptr);
            assert!(!ver.is_empty());

            let cfg_json = CString::new(
                r#"{"instance_id":"t1","network_name":"unit-net","access":"socks5","socks5_port":11880}"#,
            )
            .unwrap();
            let toml_ptr = et_build_config_toml(cfg_json.as_ptr());
            assert!(!toml_ptr.is_null());
            assert_eq!(et_parse_config(toml_ptr), 0);
            et_free_string(toml_ptr);
        }
    }

    #[test]
    fn ffi_invalid_config_records_last_error() {
        unsafe {
            let bad = CString::new("not valid = = toml [[[").unwrap();
            assert_eq!(et_parse_config(bad.as_ptr()), -1);
            let err_ptr = et_last_error();
            assert!(!err_ptr.is_null());
            let err = CStr::from_ptr(err_ptr).to_string_lossy().into_owned();
            et_free_string(err_ptr);
            assert!(err.contains("failed to parse config"));
        }
    }

    #[test]
    fn ffi_start_collect_and_stop_socks5_instance() {
        unsafe {
            let cfg_json = CString::new(
                r#"{"instance_id":"smoke-1","network_name":"winssh-smoke","network_secret":"abc","access":"socks5","socks5_port":19876}"#,
            )
            .unwrap();
            let toml_ptr = et_build_config_toml(cfg_json.as_ptr());
            assert!(!toml_ptr.is_null());

            let inst_id = CString::new("smoke-1").unwrap();
            let rc = et_start_instance(inst_id.as_ptr(), toml_ptr);
            et_free_string(toml_ptr);
            if rc != 0 {
                let err_ptr = et_last_error();
                let err = if err_ptr.is_null() {
                    String::new()
                } else {
                    let s = CStr::from_ptr(err_ptr).to_string_lossy().into_owned();
                    et_free_string(err_ptr);
                    s
                };
                panic!("start failed (rc={rc}): {err}");
            }

            std::thread::sleep(std::time::Duration::from_millis(300));

            let info_ptr = et_collect_network_infos(inst_id.as_ptr());
            assert!(!info_ptr.is_null());
            let info_json = CStr::from_ptr(info_ptr).to_string_lossy().into_owned();
            et_free_string(info_ptr);
            assert!(info_json.contains("\"smoke-1\""), "unexpected info: {info_json}");

            assert_eq!(et_stop_instance(inst_id.as_ptr()), 0);
            assert_eq!(et_retain_instances(ptr::null()), 0);
        }
    }
}
