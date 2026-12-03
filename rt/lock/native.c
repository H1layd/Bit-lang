/* Checked manual locks. Generated assembly is embedded in the runtime. */
typedef unsigned long long U;
typedef long long I;
#ifdef _WIN32
#define ABI __attribute__((sysv_abi))
#else
#define ABI
#endif
#ifdef __APPLE__
#define NAME(n)
#else
#define NAME(n) __asm__("_" #n)
#endif
extern void *calloc(__SIZE_TYPE__, __SIZE_TYPE__);
extern void free(void *);
extern void bit_die(const char *, I) NAME(bit_die) ABI __attribute__((noreturn));
extern U *bit_tstate(void) NAME(bit_tstate) ABI;
extern void bit_lock(void) NAME(bit_lock) ABI;
extern void bit_unlock(void) NAME(bit_unlock) ABI;
#include "../channel/storage.h"
typedef BitChannelMutex Mutex;
#ifdef _WIN32
extern int InitializeCriticalSectionEx(void *, unsigned int, unsigned int);
extern void DeleteCriticalSection(void *);
extern void EnterCriticalSection(void *);
extern void LeaveCriticalSection(void *);
static int init(Mutex *m) { return !InitializeCriticalSectionEx(m, 0, 0); }
static void destroy(Mutex *m) { DeleteCriticalSection(m); }
static int enter(Mutex *m) { EnterCriticalSection(m); return 0; }
static int leave(Mutex *m) { LeaveCriticalSection(m); return 0; }
#else
extern int pthread_mutex_init(void *, void *);
extern int pthread_mutex_destroy(void *);
extern int pthread_mutex_lock(void *);
extern int pthread_mutex_unlock(void *);
static int init(Mutex *m) { return pthread_mutex_init(m, 0); }
static void destroy(Mutex *m) { pthread_mutex_destroy(m); }
static int enter(Mutex *m) { return pthread_mutex_lock(m); }
static int leave(Mutex *m) { return pthread_mutex_unlock(m); }
#endif
typedef struct { Mutex main, metadata; U owner; } Lock;
static U next_owner;
/* TLS word 5 is reserved for a unique lock-owner token. TLS blocks can be
 * freed at thread exit, whereas these monotonically assigned tokens are never
 * reused. The shared runtime registry lock is needed only on the first use. */
static U owner_token(I line) {
    U *state = bit_tstate();
    if (!state[5]) {
        bit_lock();
        U token = next_owner + 1;
        if (token) next_owner = token;
        bit_unlock();
        if (!token) bit_die("lock owner tokens exhausted", line);
        state[5] = token;
    }
    return state[5];
}
Lock *bit_user_lock_new(void) NAME(bit_user_lock_new) ABI;
void bit_user_lock_enter(Lock *, I) NAME(bit_user_lock_enter) ABI;
void bit_user_lock_leave(Lock *, I) NAME(bit_user_lock_leave) ABI;
Lock *ABI bit_user_lock_new(void) {
    Lock *g = calloc(1, sizeof(*g));
    if (!g) bit_die("out of memory", 0);
    if (init(&g->main)) { free(g); bit_die("cannot create lock", 0); }
    if (init(&g->metadata)) {
        destroy(&g->main); free(g); bit_die("cannot create lock metadata", 0);
    }
    return g;
}
void ABI bit_user_lock_enter(Lock *g, I line) {
    if (!g) bit_die("invalid lock", line);
    U token = owner_token(line);
    if (enter(&g->metadata)) bit_die("cannot inspect lock", line);
    int recursive = g->owner == token;
    leave(&g->metadata);
    if (recursive) bit_die("cannot enter a lock recursively", line);
    /* Do not hold metadata while waiting for the actual user lock. */
    if (enter(&g->main)) bit_die("cannot enter lock", line);
    if (enter(&g->metadata)) {
        leave(&g->main);
        bit_die("cannot inspect lock", line);
    }
    g->owner = token;
    leave(&g->metadata);
}
void ABI bit_user_lock_leave(Lock *g, I line) {
    if (!g) bit_die("invalid lock", line);
    U token = owner_token(line);
    if (enter(&g->metadata)) bit_die("cannot inspect lock", line);
    const char *error = 0;
    if (!g->owner) error = "cannot leave an unlocked lock";
    else if (g->owner != token) error = "cannot leave a lock owned by another thread";
    else if (leave(&g->main)) error = "cannot leave lock";
    else g->owner = 0;
    leave(&g->metadata);
    /* All recover/longjmp exits occur outside both metadata and registry locks. */
    if (error) bit_die(error, line);
}
