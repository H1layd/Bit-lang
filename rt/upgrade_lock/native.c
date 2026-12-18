/* Compiler-only upgrade lock. The process owns the lock until it exits. */
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdlib.h>
#define BITABI __attribute__((sysv_abi))
#else
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#define BITABI
#endif

/* 0: lock held, 1: another process owns it, negative: OS error.
 * Keep the file and descriptor separate: never unlink or truncate a lock file.
 * Closing the fd/handle at process exit is the normal release/rollback path. */
long long BITABI bit_upgrade_lock(const char *path) {
#ifdef _WIN32
    int len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (!len) return -(long long)GetLastError();
    wchar_t *wide = malloc((size_t)len * sizeof(*wide));
    if (!wide) return -ERROR_OUTOFMEMORY;
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, len)) {
        const DWORD err = GetLastError();
        free(wide);
        return -(long long)err;
    }
    /* NULL security attributes make the handle non-inheritable. */
    HANDLE handle = CreateFileW(wide, GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (handle == INVALID_HANDLE_VALUE) {
        const DWORD err = GetLastError();
        free(wide);
        return -(long long)err;
    }
    free(wide);
    OVERLAPPED start = {0};
    if (LockFileEx(handle, LOCKFILE_FAIL_IMMEDIATELY | LOCKFILE_EXCLUSIVE_LOCK, 0, 1, 0, &start)) return 0;
    const DWORD err = GetLastError();
    CloseHandle(handle);
    if (err == ERROR_LOCK_VIOLATION) return 1;
    return -(long long)err;
#else
    const int fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return -(long long)errno;
    /* lockf uses process-owned record locks. A fork child never owns our lock,
     * and O_CLOEXEC prevents it from retaining even the fd after exec. */
    int result;
    do { result = lockf(fd, F_TLOCK, 0); } while (result < 0 && errno == EINTR);
    if (result == 0) return 0;
    const int err = errno;
    close(fd);
    if (err == EACCES || err == EAGAIN) return 1;
    return -(long long)err;
#endif
}
