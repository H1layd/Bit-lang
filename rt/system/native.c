/* Explicit system primitives; checked-in assembly, no runtime C toolchain. */
typedef unsigned long long U;
typedef long long I;
typedef __SIZE_TYPE__ Size;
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
extern void *malloc(Size);extern void *calloc(Size,Size);extern void free(void *);
extern void *memcpy(void *,const void *,Size);
extern void bit_lock(void) NAME(bit_lock) ABI;
extern void bit_unlock(void) NAME(bit_unlock) ABI;
extern void bit_die(const char *,I) NAME(bit_die) ABI __attribute__((noreturn));
extern void bit_set_errcode(I) NAME(bit_set_errcode) ABI;
typedef struct { unsigned char *data; U length,capacity; I limit; } Bytes;
extern Bytes *bit_base_bytes_new(I) NAME(bit_base_bytes_new) ABI;
extern void bit_base_bytes_free(Bytes *) NAME(bit_base_bytes_free) ABI;
/* No buffer address is dereferenced to diagnose a repeated free. A new bytes
 * allocation at the same address invalidates the old tombstone (old aliases
 * remain invalid, exactly as with ordinary manual memory). */
typedef struct { Bytes *pointer; U owned,live; } Entry;
static Entry *entries;static Size entry_count,entry_capacity;
static Size hash(Bytes *p){U n=(U)p>>4;n^=n>>29;n*=0x9e3779b97f4a7c15ULL;return (Size)(n^(n>>32));}
static Entry *find(Bytes *b){
    if(!entry_capacity)return 0;Size i=hash(b)&(entry_capacity-1);
    while(entries[i].pointer&&entries[i].pointer!=b)i=(i+1)&(entry_capacity-1);
    return entries+i;
}
static int mark(Bytes *b){
    bit_lock();Entry *e=find(b);
    if(!e||!e->pointer){
        if(!entry_capacity||entry_count*4>=entry_capacity*3){
            Size cap=entry_capacity?entry_capacity*2:32;
            if(cap<entry_capacity||cap>(Size)-1/sizeof(Entry)){bit_unlock();return 0;}
            Entry *grown=calloc(cap,sizeof(*grown));if(!grown){bit_unlock();return 0;}
            Entry *old=entries;Size count=entry_capacity;entries=grown;entry_capacity=cap;
            for(Size i=0;i<count;i++)if(old[i].pointer)*find(old[i].pointer)=old[i];free(old);
        }
        e=find(b);e->pointer=b;entry_count++;
    }
    e->owned=1;e->live=1;bit_unlock();return 1;
}
static void fail(const char *text,I code,I line){bit_set_errcode(code);bit_die(text,line);}
Bytes *bit_bytes_new(I) NAME(bit_bytes_new) ABI;
Bytes *ABI bit_bytes_new(I n){
    Bytes *b=bit_base_bytes_new(n);bit_lock();Entry *e=find(b);
    if(e&&e->pointer){e->owned=0;e->live=1;}bit_unlock();return b;
}
void bit_bytes_free(Bytes *) NAME(bit_bytes_free) ABI;
void ABI bit_bytes_free(Bytes *b){
    if(!b){bit_base_bytes_free(b);return;}int repeated=0;
    bit_lock();Entry *e=find(b);if(e&&e->pointer&&e->owned){repeated=!e->live;e->live=0;}bit_unlock();
    if(repeated)fail("bytes buffer has already been freed",1,0);
    bit_base_bytes_free(b);
}
static Bytes *owned_bytes(U n,I line){
    if(n>9223372036854775807ULL)fail("bytes size exceeds the signed size limit",1,line);
    Bytes *b=malloc(sizeof(*b));if(!b)fail("cannot allocate bytes header",3,line);
    b->capacity=n<16?16:n;b->length=n;b->limit=-1;b->data=calloc((Size)b->capacity,1);
    if(!b->data){free(b);fail("cannot allocate bytes data",3,line);}
    if(!mark(b)){free(b->data);free(b);fail("cannot allocate bytes tracking table",3,line);}return b;
}
#ifdef _WIN32
extern void *LoadLibraryW(const unsigned short *);extern void *GetProcAddress(void *,const char *);
typedef long (*Entropy)(void *,unsigned char *,unsigned int,unsigned int);
static Entropy entropy_function;
static Entropy entropy(void){
    bit_lock();Entropy fn=entropy_function;bit_unlock();if(fn)return fn;
    static const unsigned short name[]={98,99,114,121,112,116,46,100,108,108,0};
    void *lib=LoadLibraryW(name);if(lib)fn=(Entropy)GetProcAddress(lib,"BCryptGenRandom");
    if(fn){bit_lock();if(!entropy_function)entropy_function=fn;else fn=entropy_function;bit_unlock();}return fn;
}
#else
extern int getentropy(void *,Size);
#ifdef __APPLE__
extern int *__error(void);
#define ERRNO (*__error())
#else
extern int *__errno_location(void);
#define ERRNO (*__errno_location())
#endif
#endif
Bytes *bit_sys_random(I,I) NAME(bit_sys_random) ABI;
Bytes *ABI bit_sys_random(I n,I line){
    if(n<0||n>1048576)fail("random bytes size must be in 0..1048576",1,line);
    Bytes *b=owned_bytes((U)n,line);
#ifdef _WIN32
    if(n){Entropy fn=entropy();if(!fn||fn(0,b->data,(unsigned int)n,2)<0){bit_bytes_free(b);fail("cannot read system entropy",2,line);}}
#else
    Size offset=0;
    while(offset<(Size)n){Size count=(Size)n-offset;if(count>256)count=256;
        int result=getentropy(b->data+offset,count);
        if(result){if(ERRNO==4)continue;bit_bytes_free(b);fail("cannot read system entropy",2,line);}offset+=count;
    }
#endif
    return b;
}

static char *text_buffer(U n,I line){
    if(n>(U)((Size)-1)-1||n>9223372036854775807ULL)fail("encoded text is too large",1,line);
    char *p=malloc((Size)n+1);if(!p)fail("cannot allocate encoded text",3,line);p[n]=0;return p;
}
char *bit_sys_hex(Bytes *,I) NAME(bit_sys_hex) ABI;
char *ABI bit_sys_hex(Bytes *b,I line){
    if(b->length>(((U)(Size)-1)-1)/2)fail("hex output size overflow",1,line);
    static const char digits[]="0123456789abcdef";char *out=text_buffer(b->length*2,line);
    for(U i=0;i<b->length;i++){unsigned v=b->data[i];out[i*2]=digits[v>>4];out[i*2+1]=digits[v&15];}return out;
}
char *bit_sys_b64(Bytes *,I) NAME(bit_sys_b64) ABI;
char *ABI bit_sys_b64(Bytes *b,I line){
    static const char alphabet[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    if(b->length>((U)(Size)-1)/4*3-2)fail("base64 output size overflow",1,line);
    U count=((b->length+2)/3)*4;char *out=text_buffer(count,line);U at=0;
    for(U i=0;i<b->length;i+=3){U remaining=b->length-i;unsigned word=(unsigned)b->data[i]<<16;
        if(remaining>1)word|=(unsigned)b->data[i+1]<<8;if(remaining>2)word|=b->data[i+2];
        out[at++]=alphabet[word>>18];out[at++]=alphabet[(word>>12)&63];
        out[at++]=remaining>1?alphabet[(word>>6)&63]:'=';out[at++]=remaining>2?alphabet[word&63]:'=';
    }return out;
}
static int hex_value(unsigned c){if(c>='0'&&c<='9')return (int)c-'0';if(c>='a'&&c<='f')return (int)c-'a'+10;if(c>='A'&&c<='F')return (int)c-'A'+10;return -1;}
Bytes *bit_sys_unhex(const char *,I) NAME(bit_sys_unhex) ABI;
Bytes *ABI bit_sys_unhex(const char *text,I line){
    Size n=0;while(text[n]){if(hex_value((unsigned char)text[n])<0)fail("unhex expects only hexadecimal digits",1,line);n++;}
    if(n&1)fail("unhex expects an even number of hexadecimal digits",1,line);
    Bytes *out=owned_bytes(n/2,line);for(Size i=0;i<n;i+=2)out->data[i/2]=(unsigned char)((hex_value(text[i])<<4)|hex_value(text[i+1]));return out;
}
static int space(unsigned c){return c==32||(c>=9&&c<=13);}
static int b64_value(unsigned c){if(c>='A'&&c<='Z')return (int)c-'A';if(c>='a'&&c<='z')return (int)c-'a'+26;if(c>='0'&&c<='9')return (int)c-'0'+52;if(c=='+')return 62;if(c=='/')return 63;return -1;}
Bytes *bit_sys_unb64(const char *,I) NAME(bit_sys_unb64) ABI;
Bytes *ABI bit_sys_unb64(const char *text,I line){
    U digits=0,padding=0;int last=0;
    for(const unsigned char *p=(const unsigned char*)text;*p;p++){
        if(space(*p))continue;if(*p=='='){if(++padding>2)fail("unb64 has invalid padding",1,line);continue;}
        int value=b64_value(*p);if(value<0||padding)fail("unb64 has invalid characters or padding",1,line);last=value;
        if(digits==9223372036854775807ULL)fail("base64 input size overflow",1,line);digits++;
    }
    U remainder=digits%4;
    if(remainder==1||(padding&&((digits+padding)%4||padding!=(4-remainder)%4))||
       (remainder==2&&(last&15))||(remainder==3&&(last&3)))fail("unb64 has invalid length, padding or trailing bits",1,line);
    U length=(digits/4)*3+(remainder==2?1:remainder==3?2:0);Bytes *out=owned_bytes(length,line);
    unsigned acc=0,bits=0;U at=0;
    for(const unsigned char *p=(const unsigned char*)text;*p;p++){
        int value=b64_value(*p);if(value<0)continue;acc=(acc<<6)|(unsigned)value;bits+=6;
        if(bits>=8){bits-=8;out->data[at++]=(unsigned char)(acc>>bits);acc&=(1u<<bits)-1;}
    }return out;
}
