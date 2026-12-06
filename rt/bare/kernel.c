/* bit freestanding kernel support: the small libc subset the bit runtime needs when it runs
 * on bare x86-64 hardware (QEMU or real), plus serial console, heap and CPU access.
 * Single core, no threads. Compiled to checked-in assembly by tools/make_bare_runtime.py. */
typedef unsigned char u8;typedef unsigned short u16;typedef unsigned int u32;typedef unsigned long long U;typedef long long I;
typedef __SIZE_TYPE__ Size;
#pragma GCC visibility push(default)
#define NULL ((void *)0)
#define NAME(n) __asm__("_" #n)

/* ---- CPU access ---- */
static inline void outb(u16 port,u8 v){__asm__ volatile("out dx, al"::"a"(v),"d"(port));}
static inline u8 inb(u16 port){u8 r;__asm__ volatile("in al, dx":"=a"(r):"d"(port));return r;}
static inline void outw(u16 port,u16 v){__asm__ volatile("out dx, ax"::"a"(v),"d"(port));}
static inline void outl(u16 port,u32 v){__asm__ volatile("out dx, eax"::"a"(v),"d"(port));}
static inline u16 inw(u16 port){u16 r;__asm__ volatile("in ax, dx":"=a"(r):"d"(port));return r;}
static inline u32 inl(u16 port){u32 r;__asm__ volatile("in eax, dx":"=a"(r):"d"(port));return r;}

/* ---- serial console (COM1, 115200 8N1) ---- */
#define COM1 0x3f8
static int serial_ready;
static void serial_init(void){
    outb(COM1+1,0);outb(COM1+3,0x80);outb(COM1,1);outb(COM1+1,0);outb(COM1+3,3);outb(COM1+2,0xc7);outb(COM1+4,0x0b);serial_ready=1;
}
static void serial_putc(char c){
    if(!serial_ready)serial_init();
    for(U spin=0;spin<1000000&&!(inb(COM1+5)&0x20);spin++){}
    outb(COM1,(u8)c);
}
static void serial_write(const char *s,Size n){for(Size i=0;i<n;i++){if(s[i]=='\n')serial_putc('\r');serial_putc(s[i]);}}

/* ---- memory and strings ---- */
void *memcpy(void *d,const void *s,Size n){u8 *D=d;const u8 *S=s;for(Size i=0;i<n;i++)D[i]=S[i];return d;}
void *memmove(void *d,const void *s,Size n){
    u8 *D=d;const u8 *S=s;
    if(D<S){for(Size i=0;i<n;i++)D[i]=S[i];}else{for(Size i=n;i>0;i--)D[i-1]=S[i-1];}
    return d;
}
void *memset(void *d,int c,Size n){u8 *D=d;for(Size i=0;i<n;i++)D[i]=(u8)c;return d;}
Size strlen(const char *s){Size n=0;while(s[n])n++;return n;}
int strcmp(const char *a,const char *b){while(*a&&*a==*b){a++;b++;}return (u8)*a-(u8)*b;}
int strncmp(const char *a,const char *b,Size n){for(Size i=0;i<n;i++){if(a[i]!=b[i]||!a[i])return (u8)a[i]-(u8)b[i];}return 0;}
char *strrchr(const char *s,int c){const char *r=NULL;for(;;s++){if(*s==(char)c)r=s;if(!*s)return (char *)r;}}
char *strcat(char *d,const char *s){char *p=d;while(*p)p++;while((*p++=*s++)){}return d;}
Size strcspn(const char *s,const char *r){Size n=0;for(;s[n];n++){for(Size i=0;r[i];i++)if(r[i]==s[n])return n;}return n;}
char *strpbrk(const char *s,const char *r){for(;*s;s++){for(Size i=0;r[i];i++)if(r[i]==*s)return (char *)s;}return NULL;}
I strtoll(const char *s,char **end,int base){
    while(*s==' '||(*s>='\t'&&*s<='\r'))s++;
    int neg=0;if(*s=='-'){neg=1;s++;}else if(*s=='+')s++;
    if((base==0||base==16)&&s[0]=='0'&&(s[1]=='x'||s[1]=='X')){s+=2;base=16;}else if(base==0)base=s[0]=='0'?8:10;
    U v=0;for(;;s++){
        int d;if(*s>='0'&&*s<='9')d=*s-'0';else if(*s>='a'&&*s<='z')d=*s-'a'+10;else if(*s>='A'&&*s<='Z')d=*s-'A'+10;else break;
        if(d>=base)break;v=v*(U)base+(U)d;
    }
    if(end)*end=(char *)s;return neg?-(I)v:(I)v;
}
static int bare_errno;
int *__errno_location(void){return &bare_errno;}

/* ---- heap: address-ordered first-fit list with splitting and coalescing ---- */
extern char bare_heap_start[] __attribute__((visibility("hidden")));
typedef struct Block{Size size;struct Block *next;int free;}Block;   /* size excludes the header */
static Block *heap_first;static U heap_end;
#define HDR ((Size)((sizeof(Block)+15)&~(Size)15))
#define HEAP_MAX (64ULL<<20)                               /* the rest of RAM is left to the kernel: mem >> regions */
/* Interrupt handlers may allocate too: the heap runs with interrupts off and restores the previous state. */
static inline U irq_save(void){U f;__asm__ volatile(".byte 0x9c\n\tpop %0\n\tcli":"=r"(f)::"memory");return f;}   /* pushfq */
static inline void irq_restore(U f){if(f&0x200)__asm__ volatile("sti":::"memory");}
static U ram_end(void){
    u32 mem_kb=*(volatile u32 *)0x608;                     /* multiboot mem_upper, saved by the boot stub */
    U end=0x100000+(U)(mem_kb?mem_kb:15360)*1024;if(end>0x40000000ULL)end=0x40000000ULL;   /* identity map covers 1 GiB */
    return end;
}
static void heap_init(void){
    U start=((U)bare_heap_start+15)&~(U)15,end=ram_end();
    U size=(end-start)/2;if(size>HEAP_MAX)size=HEAP_MAX;
    heap_end=(start+size+4095)&~(U)4095;
    heap_first=(Block *)start;heap_first->size=heap_end-start-HDR;heap_first->next=NULL;heap_first->free=1;
}
static void *heap_take(Size n){
    if(!heap_first)heap_init();
    n=(n+15)&~(Size)15;if(!n)n=16;
    for(Block *b=heap_first;b;b=b->next){
        if(!b->free||b->size<n)continue;
        if(b->size>=n+HDR+16){Block *r=(Block *)((u8 *)b+HDR+n);r->size=b->size-n-HDR;r->next=b->next;r->free=1;b->size=n;b->next=r;}
        b->free=0;return (u8 *)b+HDR;
    }
    return NULL;
}
static void heap_give(void *p){
    if(!p)return;Block *b=(Block *)((u8 *)p-HDR);b->free=1;
    for(Block *c=heap_first;c;c=c->next){
        while(c->free&&c->next&&c->next->free){c->size+=HDR+c->next->size;c->next=c->next->next;}
    }
}
void *malloc(Size n){U f=irq_save();void *p=heap_take(n);irq_restore(f);return p;}
void free(void *p){U f=irq_save();heap_give(p);irq_restore(f);}
void *calloc(Size n,Size m){Size t=n*m;if(m&&t/m!=n)return NULL;void *p=malloc(t);if(p)memset(p,0,t);return p;}
void *realloc(void *p,Size n){
    if(!p)return malloc(n);
    U f=irq_save();Block *b=(Block *)((u8 *)p-HDR);
    if(b->size>=n){irq_restore(f);return p;}
    void *q=heap_take(n);if(q){memcpy(q,p,b->size);heap_give(p);}
    irq_restore(f);return q;
}

/* ---- formatted output: %s %c %d %i %u %x %p with l/ll/z, width, zero pad, precision on %s ---- */
typedef struct{char *buf;Size cap,len;}Out;
static void out_char(Out *o,char c){if(o->len+1<o->cap)o->buf[o->len]=c;o->len++;}
static void out_number(Out *o,U v,int neg,int base,int width,int zero,int upper){
    char tmp[24];int n=0;do{int d=(int)(v%(U)base);tmp[n++]=(char)(d<10?'0'+d:(upper?'A':'a')+d-10);v/=(U)base;}while(v);
    int total=n+(neg?1:0);
    if(!zero)for(int i=total;i<width;i++)out_char(o,' ');
    if(neg)out_char(o,'-');
    if(zero)for(int i=total;i<width;i++)out_char(o,'0');
    while(n)out_char(o,tmp[--n]);
}
static Size vformat(char *buf,Size cap,const char *f,__builtin_va_list ap){
    Out o={buf,cap,0};
    for(;*f;f++){
        if(*f!='%'){out_char(&o,*f);continue;}
        f++;int zero=0,width=0,prec=-1,longs=0;
        if(*f=='0'){zero=1;f++;}
        if(*f=='*'){width=__builtin_va_arg(ap,int);f++;}else while(*f>='0'&&*f<='9')width=width*10+(*f++-'0');
        if(*f=='.'){f++;prec=0;if(*f=='*'){prec=__builtin_va_arg(ap,int);f++;}else while(*f>='0'&&*f<='9')prec=prec*10+(*f++-'0');}
        while(*f=='l'||*f=='z'||*f=='h'){if(*f!='h')longs++;f++;}
        switch(*f){
            case 's':{const char *s=__builtin_va_arg(ap,const char *);if(!s)s="(null)";Size n=0;while(s[n]&&(prec<0||(int)n<prec))n++;
                for(int i=(int)n;i<width;i++)out_char(&o,' ');for(Size i=0;i<n;i++)out_char(&o,s[i]);break;}
            case 'c':out_char(&o,(char)__builtin_va_arg(ap,int));break;
            case 'd':case 'i':{I v=longs?__builtin_va_arg(ap,I):(I)__builtin_va_arg(ap,int);out_number(&o,v<0?(U)-v:(U)v,v<0,10,width,zero,0);break;}
            case 'u':{U v=longs?__builtin_va_arg(ap,U):(U)__builtin_va_arg(ap,unsigned);out_number(&o,v,0,10,width,zero,0);break;}
            case 'x':case 'X':{U v=longs?__builtin_va_arg(ap,U):(U)__builtin_va_arg(ap,unsigned);out_number(&o,v,0,16,width,zero,*f=='X');break;}
            case 'p':{U v=(U)__builtin_va_arg(ap,void *);out_char(&o,'0');out_char(&o,'x');out_number(&o,v,0,16,0,0,0);break;}
            case '%':out_char(&o,'%');break;
            default:out_char(&o,'%');if(*f)out_char(&o,*f);else f--;break;
        }
    }
    if(cap)o.buf[o.len<cap?o.len:cap-1]=0;
    return o.len;
}
int snprintf(char *buf,Size cap,const char *fmt,...){__builtin_va_list ap;__builtin_va_start(ap,fmt);Size n=vformat(buf,cap,fmt,ap);__builtin_va_end(ap);return (int)n;}
void *stderr;
int fprintf(void *stream,const char *fmt,...){
    (void)stream;char line[512];__builtin_va_list ap;__builtin_va_start(ap,fmt);Size n=vformat(line,sizeof line,fmt,ap);__builtin_va_end(ap);
    serial_write(line,n<sizeof line?n:sizeof line-1);return (int)n;
}
int puts(const char *s){serial_write(s,strlen(s));serial_putc('\r');serial_putc('\n');return 1;}
int putchar(int c){if(c=='\n')serial_putc('\r');serial_putc((char)c);return c;}
int fflush(void *stream){(void)stream;return 0;}

/* ---- leaving: QEMU debug-exit (iobase 0xf4), ACPI power off, then halt ---- */
void exit(int code){
    outb(0xf4,(u8)code);outw(0x604,0x2000);outw(0xb004,0x2000);outw(0x4004,0x3400);
    for(;;)__asm__ volatile("cli\n\thlt");
}

/* ---- single core: no real locks, no threads ---- */
typedef struct{int unused;}Mutex;
int pthread_mutex_init(void *m,const void *a){(void)m;(void)a;return 0;}
int pthread_mutex_lock(void *m){(void)m;return 0;}
int pthread_mutex_unlock(void *m){(void)m;return 0;}
int pthread_mutex_destroy(void *m){(void)m;return 0;}
int pthread_cond_destroy(void *c){(void)c;return 0;}
static void *tls_slot;
int pthread_key_create(unsigned *key,void (*destructor)(void *)){(void)destructor;*key=0;return 0;}
void *pthread_getspecific(unsigned key){(void)key;return tls_slot;}
int pthread_setspecific(unsigned key,const void *v){(void)key;tls_slot=(void *)v;return 0;}
int pthread_once(int *once,void (*fn)(void)){if(!*once){*once=1;fn();}return 0;}

/* ---- language level CPU access: cpu >> in/out/halt, mem >> peek/poke ---- */
I bit_cpu_in(I,I) NAME(bit_cpu_in);
I bit_cpu_in(I port,I width){
    if(port<0||port>65535)return -1;
    if(width==1)return inb((u16)port);if(width==2)return inw((u16)port);return inl((u16)port);
}
void bit_cpu_out(I,I,I) NAME(bit_cpu_out);
void bit_cpu_out(I port,I width,I value){
    if(port<0||port>65535)return;
    if(width==1)outb((u16)port,(u8)value);else if(width==2)outw((u16)port,(u16)value);else outl((u16)port,(u32)value);
}
void bit_cpu_halt(void) NAME(bit_cpu_halt);
void bit_cpu_halt(void){__asm__ volatile("hlt");}

/* ---- control registers, MSRs, TLB: raw encodings keep the assembler subset small ---- */
I bit_cpu_cr3(void) NAME(bit_cpu_cr3);
I bit_cpu_cr3(void){I v;__asm__ volatile(".byte 0x0f,0x20,0xd8":"=a"(v));return v;}               /* mov rax, cr3 */
void bit_cpu_set_cr3(I) NAME(bit_cpu_set_cr3);
void bit_cpu_set_cr3(I v){__asm__ volatile(".byte 0x0f,0x22,0xd8"::"a"(v):"memory");}              /* mov cr3, rax */
void bit_cpu_flush(I) NAME(bit_cpu_flush);
void bit_cpu_flush(I addr){__asm__ volatile(".byte 0x0f,0x01,0x3f"::"D"(addr):"memory");}          /* invlpg [rdi] */
I bit_cpu_msr(I) NAME(bit_cpu_msr);
I bit_cpu_msr(I n){U lo,hi;__asm__ volatile("rdmsr":"=a"(lo),"=d"(hi):"c"(n));return (I)((hi<<32)|(lo&0xffffffffULL));}
void bit_cpu_set_msr(I,I) NAME(bit_cpu_set_msr);
void bit_cpu_set_msr(I n,I v){__asm__ volatile("wrmsr"::"c"(n),"a"((u32)v),"d"((u32)((U)v>>32)));}
I bit_cpu_ticks(void) NAME(bit_cpu_ticks);
I bit_cpu_ticks(void){U lo,hi;__asm__ volatile("rdtsc":"=a"(lo),"=d"(hi));return (I)((hi<<32)|(lo&0xffffffffULL));}
void bit_cpu_irq(I) NAME(bit_cpu_irq);
void bit_cpu_irq(I on){if(on)__asm__ volatile("sti":::"memory");else __asm__ volatile("cli":::"memory");}

/* ---- raw memory access for kernels: mem >> read / write ---- */
I bit_mem_read(I,I) NAME(bit_mem_read);
I bit_mem_read(I addr,I width){
    if(width==1)return *(volatile u8 *)addr;if(width==4)return *(volatile u32 *)addr;return *(volatile I *)addr;
}
void bit_mem_write(I,I,I) NAME(bit_mem_write);
void bit_mem_write(I addr,I width,I v){
    if(width==1)*(volatile u8 *)addr=(u8)v;else if(width==4)*(volatile u32 *)addr=(u32)v;else *(volatile I *)addr=v;
}

/* ---- interrupts: IDT, per-vector bit handlers (functions passed as values) ---- */
typedef struct{u16 low;u16 selector;u8 ist;u8 type;u16 mid;u32 high;u32 zero;}Gate;
typedef struct{u16 limit;U base;}__attribute__((packed)) IdtPointer;
typedef struct{U r15,r14,r13,r12,r11,r10,r9,r8,rdi,rsi,rbp,rbx,rdx,rcx,rax,vector,error,rip,cs,rflags,rsp,ss;}Frame;
extern U bare_isr_table[256] __attribute__((visibility("hidden")));
static Gate idt[256] __attribute__((aligned(16)));
static void *handlers[257];                               /* 0..255 interrupt vectors, 256 = the syscall instruction */
static int idt_ready;
static I call_handler(void *fnvalue,I vector,I error,I frame){
    /* The bit function may change every caller-saved register, the argument registers included. */
    I r;__asm__ volatile("mov r10, %4\n\tmov r11, [r10]\n\tcall r11":"=a"(r),"+D"(vector),"+S"(error),"+d"(frame):"r"(fnvalue):"r10","r11","rcx","r8","r9","memory","cc");
    return r;
}
static void idt_install(void){
    for(int v=0;v<256;v++){
        U a=bare_isr_table[v];idt[v].low=(u16)a;idt[v].selector=8;idt[v].ist=0;idt[v].type=0x8e;idt[v].mid=(u16)(a>>16);idt[v].high=(u32)(a>>32);idt[v].zero=0;
    }
    static IdtPointer p;p.limit=sizeof idt-1;p.base=(U)idt;
    __asm__ volatile(".byte 0x0f,0x01,0x1f"::"D"(&p):"memory");                                       /* lidt [rdi] */
    idt_ready=1;
}
/* syscall from ring 3: switch to the kernel stack and build the same frame an interrupt would,
 * so one handler shape serves both; the return goes through iretq like any interrupt. */
__asm__(
".text\n"
".globl bare_syscall_entry\n"
"bare_syscall_entry:\n"
"    mov [rip + bare_user_rsp], rsp\n"
"    mov rsp, [rip + bare_kernel_rsp]\n"
"    sub rsp, 40\n"
"    mov [rsp], rcx\n"
"    mov qword ptr [rsp + 8], 0x23\n"
"    mov [rsp + 16], r11\n"
"    mov rcx, [rip + bare_user_rsp]\n"
"    mov [rsp + 24], rcx\n"
"    mov qword ptr [rsp + 32], 0x1b\n"
"    mov rcx, [rsp]\n"
"    push 0\n"
"    push 256\n"
"    jmp bare_isr_common\n"
);
extern void bare_syscall_entry(void) __attribute__((visibility("hidden")));
static void wrmsr(u32 n,U v){__asm__ volatile("wrmsr"::"c"(n),"a"((u32)v),"d"((u32)(v>>32)));}
static U rdmsr(u32 n){U lo,hi;__asm__ volatile("rdmsr":"=a"(lo),"=d"(hi):"c"(n));return (hi<<32)|(lo&0xffffffffULL);}
void bit_cpu_on(I,void *) NAME(bit_cpu_on);
void bit_cpu_on(I vector,void *handler){
    if(vector<0||vector>256)return;
    if(!idt_ready)idt_install();
    handlers[vector]=handler;
    if(vector==256){
        wrmsr(0xC0000081,(0x13ULL<<48)|(0x08ULL<<32));   /* STAR: kernel CS 0x08/SS 0x10, sysret base 0x13 -> CS 0x23, SS 0x1b */
        wrmsr(0xC0000082,(U)bare_syscall_entry);           /* LSTAR */
        wrmsr(0xC0000084,0x700);                           /* SFMASK: clear TF, IF, DF on entry */
        wrmsr(0xC0000080,rdmsr(0xC0000080)|1);             /* EFER.SCE */
    }
}
/* A context is the address of a saved frame; 512 bytes below it lie the saved SSE registers.
 * Interrupts, syscall, cpu >> swap and cpu >> stack all make the same shape. */
static U resume_next;static int handler_depth;
static U bare_kernel_stack_for(U frame);
U bare_interrupt(Frame *f){
    void *h=handlers[f->vector<=256?f->vector:0];
    if(h){
        U saved=resume_next;resume_next=0;handler_depth++;
        call_handler(h,(I)f->vector,(I)f->error,(I)f);
        handler_depth--;U next=resume_next;resume_next=saved;
        return next?bare_kernel_stack_for(next):(U)f;
    }
    char line[160];Size n=0;
    I cr2=0;if(f->vector==14)__asm__ volatile(".byte 0x0f,0x20,0xd0":"=a"(cr2));                       /* mov rax, cr2 */
    n=snprintf(line,sizeof line,"\nUnhandled interrupt %lld (error %lld) at 0x%llx, page-fault address 0x%llx\n",(I)f->vector,(I)f->error,f->rip,(U)cr2);
    serial_write(line,n<sizeof line?n:sizeof line-1);
    exit(255);
    return (U)f;
}

/* Width-specific entry points used by the compiler (cpu >> inb/inw/inl, outb/outw/outl; mem >> read/read8/read32 ...). */
I bit_cpu_inb(I) NAME(bit_cpu_inb);I bit_cpu_inb(I p){return bit_cpu_in(p,1);}
I bit_cpu_inw(I) NAME(bit_cpu_inw);I bit_cpu_inw(I p){return bit_cpu_in(p,2);}
I bit_cpu_inl(I) NAME(bit_cpu_inl);I bit_cpu_inl(I p){return bit_cpu_in(p,4);}
void bit_cpu_outb(I,I) NAME(bit_cpu_outb);void bit_cpu_outb(I p,I v){bit_cpu_out(p,1,v);}
void bit_cpu_outw(I,I) NAME(bit_cpu_outw);void bit_cpu_outw(I p,I v){bit_cpu_out(p,2,v);}
void bit_cpu_outl(I,I) NAME(bit_cpu_outl);void bit_cpu_outl(I p,I v){bit_cpu_out(p,4,v);}
I bit_mem_read8(I) NAME(bit_mem_read8);I bit_mem_read8(I a){return bit_mem_read(a,1);}
I bit_mem_read32(I) NAME(bit_mem_read32);I bit_mem_read32(I a){return bit_mem_read(a,4);}
I bit_mem_read64(I) NAME(bit_mem_read64);I bit_mem_read64(I a){return bit_mem_read(a,8);}
void bit_mem_write8(I,I) NAME(bit_mem_write8);void bit_mem_write8(I a,I v){bit_mem_write(a,1,v);}
void bit_mem_write32(I,I) NAME(bit_mem_write32);void bit_mem_write32(I a,I v){bit_mem_write(a,4,v);}
void bit_mem_write64(I,I) NAME(bit_mem_write64);void bit_mem_write64(I a,I v){bit_mem_write(a,8,v);}

/* ---- tasks: contexts are frames (see bare_interrupt) ---- */
typedef struct{u32 reserved0;U rsp0,rsp1,rsp2;U reserved1;U ist[7];U reserved2;u16 reserved3;u16 iomap;}__attribute__((packed)) Tss;
static Tss tss;
U bare_kernel_rsp __attribute__((used));U bare_user_rsp __attribute__((used));
/* Continuing a ring 3 frame: its interrupts and syscalls must land on the kernel stack it sits on. */
static U bare_kernel_stack_for(U frame){
    Frame *f=(Frame *)frame;
    if((f->cs&3)==3){tss.rsp0=frame+sizeof(Frame);bare_kernel_rsp=tss.rsp0;}
    return frame;
}
/* swap keeps interrupts as they are: the next context runs with the caller's interrupt flag. */
U bare_swap_to(U next,U flags){
    Frame *f=(Frame *)next;f->rflags=(f->rflags&~(U)0x200)|(flags&0x200);
    return bare_kernel_stack_for(next);
}
__asm__(
".text\n"
".globl bare_frame_return\n"
"bare_frame_return:\n"
"    lea rsp, [rax - 512]\n"
"    .byte 0x48,0x0f,0xae,0x0c,0x24\n"            /* fxrstor64 [rsp] */
"    add rsp, 512\n"
"    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop r11\n    pop r10\n    pop r9\n    pop r8\n"
"    pop rdi\n    pop rsi\n    pop rbp\n    pop rbx\n    pop rdx\n    pop rcx\n    pop rax\n"
"    add rsp, 16\n"
"    iretq\n"
".globl _bit_cpu_swap\n"
"_bit_cpu_swap:\n"                                 /* rdi = where to save this context, rsi = context to continue */
"    pop rcx\n"                                    /* return address; rsp is now 16-byte aligned */
"    mov rdx, rsp\n"
"    push 16\n"
"    push rdx\n"
"    .byte 0x9c\n"                                 /* pushfq */
"    cli\n"
"    push 8\n"
"    push rcx\n"
"    push 0\n"
"    push 0\n"
"    push rax\n    push rcx\n    push rdx\n    push rbx\n    push rbp\n    push rsi\n    push rdi\n"
"    push r8\n    push r9\n    push r10\n    push r11\n    push r12\n    push r13\n    push r14\n    push r15\n"
"    sub rsp, 512\n"
"    .byte 0x48,0x0f,0xae,0x04,0x24\n"            /* fxsave64 [rsp] */
"    lea rax, [rsp + 512]\n"
"    mov [rdi], rax\n"
"    mov rdi, rsi\n"
"    mov rsi, [rax + 152]\n"                       /* our flags, saved above */
"    call bare_swap_to\n"
"    jmp bare_frame_return\n"
".globl bare_task_entry\n"
"bare_task_entry:\n"
"    sub rsp, 8\n"
"    mov r10, r12\n"
"    mov r11, [r10]\n"
"    call r11\n"
"    call bare_task_done\n"
);
void bare_task_done(void){
    char msg[]="\nA task function returned; halting.\n";serial_write(msg,sizeof msg-1);
    exit(1);
}
extern void bare_task_entry(void) __attribute__((visibility("hidden")));
/* A new task: its frame sits at the top of the stack, its saved SSE state below it, and the
 * function's own stack below that. It starts with interrupts on when continued from a handler. */
I bit_cpu_stack(I,void *) NAME(bit_cpu_stack);
I bit_cpu_stack(I top,void *fn){
    U frame=((U)top&~(U)15)-sizeof(Frame);
    u8 *sse=(u8 *)(frame-512);memset(sse,0,512);
    *(u16 *)sse=0x37f;*(u32 *)(sse+24)=0x1f80;                                  /* default x87 control word and MXCSR */
    Frame *f=(Frame *)frame;memset(f,0,sizeof(Frame));
    f->r12=(U)fn;f->rip=(U)bare_task_entry;f->cs=8;f->rflags=0x202;f->rsp=frame-512-8;f->ss=16;
    return (I)frame;
}
void bit_cpu_resume(I) NAME(bit_cpu_resume);
void bit_cpu_resume(I frame){
    if(!handler_depth){char msg[]="\ncpu >> resume works only inside an interrupt handler; halting.\n";serial_write(msg,sizeof msg-1);exit(1);}
    resume_next=(U)frame;
}

/* ---- user mode: GDT with ring 3 segments, TSS, int 0x80 gate, jump to ring 3 ---- */
static U gdt_table[8] __attribute__((aligned(16)));
void bit_cpu_user_init(I) NAME(bit_cpu_user_init);
void bit_cpu_user_init(I kernel_stack){
    if(!idt_ready)idt_install();
    tss.rsp0=(U)kernel_stack&~(U)15;tss.iomap=sizeof(Tss);bare_kernel_rsp=tss.rsp0;
    gdt_table[0]=0;gdt_table[1]=0x00AF9A000000FFFFULL;gdt_table[2]=0x00CF92000000FFFFULL;
    gdt_table[3]=0x00CFF2000000FFFFULL;gdt_table[4]=0x00AFFA000000FFFFULL;
    U base=(U)&tss,limit=sizeof(Tss)-1;
    gdt_table[5]=(limit&0xffff)|((base&0xffffff)<<16)|(0x89ULL<<40)|(((limit>>16)&0xf)<<48)|(((base>>24)&0xff)<<56);
    gdt_table[6]=base>>32;gdt_table[7]=0;
    static IdtPointer gp;gp.limit=sizeof gdt_table-1;gp.base=(U)gdt_table;
    __asm__ volatile(".byte 0x0f,0x01,0x17"::"D"(&gp):"memory");                                       /* lgdt [rdi] */
    __asm__ volatile("mov eax, 0x28\n\t.byte 0x0f,0x00,0xd8":::"rax","memory");                      /* ltr ax */
    idt[0x80].type=0xee;                                                                              /* int 0x80 may be raised from ring 3 */
}
void bit_cpu_user(I,I) NAME(bit_cpu_user);
void bit_cpu_user(I rip,I rsp){
    __asm__ volatile("mov rax, 0x1b\n\tpush rax\n\tpush %1\n\tpush 0x202\n\tpush 0x23\n\tpush %0\n\tiretq"::"r"(rip),"r"(rsp):"rax","memory");
}

/* ---- memory map: mem >> regions ---- */
/* Triples (base, length, type) from the multiboot memory map. Type 1 is RAM the kernel may use:
 * everything below the end of the heap (low memory, the image, its stack and the heap) is cut away. */
extern void *bit_mas_new(I,I) NAME(bit_mas_new);
extern void bit_mas_add(void *,I,I) NAME(bit_mas_add);
static void region_add(void *m,U base,U len,u32 type,I line){
    if(type==1){
        if(!heap_first)heap_init();
        if(base+len<=heap_end)return;
        if(base<heap_end){len-=heap_end-base;base=heap_end;}
    }
    if(!len)return;
    bit_mas_add(m,(I)base,line);bit_mas_add(m,(I)len,line);bit_mas_add(m,(I)type,line);
}
void *bit_mem_regions(I) NAME(bit_mem_regions);
void *bit_mem_regions(I line){
    void *m=bit_mas_new(-1,0);
    u32 mbi=*(volatile u32 *)0x600;
    if(mbi&&(*(volatile u32 *)(U)mbi&(1u<<6))){
        u32 length=*(volatile u32 *)((U)mbi+44),addr=*(volatile u32 *)((U)mbi+48);
        for(u32 at=addr;at<addr+length;){
            u32 size=*(volatile u32 *)(U)at;
            U base=*(volatile U *)((U)at+4),len=*(volatile U *)((U)at+12);u32 type=*(volatile u32 *)((U)at+20);
            region_add(m,base,len,type,line);
            at+=size+4;
        }
    }else{
        region_add(m,0x100000,ram_end()-0x100000,1,line);
    }
    return m;
}
