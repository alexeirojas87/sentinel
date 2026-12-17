#ifndef CSMC_H
#define CSMC_H

/// Discovers all readable float-valued temperature keys ("Tp", "Ts", "Tg", "Te", "TC", "TH").
/// Writes 4-char key names (no NUL) into `out_keys`, which must have room for
/// `max_keys * 4` bytes. Returns the number of keys discovered (0 on failure).
int smc_scan_temperature_keys(char *out_keys, int max_keys);

/// Reads the float value of the given 4-char SMC key (e.g. "Tp09").
/// Returns 1 on success and stores the value in `*out_value`, 0 otherwise.
int smc_read_key_float(const char *key4, double *out_value);

/// Recursively sums allocated bytes (st_blocks * 512) of a file or directory,
/// like `du` without following symlinks and silently skipping unreadable entries.
/// Optionally accumulates regular-file and directory counts into out params.
unsigned long long cscan_path_alloc(const char *path, unsigned long long *out_files, unsigned long long *out_dirs);

/// Reads a 1-byte SMC key (e.g. "FNum" fan count). Returns 1 on success.
int smc_read_key_u8(const char *key4, unsigned char *out_value);

#endif
