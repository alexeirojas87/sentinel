#include "csmc.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

typedef struct {
    char major;
    char minor;
    char build;
    char reserved[1];
    uint16_t release;
} SMCKeyData_vers_t;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyData_pLimitData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    char dataAttributes;
} SMCKeyData_keyInfo_t;

typedef char SMCBytes_t[32];

typedef struct {
    uint32_t key;
    SMCKeyData_vers_t vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t keyInfo;
    char result;
    char status;
    char data8;
    uint32_t data32;
    SMCBytes_t bytes;
} SMCKeyData_t;

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_KEYINFO 9
#define SMC_CMD_READ_BYTES 5
#define SMC_FLOAT_TYPE 0x666c7420u /* 'flt ' */

static io_connect_t g_conn = 0;
static int g_open_attempted = 0;

static io_connect_t smc_connection(void) {
    if (g_conn != 0) return g_conn;
    if (g_open_attempted) return 0;
    g_open_attempted = 1;
    io_service_t dev = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!dev) return 0;
    io_connect_t conn = 0;
    if (IOServiceOpen(dev, mach_task_self(), 0, &conn) != KERN_SUCCESS) {
        IOObjectRelease(dev);
        return 0;
    }
    g_conn = conn;
    return g_conn;
}

static uint32_t pack_key(const char *k) {
    return ((uint32_t)(unsigned char)k[0] << 24) |
           ((uint32_t)(unsigned char)k[1] << 16) |
           ((uint32_t)(unsigned char)k[2] << 8) |
           (uint32_t)(unsigned char)k[3];
}

static int read_key_info(uint32_t key, SMCKeyData_keyInfo_t *info) {
    io_connect_t conn = smc_connection();
    if (!conn) return 0;
    SMCKeyData_t in, out;
    memset(&in, 0, sizeof(in));
    memset(&out, 0, sizeof(out));
    in.key = key;
    in.data8 = SMC_CMD_READ_KEYINFO;
    size_t out_size = sizeof(out);
    kern_return_t kr = IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, &in, sizeof(in), &out, &out_size);
    if (kr != KERN_SUCCESS || out.result != 0) return 0;
    *info = out.keyInfo;
    return 1;
}

int smc_read_key_float(const char *key4, double *out_value) {
    if (!key4 || strlen(key4) < 4) return 0;
    io_connect_t conn = smc_connection();
    if (!conn) return 0;
    uint32_t key = pack_key(key4);
    SMCKeyData_keyInfo_t info;
    if (!read_key_info(key, &info)) return 0;
    if (info.dataSize != 4 || info.dataType != SMC_FLOAT_TYPE) return 0;
    SMCKeyData_t in, out;
    memset(&in, 0, sizeof(in));
    memset(&out, 0, sizeof(out));
    in.key = key;
    in.data8 = SMC_CMD_READ_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    size_t out_size = sizeof(out);
    kern_return_t kr = IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, &in, sizeof(in), &out, &out_size);
    if (kr != KERN_SUCCESS || out.result != 0) return 0;
    float value = 0;
    memcpy(&value, out.bytes, sizeof(value));
    *out_value = (double)value;
    return 1;
}

int smc_scan_temperature_keys(char *out_keys, int max_keys) {
    static const char *prefixes[] = {"Tp", "Ts", "Tg", "Te", "TC", "TH"};
    if (!out_keys || max_keys <= 0) return 0;
    if (!smc_connection()) return 0;
    int found = 0;
    char key[5] = "Tp00";
    for (int p = 0; p < (int)(sizeof(prefixes) / sizeof(prefixes[0])); p++) {
        key[0] = prefixes[p][0];
        key[1] = prefixes[p][1];
        for (int a = 0; a < 16; a++) {
            for (int b = 0; b < 16; b++) {
                key[2] = (a < 10) ? (char)('0' + a) : (char)('A' + a - 10);
                key[3] = (b < 10) ? (char)('0' + b) : (char)('A' + b - 10);
                SMCKeyData_keyInfo_t info;
                if (!read_key_info(pack_key(key), &info)) continue;
                if (info.dataType != SMC_FLOAT_TYPE || info.dataSize != 4) continue;
                if (found >= max_keys) return found;
                memcpy(out_keys + (found * 4), key, 4);
                found++;
            }
        }
    }
    return found;
}

/* ---- Fast disk scanner (du-like, no symlink following) ---- */

#include <dirent.h>
#include <limits.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/stat.h>

static unsigned long long cscan_rec(const char *path, unsigned long long *files, unsigned long long *dirs) {
    struct stat st;
    if (lstat(path, &st) != 0) return 0;
    unsigned long long total = 0;
    if (st.st_blocks > 0) total = (unsigned long long)st.st_blocks * 512ULL;
    mode_t type = st.st_mode & S_IFMT;
    if (type == S_IFDIR) {
        if (dirs) (*dirs)++;
        DIR *d = opendir(path);
        if (!d) return total;
        struct dirent *e;
        char buf[PATH_MAX];
        size_t plen = strlen(path);
        while ((e = readdir(d)) != NULL) {
            if (e->d_name[0] == '.' && (e->d_name[1] == 0 || (e->d_name[1] == '.' && e->d_name[2] == 0))) continue;
            if (plen + 1 + strlen(e->d_name) + 1 >= sizeof(buf)) continue;
            memcpy(buf, path, plen);
            buf[plen] = '/';
            strcpy(buf + plen + 1, e->d_name);
            total += cscan_rec(buf, files, dirs);
        }
        closedir(d);
    } else if (type == S_IFREG) {
        if (files) (*files)++;
    }
    return total;
}

unsigned long long cscan_path_alloc(const char *path, unsigned long long *out_files, unsigned long long *out_dirs) {
    if (!path) return 0;
    unsigned long long files = 0, dirs = 0;
    unsigned long long total = cscan_rec(path, &files, &dirs);
    if (out_files) *out_files += files;
    if (out_dirs) *out_dirs += dirs;
    return total;
}

int smc_read_key_u8(const char *key4, unsigned char *out_value) {
    if (!key4 || strlen(key4) < 4) return 0;
    io_connect_t conn = smc_connection();
    if (!conn) return 0;
    uint32_t key = pack_key(key4);
    SMCKeyData_keyInfo_t info;
    if (!read_key_info(key, &info)) return 0;
    if (info.dataSize != 1) return 0;
    SMCKeyData_t in, out;
    memset(&in, 0, sizeof(in));
    memset(&out, 0, sizeof(out));
    in.key = key;
    in.data8 = SMC_CMD_READ_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    size_t out_size = sizeof(out);
    kern_return_t kr = IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, &in, sizeof(in), &out, &out_size);
    if (kr != KERN_SUCCESS || out.result != 0) return 0;
    *out_value = (unsigned char)out.bytes[0];
    return 1;
}
