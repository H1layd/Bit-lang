/* One decimal conversion policy for explicit string conversion and input.
 * strtod supplies IEEE round-to-nearest conversion in the runtime's C locale.
 * ERANGE is a result (subnormal, signed zero, infinity), not malformed input. */
typedef unsigned long long U;
typedef long long I;
#ifdef _WIN32
#define ABI __attribute__((sysv_abi))
#else
#define ABI
#endif
#ifdef __APPLE__
#define NAME(n)
extern int *__error(void);
#define ERRNO_PTR __error
#elif defined(_WIN32)
#define NAME(n) __asm__("_" #n)
extern int *_errno(void);
#define ERRNO_PTR _errno
#else
#define NAME(n) __asm__("_" #n)
extern int *__errno_location(void);
#define ERRNO_PTR __errno_location
#endif
extern double strtod(const char *, char **);
extern void bit_die(const char *, I) NAME(bit_die) ABI __attribute__((noreturn));
/* ERANGE is 34 on all four supported Darwin/glibc/UCRT targets. */
enum { RANGE_ERROR = 34 };
I bit_try_dec(const char *, U *) NAME(bit_try_dec) ABI;
U bit_str_dec_checked(const char *, I) NAME(bit_str_dec_checked) ABI;
I ABI bit_try_dec(const char *text, U *out) {
    char *end;
    int *error = ERRNO_PTR();
    *error = 0;
    union { double value; U bits; } parsed;
    parsed.value = strtod(text, &end);
    if (end == text) return 0;
    while (*end == ' ') ++end;
    if (*end || (*error && *error != RANGE_ERROR)) return 0;
    /* Preserve input's rejection of NaN, including libc spellings/payloads. */
    if ((parsed.bits & 0x7fffffffffffffffULL) > 0x7ff0000000000000ULL) return 0;
    *out = parsed.bits;
    return 1;
}
U ABI bit_str_dec_checked(const char *text, I line) {
    U result;
    if (!bit_try_dec(text, &result)) bit_die("cannot convert string to dec", line);
    return result;
}
