/* Native scalar channels. This source is compiled into checked-in assembly;
 * neither a C compiler nor helper executables are needed by Bit programs.
 * Opaque synchronization storage is validated against native headers by tests. */
typedef unsigned long long U;
typedef long long I;
#if defined(_WIN32)
#define ABI __attribute__((sysv_abi))
#else
#define ABI
#endif
#if defined(__APPLE__)
#define NAME(n)
#else
#define NAME(n) __asm__("_" #n)
#endif
extern void *malloc(__SIZE_TYPE__);
extern void *calloc(__SIZE_TYPE__, __SIZE_TYPE__);
extern void free(void *);
extern void bit_die(const char *, I) NAME(bit_die) ABI __attribute__((noreturn));
extern void *bit_mas_register(void *, U) NAME(bit_mas_register) ABI;
extern void bit_mas_release(void *) NAME(bit_mas_release) ABI;

#include "storage.h"
typedef BitChannelMutex Mutex;
typedef BitChannelCondition Condition;
#ifdef _WIN32
extern int InitializeCriticalSectionEx(void *, unsigned int, unsigned int);
extern void DeleteCriticalSection(void *);
extern void EnterCriticalSection(void *);
extern void LeaveCriticalSection(void *);
extern void InitializeConditionVariable(void *);
extern int SleepConditionVariableCS(void *, void *, unsigned int);
extern void WakeConditionVariable(void *);
extern void WakeAllConditionVariable(void *);
static int mutex_init(Mutex *m) { return !InitializeCriticalSectionEx(m, 0, 0); }
static int cond_init(Condition *c) { InitializeConditionVariable(c); return 0; }
static void mutex_destroy(Mutex *m) { DeleteCriticalSection(m); }
static void cond_destroy(Condition *c) { (void)c; }
static void lock(Mutex *m) { EnterCriticalSection(m); }
static void unlock(Mutex *m) { LeaveCriticalSection(m); }
static int wait(Condition *c, Mutex *m) { return !SleepConditionVariableCS(c, m, 0xffffffffu); }
static void signal_one(Condition *c) { WakeConditionVariable(c); }
static void signal_all(Condition *c) { WakeAllConditionVariable(c); }
#else
extern int pthread_mutex_init(void *, void *);
extern int pthread_mutex_destroy(void *);
extern int pthread_mutex_lock(void *);
extern int pthread_mutex_unlock(void *);
extern int pthread_cond_init(void *, void *);
extern int pthread_cond_destroy(void *);
extern int pthread_cond_wait(void *, void *);
extern int pthread_cond_signal(void *);
extern int pthread_cond_broadcast(void *);
static int mutex_init(Mutex *m) { return pthread_mutex_init(m, 0); }
static int cond_init(Condition *c) { return pthread_cond_init(c, 0); }
static void mutex_destroy(Mutex *m) { pthread_mutex_destroy(m); }
static void cond_destroy(Condition *c) { pthread_cond_destroy(c); }
static void lock(Mutex *m) { pthread_mutex_lock(m); }
static void unlock(Mutex *m) { pthread_mutex_unlock(m); }
static int wait(Condition *c, Mutex *m) { return pthread_cond_wait(c, m); }
static void signal_one(Condition *c) { pthread_cond_signal(c); }
static void signal_all(Condition *c) { pthread_cond_broadcast(c); }
#endif

typedef struct {
    U *data, capacity, count, head, closed, enum_payload, initialized;
    Mutex mutex;
    Condition readable, writable;
} Channel;
static const U chan_scalar_kind[] = {1, 0};

void bit_chan_destroy(Channel *) NAME(bit_chan_destroy) ABI;
Channel *bit_chan_new(I, U, I) NAME(bit_chan_new) ABI;
void bit_chan_send(Channel *, U, I) NAME(bit_chan_send) ABI;
U bit_chan_recv(Channel *, I) NAME(bit_chan_recv) ABI;
void bit_chan_close(Channel *) NAME(bit_chan_close) ABI;

void ABI bit_chan_destroy(Channel *q) {
    /* The final owner can disappear only after all active calls release theirs. */
    if (q->initialized >= 3) cond_destroy(&q->writable);
    if (q->initialized >= 2) cond_destroy(&q->readable);
    if (q->initialized >= 1) mutex_destroy(&q->mutex);
    free(q->data);
    free(q);
}
Channel *ABI bit_chan_new(I capacity, U enum_payload, I line) {
    if (capacity <= 0 || (U)capacity > 0x7fffffffffffffffULL / 8)
        bit_die("channel capacity must be positive and fit in memory", line);
    Channel *q = calloc(1, sizeof(*q));
    if (!q) bit_die("cannot allocate channel", line);
    q->data = malloc((U)capacity * 8);
    if (!q->data) { free(q); bit_die("cannot allocate channel buffer", line); }
    q->capacity = (U)capacity;
    q->enum_payload = enum_payload;
    if (mutex_init(&q->mutex)) goto failed;
    q->initialized = 1;
    if (cond_init(&q->readable)) goto failed;
    q->initialized = 2;
    if (cond_init(&q->writable)) goto failed;
    q->initialized = 3;
    return bit_mas_register(q, 6);
failed:
    bit_chan_destroy(q);
    bit_die("cannot initialize channel synchronization", line);
}
void ABI bit_chan_send(Channel *q, U value, I line) {
    lock(&q->mutex);
    while (q->count == q->capacity && !q->closed) {
        if (wait(&q->writable, &q->mutex)) {
            unlock(&q->mutex);
            bit_die("channel send wait failed", line);
        }
    }
    if (q->closed) {
        unlock(&q->mutex);
        bit_die("cannot send to a closed channel", line);
    }
    U tail = q->head + q->count;
    if (tail >= q->capacity) tail -= q->capacity;
    q->data[tail] = value;
    ++q->count;
    signal_one(&q->readable);
    unlock(&q->mutex);
}
U ABI bit_chan_recv(Channel *q, I line) {
    /* Allocate only after observing a value, outside the queue lock. Recheck
     * after allocation: another receiver may have consumed it in the meantime.
     * Allocation failure leaves the message queued; closed/empty needs no box. */
    U *box = 0;
    lock(&q->mutex);
    for (;;) {
        while (!q->count && !q->closed) {
            if (wait(&q->readable, &q->mutex)) {
                unlock(&q->mutex);
                if (box) bit_mas_release(box);
                bit_die("channel receive wait failed", line);
            }
        }
        if (!q->count) {
            unlock(&q->mutex);
            if (box) bit_mas_release(box);
            return 0;
        }
        if (q->enum_payload || box) break;
        unlock(&q->mutex);
        box = malloc(8);
        if (!box) bit_die("cannot allocate channel result", line);
        *box = 0;
        bit_mas_register(box, (U)chan_scalar_kind);
        lock(&q->mutex);
    }
    U value = q->data[q->head];
    if (++q->head == q->capacity) q->head = 0;
    --q->count;
    signal_one(&q->writable);
    unlock(&q->mutex);
    if (!box) return value + 1; /* enum ordinal + 1; zero is none */
    *box = value;
    return (U)box;
}
void ABI bit_chan_close(Channel *q) {
    lock(&q->mutex);
    q->closed = 1;
    signal_all(&q->readable);
    signal_all(&q->writable);
    unlock(&q->mutex);
}
