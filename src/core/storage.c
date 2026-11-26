#include "core/storage.h"
#include "raylib.h"
#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
    #include <direct.h>
    #define SKI_MKDIR(p) _mkdir(p)
#else
    #include <sys/stat.h>
    #include <sys/types.h>
    #define SKI_MKDIR(p) mkdir((p), 0755)
#endif

#define SKI_STORAGE_DEFAULT_MAX_BYTES (16u * 1024u * 1024u)

static bool MakeDirRecursive(const char *dir_path) {
    if (!dir_path || dir_path[0] == '\0') return false;
    if (DirectoryExists(dir_path)) return true;

    char buf[SKI_PATH_MAX];
    int written = snprintf(buf, sizeof(buf), "%s", dir_path);
    if (written < 0 || (size_t)written >= sizeof(buf)) return false;

    size_t len = strlen(buf);
    for (size_t i = 0; i < len; i++) {
        if (buf[i] == '\\') buf[i] = '/';
    }

    // Skip root prefix ("/" or "C:/")
    size_t start = 0;
    if (buf[0] == '/') {
        start = 1;
    } else if (len >= 2 && isalpha((unsigned char)buf[0]) && buf[1] == ':') {
        start = (len >= 3 && buf[2] == '/') ? 3 : 2;
    }

    for (size_t i = start; i <= len; i++) {
        if (buf[i] == '/' || buf[i] == '\0') {
            char saved = buf[i];
            buf[i] = '\0';
            if (buf[0] != '\0' && !DirectoryExists(buf)) {
                if (SKI_MKDIR(buf) != 0 && errno != EEXIST) {
                    return false;
                }
            }
            buf[i] = saved;
        }
    }

    return DirectoryExists(buf);
}

static bool EnsureParentDirectory(const char *file_path) {
    if (!file_path || file_path[0] == '\0') return false;

    const char *last_slash = strrchr(file_path, '/');
    if (!last_slash) return true;

    size_t dir_len = (size_t)(last_slash - file_path);
    if (dir_len == 0 || dir_len >= SKI_PATH_MAX) return false;

    char dir_buf[SKI_PATH_MAX];
    memcpy(dir_buf, file_path, dir_len);
    dir_buf[dir_len] = '\0';
    return MakeDirRecursive(dir_buf);
}

static bool ResolveSandboxed(const SkiStorage *st, const char *rel_path, char *out_buf, size_t out_size) {
    if (!st || !st->paths || !rel_path || rel_path[0] == '\0') return false;
    if (!SkiPathsResolveSave(st->paths, rel_path, out_buf, out_size)) {
        TraceLog(LOG_WARNING, "SKI STORAGE: Rejected unsafe save path '%s'", rel_path);
        return false;
    }
    return true;
}

SkiStorage SkiStorageInit(const SkiPaths *paths) {
    SkiStorage st = { 0 };
    st.paths          = paths;
    st.max_file_bytes = SKI_STORAGE_DEFAULT_MAX_BYTES;
    return st;
}

bool SkiStorageEnsureRoot(const SkiStorage *st) {
    if (!st || !st->paths || st->paths->save_root[0] == '\0') return false;
    return MakeDirRecursive(st->paths->save_root);
}

bool SkiStorageExists(const SkiStorage *st, const char *rel_path) {
    char full_path[SKI_PATH_MAX];
    if (!ResolveSandboxed(st, rel_path, full_path, sizeof(full_path))) return false;
    return FileExists(full_path);
}

bool SkiStorageDelete(const SkiStorage *st, const char *rel_path) {
    char full_path[SKI_PATH_MAX];
    if (!ResolveSandboxed(st, rel_path, full_path, sizeof(full_path))) return false;
    if (!FileExists(full_path)) return false;
    return (remove(full_path) == 0);
}

bool SkiStorageSaveText(const SkiStorage *st, const char *rel_path, const char *text) {
    if (!text) return false;

    char full_path[SKI_PATH_MAX];
    if (!ResolveSandboxed(st, rel_path, full_path, sizeof(full_path))) return false;

    if (!EnsureParentDirectory(full_path)) {
        TraceLog(LOG_ERROR, "SKI STORAGE: Could not create save directory for '%s'", rel_path);
        return false;
    }

    char tmp_path[SKI_PATH_MAX];
    int n = snprintf(tmp_path, sizeof(tmp_path), "%s.tmp", full_path);
    if (n < 0 || (size_t)n >= sizeof(tmp_path)) return false;

    FILE *fp = fopen(tmp_path, "wb");
    if (!fp) {
        TraceLog(LOG_ERROR, "SKI STORAGE: Failed to open '%s' for writing", tmp_path);
        return false;
    }

    size_t len = strlen(text);
    bool write_ok = (len == 0) || (fwrite(text, 1, len, fp) == len);
    if (fflush(fp) != 0) write_ok = false;
    if (fclose(fp) != 0) write_ok = false;

    if (!write_ok) {
        remove(tmp_path);
        TraceLog(LOG_ERROR, "SKI STORAGE: Write failed for '%s'", rel_path);
        return false;
    }

    // Windows rename() fails if destination already exists; remove old target after tmp is flushed
    if (FileExists(full_path) && remove(full_path) != 0) {
        remove(tmp_path);
        TraceLog(LOG_ERROR, "SKI STORAGE: Could not replace existing file '%s'", rel_path);
        return false;
    }

    if (rename(tmp_path, full_path) != 0) {
        remove(tmp_path);
        TraceLog(LOG_ERROR, "SKI STORAGE: Could not commit save file '%s'", rel_path);
        return false;
    }

    return true;
}

char *SkiStorageLoadText(const SkiStorage *st, const char *rel_path, size_t *out_len) {
    if (out_len) *out_len = 0;

    char full_path[SKI_PATH_MAX];
    if (!ResolveSandboxed(st, rel_path, full_path, sizeof(full_path))) return NULL;
    if (!FileExists(full_path)) return NULL;

    FILE *fp = fopen(full_path, "rb");
    if (!fp) return NULL;

    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        return NULL;
    }

    long fsize = ftell(fp);
    if (fsize < 0 || (size_t)fsize > st->max_file_bytes) {
        TraceLog(LOG_WARNING, "SKI STORAGE: File '%s' invalid or exceeds size limit", rel_path);
        fclose(fp);
        return NULL;
    }
    rewind(fp);

    size_t len = (size_t)fsize;
    char *buf = (char *)malloc(len + 1);
    if (!buf) {
        fclose(fp);
        return NULL;
    }

    size_t read_bytes = (len > 0) ? fread(buf, 1, len, fp) : 0;
    fclose(fp);

    if (read_bytes != len) {
        free(buf);
        return NULL;
    }

    buf[len] = '\0';
    if (out_len) *out_len = len;
    return buf;
}

void SkiStorageFreeText(char *text) {
    free(text);
}

bool SkiStorageSaveJSON(const SkiStorage *st, const char *rel_path, const cJSON *root, bool pretty) {
    if (!st || !rel_path || !root) return false;

    char *serialized = pretty ? cJSON_Print(root) : cJSON_PrintUnformatted(root);
    if (!serialized) return false;

    bool ok = SkiStorageSaveText(st, rel_path, serialized);
    cJSON_free(serialized);
    return ok;
}

cJSON *SkiStorageLoadJSON(const SkiStorage *st, const char *rel_path) {
    char *raw = SkiStorageLoadText(st, rel_path, NULL);
    if (!raw) return NULL;

    cJSON *root = cJSON_Parse(raw);
    if (!root) {
        TraceLog(LOG_WARNING, "SKI STORAGE: Failed to parse JSON file '%s'", rel_path);
    }

    SkiStorageFreeText(raw);
    return root;
}