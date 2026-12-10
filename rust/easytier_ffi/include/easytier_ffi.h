#ifndef EASYTIER_FFI_H
#define EASYTIER_FFI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Free a heap-allocated UTF-8 C string returned by any et_* function.
 * Passing NULL is a safe no-op.
 */
void et_free_string(char* ptr);

/**
 * Return the last error message on the current thread as a newly allocated
 * UTF-8 C string, or NULL if no error was recorded.
 * Caller must free non-NULL results with et_free_string().
 */
char* et_last_error(void);

/**
 * Return the embedded EasyTier version string (e.g. "2.6.4").
 * Caller must free with et_free_string().
 */
char* et_version(void);

/**
 * Convert WinSSH EasyTierConfig JSON into an EasyTier TOML configuration string
 * and validate it via TomlConfigLoader.
 * Returns NULL on error (inspect via et_last_error()).
 * Caller must free non-NULL results with et_free_string().
 */
char* et_build_config_toml(const char* config_json);

/**
 * Validate an EasyTier TOML configuration string without starting an instance.
 * Returns 0 on success, -1 on error (inspect via et_last_error()).
 */
int32_t et_parse_config(const char* config_toml);

/**
 * Start (or replace) a named EasyTier network instance from TOML configuration.
 * If an instance with the same instance_id is already running, it is stopped first.
 * Returns 0 on success, negative error code on failure.
 */
int32_t et_start_instance(const char* instance_id, const char* config_toml);

/**
 * Stop a running EasyTier network instance by instance_id.
 * Returns 0 if stopped or already absent, negative error code on failure.
 */
int32_t et_stop_instance(const char* instance_id);

/**
 * Keep only the instance IDs listed in keep_ids_json (JSON string array, e.g. ["id1"])
 * and stop all other instances. Passing NULL or empty stops all instances.
 * Returns 0 on success, negative error code on failure.
 */
int32_t et_retain_instances(const char* keep_ids_json);

/**
 * Attach an externally created TUN file descriptor (Android VpnService or iOS utun fd)
 * to a running EasyTier instance.
 * Returns 0 on success, negative error code on failure.
 */
int32_t et_set_tun_fd(const char* instance_id, int32_t fd);

/**
 * Collect normalized runtime info JSON for a single instance_id, or for all
 * running instances if instance_id is NULL or empty.
 * Returns NULL on error; caller must free non-NULL results with et_free_string().
 */
char* et_collect_network_infos(const char* instance_id);

#ifdef __cplusplus
}
#endif

#endif /* EASYTIER_FFI_H */
