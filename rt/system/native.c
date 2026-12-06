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
static int jit_release(Bytes *);
void bit_bytes_free(Bytes *) NAME(bit_bytes_free) ABI;
void ABI bit_bytes_free(Bytes *b){
    if(!b){bit_base_bytes_free(b);return;}int repeated=0;
    bit_lock();Entry *e=find(b);if(e&&e->pointer&&e->owned){repeated=!e->live;e->live=0;}bit_unlock();
    if(repeated)fail("bytes buffer has already been freed",1,0);
    if(!jit_release(b))bit_base_bytes_free(b);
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
extern int FreeLibrary(void *);
extern int MultiByteToWideChar(unsigned,unsigned,const char *,int,unsigned short *,int);
typedef long (*Entropy)(void *,unsigned char *,unsigned int,unsigned int);
static Entropy entropy_function;
static Entropy entropy(void){
    bit_lock();Entropy fn=entropy_function;bit_unlock();if(fn)return fn;
    static const unsigned short name[]={98,99,114,121,112,116,46,100,108,108,0};
    void *lib=LoadLibraryW(name);if(lib)fn=(Entropy)GetProcAddress(lib,"BCryptGenRandom");
    if(!fn){if(lib)FreeLibrary(lib);return 0;}
    bit_lock();int keep=!entropy_function;if(keep)entropy_function=fn;else fn=entropy_function;bit_unlock();
    if(!keep)FreeLibrary(lib);return fn;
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

/* Fixed-size RW mappings become RX once. The bytes header remains writable;
 * limit -2/-3 identifies RW/RX mappings to the compiler's write checks. */
#ifdef _WIN32
extern void *VirtualAlloc(void *,Size,unsigned,unsigned);
extern int VirtualProtect(void *,Size,unsigned,unsigned *);
extern int VirtualFree(void *,Size,unsigned);
extern void *GetCurrentProcess(void);
extern int FlushInstructionCache(void *,const void *,Size);
#else
extern void *mmap(void *,Size,int,int,int,I);
extern int mprotect(void *,Size,int);
extern int munmap(void *,Size);
extern int getpagesize(void);
#ifdef __APPLE__
extern void sys_icache_invalidate(void *,Size);
#define ANON_FLAG 0x1000
#else
#define ANON_FLAG 0x20
#endif
#endif
typedef struct {Bytes *buffer;void *mapping;Size length;int ready;} Jit;
static Jit *jits;static Size jit_count,jit_capacity;
static Size jit_index(Bytes *b){for(Size i=0;i<jit_count;i++)if(jits[i].buffer==b)return i;return jit_count;}
static int code_unmap(void *p,Size n){
#ifdef _WIN32
    (void)n;return VirtualFree(p,0,0x8000)!=0;
#else
    return munmap(p,n)==0;
#endif
}
static int jit_release(Bytes *b){
    bit_lock();Size i=jit_index(b);if(i==jit_count){bit_unlock();return 0;}
    if(!code_unmap(jits[i].mapping,jits[i].length)){
        Entry *e=find(b);if(e&&e->pointer)e->live=1;bit_unlock();fail("cannot release executable memory",2,0);
    }
    jits[i]=jits[--jit_count];bit_unlock();free(b);return 1;
}
Bytes *bit_sys_jit(I,I) NAME(bit_sys_jit) ABI;
Bytes *ABI bit_sys_jit(I n,I line){
    if(n<1||n>16777216)fail("jit size must be in 1..16777216",1,line);
    Size page=4096;
#ifndef _WIN32
    int actual=getpagesize();if(actual<=0)fail("cannot determine page size",2,line);page=(Size)actual;
#endif
    Size length=((Size)n+page-1)/page*page;void *mapping;
#ifdef _WIN32
    mapping=VirtualAlloc(0,length,0x3000,4);
#else
    mapping=mmap(0,length,3,2|ANON_FLAG,-1,0);if(mapping==(void*)-1)mapping=0;
#endif
    if(!mapping)fail("cannot allocate JIT memory",3,line);
    Bytes *b=malloc(sizeof(*b));if(!b){code_unmap(mapping,length);fail("cannot allocate JIT header",3,line);}
    b->data=mapping;b->length=b->capacity=(U)n;b->limit=-2;
    if(!mark(b)){code_unmap(mapping,length);free(b);fail("cannot allocate bytes tracking table",3,line);}
    bit_lock();
    if(jit_count==jit_capacity){
        Size capacity=jit_capacity?jit_capacity*2:8;Jit *grown=malloc(capacity*sizeof(*grown));
        if(!grown){Entry *e=find(b);e->live=0;bit_unlock();code_unmap(mapping,length);free(b);fail("cannot allocate JIT table",3,line);}
        for(Size i=0;i<jit_count;i++)grown[i]=jits[i];free(jits);jits=grown;jit_capacity=capacity;
    }
    jits[jit_count++]=(Jit){b,mapping,length,0};bit_unlock();return b;
}
void bit_sys_seal(Bytes *,I) NAME(bit_sys_seal) ABI;
void ABI bit_sys_seal(Bytes *b,I line){
    bit_lock();Size i=jit_index(b);
    if(i==jit_count){bit_unlock();fail("seal expects a live JIT buffer",1,line);}
    if(b->limit==-3){bit_unlock();fail("the JIT buffer is already sealed",1,line);}
    void *p=jits[i].mapping;Size n=jits[i].length;int ok;
#ifdef _WIN32
    unsigned previous;ok=VirtualProtect(p,n,0x20,&previous)!=0;
    if(ok){b->limit=-3;ok=FlushInstructionCache(GetCurrentProcess(),p,n)!=0;}
#else
    ok=mprotect(p,n,5)==0;
    if(ok){b->limit=-3;
#ifdef __APPLE__
        sys_icache_invalidate(p,n);
#endif
    }
#endif
    jits[i].ready=ok;bit_unlock();if(!ok)fail("cannot seal JIT memory or flush its instruction cache",2,line);
}
typedef I (*NativeFn)(I,I,I,I,I,I);
I bit_sys_jit_call(Bytes *,const I *,I) NAME(bit_sys_jit_call) ABI;
I ABI bit_sys_jit_call(Bytes *b,const I *v,I line){
    bit_lock();Size i=jit_index(b);
    if(i==jit_count){bit_unlock();fail("call expects a live JIT buffer",1,line);}
    if(!jits[i].ready){bit_unlock();fail("seal the JIT buffer successfully before calling it",1,line);}
    NativeFn entry=(NativeFn)jits[i].mapping;bit_unlock();
    return entry(v[0],v[1],v[2],v[3],v[4],v[5]);
}
extern void bit_base_bytes_add(Bytes *,I) NAME(bit_base_bytes_add) ABI;
extern void bit_base_bytes_put(Bytes *,I,I,I) NAME(bit_base_bytes_put) ABI;
void bit_bytes_add(Bytes *,I) NAME(bit_bytes_add) ABI;
void ABI bit_bytes_add(Bytes *b,I value){
    if(b->limit==-2||b->limit==-3)fail("JIT buffers have a fixed size",1,0);
    bit_base_bytes_add(b,value);
}
void bit_bytes_put(Bytes *,I,I,I) NAME(bit_bytes_put) ABI;
void ABI bit_bytes_put(Bytes *b,I offset,I value,I line){
    if(b->limit==-3)fail("cannot write to a sealed JIT buffer",1,line);
    bit_base_bytes_put(b,offset,value,line);
}

/* Libraries and resolved functions have process lifetime. Loader/resolver calls
 * run outside the Bit lock: constructors and IFUNC resolvers may reenter code.
 * Racing loads discard only the duplicate reference, keeping the cached one. */
#ifndef _WIN32
extern void *dlopen(const char *,int);
extern void *dlsym(void *,const char *);
extern int dlclose(void *);
#endif
typedef struct Library {struct Library *next;char *name;void *handle;} Library;
typedef struct Symbol {struct Symbol *next;char *name;NativeFn function;} Symbol;
static Library *libraries;static Symbol *symbols;
static int same_name(const char *a,const char *b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
static void *library_find(const char *name){for(Library *p=libraries;p;p=p->next)if(same_name(p->name,name))return p->handle;return 0;}
static NativeFn symbol_find(const char *name){for(Symbol *p=symbols;p;p=p->next)if(same_name(p->name,name))return p->function;return 0;}
static void library_drop(void *handle){
#ifdef _WIN32
    FreeLibrary(handle);
#else
    dlclose(handle);
#endif
}
static void *library_load(const char *name,Size length,I *error){
    *error=2;
#ifdef _WIN32
    int count=MultiByteToWideChar(65001,8,name,(int)length,0,0);
    if(!count){*error=1;return 0;}
    unsigned short *wide=malloc(((Size)count+1)*sizeof(*wide));if(!wide){*error=3;return 0;}
    if(!MultiByteToWideChar(65001,8,name,(int)length,wide,count)){free(wide);*error=1;return 0;}
    wide[count]=0;void *handle=LoadLibraryW(wide);free(wide);return handle;
#else
    (void)length;
#ifdef __APPLE__
    return dlopen(name,6); /* RTLD_NOW | RTLD_LOCAL */
#else
    return dlopen(name,2); /* RTLD_NOW | RTLD_LOCAL */
#endif
#endif
}
static void *library_open(const char *target,Size length,I line){
    char *name=malloc(length+1);if(!name)fail("cannot allocate native library name",3,line);
    memcpy(name,target,length);name[length]=0;
    bit_lock();void *handle=library_find(name);bit_unlock();if(handle){free(name);return handle;}
    Library *item=malloc(sizeof(*item));
    if(!item){free(name);fail("cannot allocate native library cache",3,line);}
    I error;handle=library_load(name,length,&error);
    if(!handle){
        free(item);free(name);
        if(error==1)fail("native library path is not valid UTF-8",1,line);
        if(error==3)fail("cannot allocate native library path",3,line);
        fail("cannot load native library",2,line);
    }
    item->name=name;item->handle=handle;
    bit_lock();void *existing=library_find(name);
    if(!existing){item->next=libraries;libraries=item;}bit_unlock();
    if(existing){library_drop(handle);free(name);free(item);return existing;}return handle;
}
I bit_sys_oscall(const char *,const I *,I) NAME(bit_sys_oscall) ABI;
I ABI bit_sys_oscall(const char *target,const I *v,I line){
    Size length=0,split=0;
    while(target[length]){if(length>=65536)fail("native target is too long",1,line);if(target[length]=='!')split=length;length++;}
    if(!split||split+1>=length||split>32767||length-split-1>32767)fail("native call expects library!symbol (each part at most 32767 bytes)",1,line);
    bit_lock();NativeFn function=symbol_find(target);bit_unlock();
    if(!function){
        void *handle=library_open(target,split,line);
        void *address;
#ifdef _WIN32
        address=GetProcAddress(handle,target+split+1);
#else
        address=dlsym(handle,target+split+1);
#endif
        if(!address)fail("cannot find native symbol in library",2,line);
        function=(NativeFn)address;
        Symbol *item=malloc(sizeof(*item));char *copy=malloc(length+1);
        if(!item||!copy){free(item);free(copy);fail("cannot allocate native symbol cache",3,line);}
        memcpy(copy,target,length+1);item->name=copy;item->function=function;
        bit_lock();NativeFn existing=symbol_find(target);
        if(!existing){item->next=symbols;symbols=item;}bit_unlock();
        if(existing){free(copy);free(item);function=existing;}
    }
    return function(v[0],v[1],v[2],v[3],v[4],v[5]);
}

/* AES-256-CTR (FIPS 197 / NIST SP 800-38A). The S-box is computed by field
 * inversion with data-independent control flow, so there are no secret-indexed
 * tables. The 16-byte counter block is incremented big-endian over all 128 bits. */
static void aes_wipe(void *memory,Size length){volatile unsigned char *p=memory;while(length--)*p++=0;}
static unsigned aes_xt(unsigned x){return ((x<<1)^((x>>7)*0x1b))&255u;}
static unsigned aes_mul(unsigned a,unsigned b){
    unsigned r=0;for(int i=0;i<8;i++){r^=a*(b&1u);a=aes_xt(a);b>>=1;}return r;
}
static unsigned aes_rotl(unsigned x,int n){return ((x<<n)|(x>>(8-n)))&255u;}
static unsigned aes_sub(unsigned x){
    unsigned r=1,p=x;for(int i=0;i<7;i++){p=aes_mul(p,p);r=aes_mul(r,p);}
    return (r^aes_rotl(r,1)^aes_rotl(r,2)^aes_rotl(r,3)^aes_rotl(r,4)^0x63u)&255u;
}
static void aes_expand(const unsigned char *key,unsigned char *rk){
    for(int i=0;i<32;i++)rk[i]=key[i];unsigned rcon=1;
    for(int i=8;i<60;i++){
        unsigned t[4]={rk[4*i-4],rk[4*i-3],rk[4*i-2],rk[4*i-1]};
        if(i%8==0){unsigned x=t[0];t[0]=aes_sub(t[1])^rcon;t[1]=aes_sub(t[2]);t[2]=aes_sub(t[3]);t[3]=aes_sub(x);rcon=aes_xt(rcon);}
        else if(i%8==4){for(int j=0;j<4;j++)t[j]=aes_sub(t[j]);}
        for(int j=0;j<4;j++)rk[4*i+j]=(unsigned char)((unsigned)rk[4*(i-8)+j]^t[j]);
        aes_wipe(t,sizeof(t));
    }
}
static void aes_block(const unsigned char *rk,const unsigned char *in,unsigned char *out){
    unsigned s[16],t[16];
    for(int i=0;i<16;i++)s[i]=(unsigned)in[i]^rk[i];
    for(int round=1;round<=14;round++){
        for(int i=0;i<16;i++)t[i]=aes_sub(s[i]);
        for(int c=0;c<4;c++)for(int r=0;r<4;r++)s[r+4*c]=t[r+4*((c+r)&3)];
        if(round<14){
            for(int c=0;c<4;c++){
                unsigned a0=s[4*c],a1=s[4*c+1],a2=s[4*c+2],a3=s[4*c+3];
                s[4*c]=(aes_xt(a0)^aes_xt(a1)^a1^a2^a3)&255u;
                s[4*c+1]=(a0^aes_xt(a1)^aes_xt(a2)^a2^a3)&255u;
                s[4*c+2]=(a0^a1^aes_xt(a2)^aes_xt(a3)^a3)&255u;
                s[4*c+3]=(aes_xt(a0)^a0^a1^a2^aes_xt(a3))&255u;
            }
        }
        for(int i=0;i<16;i++)s[i]^=(unsigned)rk[16*round+i];
    }
    for(int i=0;i<16;i++)out[i]=(unsigned char)s[i];
    aes_wipe(s,sizeof(s));aes_wipe(t,sizeof(t));
}
Bytes *bit_sys_aes256_ctr(Bytes *,Bytes *,Bytes *,I) NAME(bit_sys_aes256_ctr) ABI;
Bytes *ABI bit_sys_aes256_ctr(Bytes *data,Bytes *key,Bytes *iv,I line){
    if(key->length!=32)fail("aes256_ctr key must be exactly 32 bytes",1,line);
    if(iv->length!=16)fail("aes256_ctr iv must be exactly 16 bytes",1,line);
    Bytes *out=owned_bytes(data->length,line);
    if(!data->length)return out;
    unsigned char rk[240],counter[16],stream[16];aes_expand(key->data,rk);
    for(int i=0;i<16;i++)counter[i]=iv->data[i];
    for(U at=0;at<data->length;at+=16){
        aes_block(rk,counter,stream);U left=data->length-at;if(left>16)left=16;
        for(U i=0;i<left;i++)out->data[at+i]=(unsigned char)(data->data[at+i]^stream[i]);
        for(int i=15;i>=0;i--){if(++counter[i])break;}
    }
    aes_wipe(rk,sizeof(rk));aes_wipe(counter,sizeof(counter));aes_wipe(stream,sizeof(stream));
    return out;
}

