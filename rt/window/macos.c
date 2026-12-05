/* Native Cocoa/CoreText bridge. Generated assembly is embedded by Bit; clang is
 * a maintenance tool, never a dependency of bitc build or an installed program. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <dlfcn.h>
#include <pthread.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
typedef uint64_t U; typedef int64_t I; typedef void *Obj; typedef void *Sel;
extern void bit_die(const char *,I) __asm__("_bit_die") __attribute__((noreturn));
extern void *bit_mas_register(void *,U) __asm__("_bit_mas_register");
extern char *bit_str_adopt(char *) __asm__("_bit_str_adopt");
typedef struct { unsigned char *data; U length; } Bytes;
typedef struct { I *data; U length,capacity; I limit; } Geometry;
typedef struct Window { Obj object,view; U token,frame; int width,height,polled_width,polled_height,polled;
    int x,y,resized,requested; I wheel; unsigned char held[256],pressed[256],released[256],down[256],kp[256],kr[256];
    unsigned char mouse[3],mp[3],mr[3]; char text[1025]; unsigned text_bytes,text_count,overflow;
    unsigned char *pixels; CGImageRef image; int pw,ph;
} Window;
typedef struct { Window *window; unsigned generation; } Slot;
static Slot *slots; static size_t slot_count; static Obj app;static void *send_message,*send_stret;
static Obj (*getclass)(const char *);static Sel (*selector)(const char *);
static Obj (*allocate_class)(Obj,const char *,size_t);static void (*register_class)(Obj);
static int (*add_method)(Obj,Sel,void *,const char *);static int (*add_ivar)(Obj,const char *,size_t,unsigned char,const char *);
static void *(*get_ivar)(Obj,const char *,void **);static void *(*set_ivar)(Obj,const char *,void *);
static void *(*pool_push)(void);static void (*pool_pop)(void *);
static Obj window_class,view_class;
#define S0(R,o,n) ((R(*)(Obj,Sel))send_message)(o,selector(n))
#define S1(R,o,n,T,a) ((R(*)(Obj,Sel,T))send_message)(o,selector(n),a)
#define S2(R,o,n,T,a,V,b) ((R(*)(Obj,Sel,T,V))send_message)(o,selector(n),a,b)
#define F(name) __typeof__(&name) f_##name
static F(CFRunLoopRunInMode);static CFStringRef default_mode;
static F(CFRelease);static F(CFStringCreateWithCString);static F(CFStringCompare);static F(CFDictionaryCreate);
static F(CFAttributedStringCreate);static F(CTFontCreateWithName);static F(CTFontCopyFamilyName);
static F(CTFontGetAscent);static F(CTFontGetDescent);static F(CTFontGetLeading);static F(CTLineCreateWithAttributedString);
static F(CTLineGetTypographicBounds);static F(CTLineDraw);static F(CGColorSpaceCreateDeviceRGB);static F(CGColorSpaceCreateDeviceGray);
static F(CGColorSpaceCreateWithName);static CFStringRef srgb_name;
static F(CGColorSpaceRelease);static F(CGDataProviderCreateWithData);static F(CGDataProviderRelease);
static F(CGImageCreate);static F(CGImageRelease);static F(CGContextDrawImage);static F(CGContextSaveGState);
static F(CGContextRestoreGState);static F(CGContextTranslateCTM);static F(CGContextScaleCTM);
static F(CGBitmapContextCreate);static F(CGContextRelease);static F(CGContextSetGrayFillColor);static F(CGContextSetTextPosition);
static CFStringRef font_attribute,color_attribute;static CFBooleanRef true_value;static const CFDictionaryKeyCallBacks *dict_keys;static const CFDictionaryValueCallBacks *dict_values;
static pthread_once_t common_once=PTHREAD_ONCE_INIT;static int ready;
static void initialize_common(void){
    void *objc=dlopen("/usr/lib/libobjc.A.dylib",RTLD_LAZY|RTLD_LOCAL);
    void *cocoa=dlopen("/System/Library/Frameworks/AppKit.framework/AppKit",RTLD_LAZY|RTLD_LOCAL);
    void *cf=dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",RTLD_LAZY|RTLD_LOCAL);
    void *ct=dlopen("/System/Library/Frameworks/CoreText.framework/CoreText",RTLD_LAZY|RTLD_LOCAL);
    void *cg=dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",RTLD_LAZY|RTLD_LOCAL);
    if(!objc||!cocoa||!cf||!ct||!cg)return;
#define O(field,name) field=dlsym(objc,name);if(!field)return
    O(send_message,"objc_msgSend");O(getclass,"objc_getClass");O(selector,"sel_registerName");
    O(allocate_class,"objc_allocateClassPair");O(register_class,"objc_registerClassPair");O(add_method,"class_addMethod");O(add_ivar,"class_addIvar");
    O(get_ivar,"object_getInstanceVariable");O(set_ivar,"object_setInstanceVariable");O(pool_push,"objc_autoreleasePoolPush");O(pool_pop,"objc_autoreleasePoolPop");
#ifdef __x86_64__
    O(send_stret,"objc_msgSend_stret");
#endif
#undef O
#define L(lib,name) f_##name=dlsym(lib,#name);if(!f_##name)return
    L(cf,CFRunLoopRunInMode);L(cf,CFRelease);L(cf,CFStringCreateWithCString);L(cf,CFStringCompare);L(cf,CFDictionaryCreate);L(cf,CFAttributedStringCreate);
    L(ct,CTFontCreateWithName);L(ct,CTFontCopyFamilyName);L(ct,CTFontGetAscent);L(ct,CTFontGetDescent);L(ct,CTFontGetLeading);
    L(ct,CTLineCreateWithAttributedString);L(ct,CTLineGetTypographicBounds);L(ct,CTLineDraw);
    L(cg,CGColorSpaceCreateDeviceRGB);L(cg,CGColorSpaceCreateWithName);L(cg,CGColorSpaceCreateDeviceGray);L(cg,CGColorSpaceRelease);
    L(cg,CGDataProviderCreateWithData);L(cg,CGDataProviderRelease);L(cg,CGImageCreate);L(cg,CGImageRelease);
    L(cg,CGContextDrawImage);L(cg,CGContextSaveGState);L(cg,CGContextRestoreGState);L(cg,CGContextTranslateCTM);L(cg,CGContextScaleCTM);
    L(cg,CGBitmapContextCreate);L(cg,CGContextRelease);L(cg,CGContextSetGrayFillColor);L(cg,CGContextSetTextPosition);
#undef L
    void *a=dlsym(ct,"kCTFontAttributeName"),*b=dlsym(ct,"kCTForegroundColorFromContextAttributeName");
    dict_keys=dlsym(cf,"kCFTypeDictionaryKeyCallBacks");dict_values=dlsym(cf,"kCFTypeDictionaryValueCallBacks");
    if(!a||!b||!dict_keys||!dict_values)return;font_attribute=*(CFStringRef*)a;color_attribute=*(CFStringRef*)b;void *truth=dlsym(cf,"kCFBooleanTrue");if(!truth)return;true_value=*(CFBooleanRef*)truth;void *rgb=dlsym(cg,"kCGColorSpaceSRGB");if(!rgb)return;srgb_name=*(CFStringRef*)rgb;void *mode=dlsym(cf,"kCFRunLoopDefaultMode");if(!mode)return;default_mode=*(CFStringRef*)mode;ready=1;
}
static void common(I line){pthread_once(&common_once,initialize_common);if(!ready)bit_die("macOS graphics APIs are unavailable",line);}
static CGRect rect_of(Obj o,const char *name){
#ifdef __x86_64__
    CGRect r;((void(*)(CGRect *,Obj,Sel))send_stret)(&r,o,selector(name));return r;
#else
    return S0(CGRect,o,name);
#endif
}
static Window *from_object(Obj o){Window *w=0;if(o)get_ivar(o,"bitWindow",(void**)&w);return w;}
static char flipped(Obj o,Sel s){(void)o;(void)s;return 1;}
static void ignore_event(Obj o,Sel s,Obj event){(void)o;(void)s;(void)event;}
static char should_close(Obj o,Sel s,Obj sender){(void)s;(void)sender;Window *w=from_object(o);if(w)w->requested=1;return 0;}
static void lose_focus(Obj o,Sel s,Obj event){
    (void)s;(void)event;Window *w=from_object(o);if(!w)return;
    for(int i=0;i<256;i++){if(w->held[i])w->released[i]=1;w->held[i]=0;}
    for(int i=0;i<3;i++){if(w->mouse[i])w->mr[i]=1;w->mouse[i]=0;}
}
static void display(Obj o,Sel s,CGRect dirty){
    (void)s;(void)dirty;Window *w=from_object(S0(Obj,o,"window"));if(!w||!w->pixels||!w->pw||!w->ph)return;
    Obj context=S0(Obj,getclass("NSGraphicsContext"),"currentContext");CGContextRef dc=S0(CGContextRef,context,"CGContext");if(!dc)return;
    if(w->image){f_CGContextSaveGState(dc);f_CGContextTranslateCTM(dc,0,w->ph);f_CGContextScaleCTM(dc,1,-1);
        f_CGContextDrawImage(dc,(CGRect){{0,0},{w->pw,w->ph}},w->image);f_CGContextRestoreGState(dc);}

}
static void initialize_app(I line){
    common(line);if(!pthread_main_np())bit_die("macOS windows must run on the main thread",line);if(app)return;
    window_class=allocate_class(getclass("NSWindow"),"BitNativeWindow",0);
    view_class=allocate_class(getclass("NSView"),"BitNativeView",0);
    if(!window_class||!view_class)bit_die("cannot register macOS window classes",line);
    add_ivar(window_class,"bitWindow",sizeof(void*),3,"^v");
    add_method(window_class,selector("windowShouldClose:"),(void*)should_close,"c@:@");
    add_method(window_class,selector("windowDidResignKey:"),(void*)lose_focus,"v@:@");
    add_method(view_class,selector("isFlipped"),(void*)flipped,"c@:");
    add_method(view_class,selector("acceptsFirstResponder"),(void*)flipped,"c@:");
    add_method(view_class,selector("acceptsFirstMouse:"),(void*)flipped,"c@:@");
    add_method(view_class,selector("drawRect:"),(void*)display,"v@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    add_method(view_class,selector("keyDown:"),(void*)ignore_event,"v@:@");
    add_method(view_class,selector("keyUp:"),(void*)ignore_event,"v@:@");
    register_class(window_class);register_class(view_class);
    void *pool=pool_push();
    app=S0(Obj,getclass("NSApplication"),"sharedApplication");
    S1(char,app,"setActivationPolicy:",I,0);S0(void,app,"finishLaunching");pool_pop(pool);
}
static void dimensions(Window *w,int *width,int *height){
    if(S0(char,w->object,"isMiniaturized")){*width=*height=0;return;}
    CGRect r=rect_of(w->view,"bounds");*width=(int)r.size.width;*height=(int)r.size.height;
}
static Window *lookup(U token,I line,int missing){
    if(!pthread_main_np())bit_die("macOS windows must run on the main thread",line);
    unsigned index=(unsigned)token,gen=(unsigned)(token>>32);Window *w=0;
    if(index && index<=slot_count && slots[index-1].generation==gen)w=slots[index-1].window;
    if(!w&&!missing)bit_die("window is closed or stale",line);return w;
}
static void scalar(Window *w,unsigned c){
    if(c>0x10ffff || (c>=0xd800&&c<=0xdfff))c=0xfffd;if(c==13)c=10;
    if((c<32&&c!=9&&c!=10)||(c>=127&&c<160))return;
    if(w->text_count>=256){w->overflow=1;return;}unsigned n=w->text_bytes;
    if(c<128)w->text[n++]=(char)c;
    else if(c<2048){w->text[n++]=(char)(192|(c>>6));w->text[n++]=(char)(128|(c&63));}
    else if(c<65536){w->text[n++]=(char)(224|(c>>12));w->text[n++]=(char)(128|((c>>6)&63));w->text[n++]=(char)(128|(c&63));}
    else {w->text[n++]=(char)(240|(c>>18));w->text[n++]=(char)(128|((c>>12)&63));w->text[n++]=(char)(128|((c>>6)&63));w->text[n++]=(char)(128|(c&63));}
    w->text_bytes=n;w->text[n]=0;w->text_count++;
}
static void typed(Window *w,Obj string){
    const unsigned char *p=S0(const unsigned char*,string,"UTF8String");if(!p)return;
    while(*p){unsigned c=*p++,n=0;if(c>=240){c&=7;n=3;}else if(c>=224){c&=15;n=2;}else if(c>=192){c&=31;n=1;}
        while(n--&&*p)c=(c<<6)|(*p++&63);scalar(w,c);}
}
static unsigned keycode(unsigned k){
    static const unsigned char codes[128]={
      [0]=65,[1]=83,[2]=68,[3]=70,[4]=72,[5]=71,[6]=90,[7]=88,[8]=67,[9]=86,[11]=66,
      [12]=81,[13]=87,[14]=69,[15]=82,[16]=89,[17]=84,[18]=49,[19]=50,[20]=51,[21]=52,[22]=54,[23]=53,
      [24]=187,[25]=57,[26]=55,[27]=189,[28]=56,[29]=48,[30]=221,[31]=79,[32]=85,[33]=219,[34]=73,[35]=80,
      [36]=13,[76]=13,[37]=76,[38]=74,[39]=222,[40]=75,[41]=186,[42]=220,[43]=188,[44]=191,[45]=78,[46]=77,[47]=190,
      [48]=9,[49]=32,[50]=192,[51]=8,[53]=27,[55]=17,[54]=17,[56]=16,[60]=16,[58]=18,[61]=18,[59]=17,[62]=17,
      [115]=36,[116]=33,[117]=46,[119]=35,[121]=34,[123]=37,[124]=39,[125]=40,[126]=38,
      [122]=112,[120]=113,[99]=114,[118]=115,[96]=116,[97]=117,[98]=118,[100]=119,[101]=120,[109]=121,[103]=122,[111]=123};
    return k<128?codes[k]:0;
}
static void key(Window *w,unsigned code,int down){if(!code)return;if(down&&!w->held[code])w->pressed[code]=1;if(!down&&w->held[code])w->released[code]=1;w->held[code]=down;}
static void event(Obj e){
    I type=S0(I,e,"type");Obj characters=type==10?S0(Obj,e,"characters"):0;Obj object=S0(Obj,e,"window");Window *w=from_object(object);if(!w)return;
    if(type==10||type==11||type==12){
        U flags=S0(U,e,"modifierFlags");key(w,16,(flags&(1UL<<17))!=0);key(w,17,(flags&((1UL<<18)|(1UL<<20)))!=0);key(w,18,(flags&(1UL<<19))!=0);
        if(type!=12){unsigned code=keycode(S0(unsigned short,e,"keyCode"));key(w,code,type==10);
            if(type==10 && !(flags&((1UL<<18)|(1UL<<20))) && code!=8 && code!=27 && code!=46 && !(code>=33&&code<=40) && !(code>=112&&code<=123))typed(w,characters);}
    }
    if(type==1||type==2||type==3||type==4||type==5||type==6||type==7||type==22||type==25||type==26||type==27){
        CGPoint p=S0(CGPoint,e,"locationInWindow");int width,height;dimensions(w,&width,&height);w->x=(int)floor(p.x);w->y=(int)floor(height-p.y);
        int button=type==1||type==2?0:type==3||type==4?1:type==25||type==26?2:-1;
        if(button>=0){int down=type==1||type==3||type==25;if(down&&!w->mouse[button])w->mp[button]=1;if(!down&&w->mouse[button])w->mr[button]=1;w->mouse[button]=down;}
        if(type==22){double delta=S0(double,e,"scrollingDeltaY");if(delta>1000)delta=1000;if(delta< -1000)delta= -1000;w->wheel+=(int)(delta*120);}
    }
}
U bit_window_new(const char *title,I width,I height,I line){
    initialize_app(line);if(width<1||height<1||width>32768||height>32768)bit_die("window dimensions must be in 1..32768",line);
    void *pool=pool_push();Obj label=S1(Obj,getclass("NSString"),"stringWithUTF8String:",const char*,title);
    if(!label){pool_pop(pool);bit_die("window title must be valid UTF-8",line);}
    Window *w=calloc(1,sizeof(*w));if(!w){pool_pop(pool);bit_die("cannot allocate window",line);}
    size_t index=0;while(index<slot_count&&slots[index].window)index++;
    if(index==slot_count){Slot *grown=realloc(slots,(slot_count+1)*sizeof(*slots));if(!grown){free(w);pool_pop(pool);bit_die("cannot allocate window registry",line);}slots=grown;slots[index]=(Slot){0};slot_count++;}
    if(++slots[index].generation==0)++slots[index].generation;w->token=((U)slots[index].generation<<32)|(index+1);
    Obj object=S0(Obj,window_class,"alloc");
    w->object=((Obj(*)(Obj,Sel,CGRect,U,U,char))send_message)(object,selector("initWithContentRect:styleMask:backing:defer:"),(CGRect){{0,0},{width,height}},15,2,0);
    if(!w->object){free(w);pool_pop(pool);bit_die("cannot create window",line);}
    set_ivar(w->object,"bitWindow",w);S1(void,w->object,"setReleasedWhenClosed:",char,0);
    w->view=((Obj(*)(Obj,Sel,CGRect))send_message)(S0(Obj,view_class,"alloc"),selector("initWithFrame:"),(CGRect){{0,0},{width,height}});
    if(!w->view){set_ivar(w->object,"bitWindow",0);S0(void,w->object,"close");S0(void,w->object,"release");free(w);pool_pop(pool);bit_die("cannot create window view",line);}
    S1(void,w->object,"setContentView:",Obj,w->view);S0(void,w->view,"release");S1(void,w->object,"setDelegate:",Obj,w->object);
    S1(void,w->object,"setTitle:",Obj,label);S0(void,w->object,"center");S1(char,w->object,"makeFirstResponder:",Obj,w->view);
    S1(void,w->object,"makeKeyAndOrderFront:",Obj,0);S1(void,app,"activateIgnoringOtherApps:",char,1);
    slots[index].window=w;w->width=(int)width;w->height=(int)height;pool_pop(pool);return w->token;
}
U bit_window_alive(U token,I line){Window *w=lookup(token,line,1);return w!=0;}
static const U frame_kind[20]={19,[18]=1};
void *bit_window_poll(U token,I line){
    Window *w=lookup(token,line,0);void *pool=pool_push();Obj date=S0(Obj,getclass("NSDate"),"distantPast");
    Obj mode=(Obj)default_mode;
    for(unsigned i=0;i<16 && f_CFRunLoopRunInMode(default_mode,0,1)==kCFRunLoopRunHandledSource;i++){}
    for(unsigned i=0;i<4096;i++){
        Obj e=((Obj(*)(Obj,Sel,U,Obj,Obj,char))send_message)(app,selector("nextEventMatchingMask:untilDate:inMode:dequeue:"),~(U)0,date,mode,1);
        if(!e)break;event(e);S1(void,app,"sendEvent:",Obj,e);
    }
    S0(void,app,"updateWindows");int width,height;dimensions(w,&width,&height);
    if(width!=w->width||height!=w->height)w->resized=1;w->width=width;w->height=height;
    U *f=calloc(19,sizeof(U));if(!f){pool_pop(pool);bit_die("cannot allocate window frame",line);}
    f[0]=width;f[1]=height;f[2]=(I)w->x;f[3]=(I)w->y;f[4]=(I)w->wheel;
    for(int i=0;i<3;i++){f[5+i*3]=w->mouse[i];f[6+i*3]=w->mp[i];f[7+i*3]=w->mr[i];}
    f[14]=w->resized;f[15]=w->requested;f[16]=++w->frame;
    if(w->text_bytes){char *text=malloc(w->text_bytes+1);if(!text){free(f);pool_pop(pool);bit_die("cannot allocate window text",line);}memcpy(text,w->text,w->text_bytes+1);f[17]=(U)bit_str_adopt(text);}else f[17]=(U)"";
    f[18]=w->overflow;w->text_bytes=w->text_count=w->overflow=0;w->text[0]=0;
    memcpy(w->down,w->held,256);memcpy(w->kp,w->pressed,256);memcpy(w->kr,w->released,256);
    memset(w->pressed,0,256);memset(w->released,0,256);memset(w->mp,0,3);memset(w->mr,0,3);
    w->resized=w->requested=w->wheel=0;w->polled_width=width;w->polled_height=height;w->polled=1;
    pool_pop(pool);return bit_mas_register(f,(U)frame_kind);
}
U bit_window_key(U token,I code,U mode,I line){Window *w=lookup(token,line,0);if(code<0||code>255)bit_die("key code must be in 0..255",line);if(!w->polled)bit_die("poll window before reading keys",line);return mode==0?w->down[code]:mode==1?w->kp[code]:w->kr[code];}
static void pixels_done(void *info,const void *data,size_t length){(void)info;(void)length;free((void*)data);}
void bit_window_present(U token,Bytes *pixels,I line){
    Window *w=lookup(token,line,0);int width,height;dimensions(w,&width,&height);
    if(!w->polled)bit_die("poll window before presenting",line);
    if(width!=w->polled_width||height!=w->polled_height)bit_die("window resized since poll; poll again",line);
    size_t length=(size_t)width*height*4;if(!pixels||pixels->length!=length||(length&&!pixels->data))bit_die("frame buffer size must equal width*height*4",line);
    unsigned char *copy=length?malloc(length):0;if(length&&!copy)bit_die("cannot allocate window image",line);if(length)memcpy(copy,pixels->data,length);
    CGImageRef image=0;
    if(length){
        CGColorSpaceRef colors=f_CGColorSpaceCreateWithName(srgb_name);
        CGDataProviderRef data=f_CGDataProviderCreateWithData(0,copy,length,pixels_done);
        if(!data)free(copy);
        if(colors&&data)image=f_CGImageCreate(width,height,8,32,width*4,colors,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little,data,0,0,kCGRenderingIntentDefault);
        if(data)f_CGDataProviderRelease(data);if(colors)f_CGColorSpaceRelease(colors);
        if(!image)bit_die("cannot allocate window image",line);
    }
    if(w->image)f_CGImageRelease(w->image);w->image=image;w->pixels=copy;w->pw=width;w->ph=height;void *pool=pool_push();S1(void,w->view,"setNeedsDisplay:",char,1);S0(void,w->view,"displayIfNeeded");pool_pop(pool);
}
void bit_window_close(U token,I line){
    Window *w=lookup(token,line,1);if(!w)return;void *pool=pool_push();
    S1(void,w->object,"setDelegate:",Obj,0);set_ivar(w->object,"bitWindow",0);S1(void,w->object,"orderOut:",Obj,0);S0(void,w->object,"close");S0(void,w->object,"release");
    slots[(unsigned)token-1].window=0;if(w->image)f_CGImageRelease(w->image);free(w);pool_pop(pool);
}
static CTFontRef font_open(const char *family,I size,I line){
    if(!strcmp(family,"sans"))family="Helvetica";else if(!strcmp(family,"mono"))family="Menlo";else if(!strcmp(family,"serif"))family="Times";
    common(line);if(size<6||size>256)bit_die("font size must be in 6..256 pixels",line);
    if(strlen(family)>255)bit_die("font family is invalid or not installed",line);
    CFStringRef name=f_CFStringCreateWithCString(0,family,kCFStringEncodingUTF8);if(!name)bit_die("font family must be valid UTF-8",line);
    CTFontRef font=f_CTFontCreateWithName(name,(CGFloat)size,0);CFStringRef actual=font?f_CTFontCopyFamilyName(font):0;
    int ok=actual && f_CFStringCompare(name,actual,kCFCompareCaseInsensitive)==kCFCompareEqualTo;
    if(actual)f_CFRelease(actual);f_CFRelease(name);if(!ok){if(font)f_CFRelease(font);bit_die("font family is invalid or not installed",line);}return font;
}
I bit_ui_font_height(const char *family,I size,I line){CTFontRef font=font_open(family,size,line);double height=f_CTFontGetAscent(font)+f_CTFontGetDescent(font)+f_CTFontGetLeading(font);f_CFRelease(font);return (I)ceil(height);}
static CTLineRef make_line(CTFontRef font,const char *text,size_t length){
    char *part=malloc(length+1);if(!part)return 0;memcpy(part,text,length);part[length]=0;
    CFStringRef s=f_CFStringCreateWithCString(0,part,kCFStringEncodingUTF8);free(part);if(!s)return 0;
    const void *keys[2]={font_attribute,color_attribute},*values[2]={font,true_value};CFDictionaryRef attributes=f_CFDictionaryCreate(0,keys,values,2,dict_keys,dict_values);
    CFAttributedStringRef attr=attributes?f_CFAttributedStringCreate(0,s,attributes):0;CTLineRef l=attr?f_CTLineCreateWithAttributedString(attr):0;
    if(attr)f_CFRelease(attr);if(attributes)f_CFRelease(attributes);f_CFRelease(s);return l;
}
I bit_ui_text_width(const char *text,const char *family,I size,I line){
    CTFontRef font=font_open(family,size,line);if(strlen(text)>1048576){f_CFRelease(font);bit_die("text exceeds one MiB of UTF-8",line);}
    double width=0;const char *p=text;do {const char *end=strchr(p,'\n');size_t n=end?(size_t)(end-p):strlen(p);CTLineRef l=make_line(font,p,n);
        if(!l){f_CFRelease(font);bit_die("cannot measure text; expected valid UTF-8",line);}double value=f_CTLineGetTypographicBounds(l,0,0,0);if(value>width)width=value;f_CFRelease(l);if(!end)break;p=end+1;
    }while(1);f_CFRelease(font);return (I)ceil(width);
}
void bit_ui_text(Bytes *pixels,Geometry *g,const char *text,const char *family,I size,I line){
    if(!pixels||!g||g->length!=5)bit_die("text geometry requires width, height, x, y and color",line);
    I width=g->data[0],height=g->data[1],x=g->data[2],y=g->data[3],color=g->data[4];
    if(width<0||height<0||width>32768||height>32768||pixels->length!=(U)width*height*4||(pixels->length&&!pixels->data))bit_die("text buffer dimensions do not match its byte length",line);
    if(x< -1000000000||x>1000000000||y< -1000000000||y>1000000000)bit_die("text coordinates are outside the supported range",line);
    if(color<0||(U)color>0xffffffffu)bit_die("text color must be in 0x00000000..0xFFFFFFFF",line);
    CTFontRef font=font_open(family,size,line);if(strlen(text)>1048576){f_CFRelease(font);bit_die("text exceeds one MiB of UTF-8",line);}
    if(!*text||!width||!height){f_CFRelease(font);return;}
    /* Allocate only the visible surface, with checked dimensions; independent of
     * font extents so negative coordinates are clipped without pointer overflow. */
    unsigned char *mask=calloc((size_t)width,height);CGColorSpaceRef colors=f_CGColorSpaceCreateDeviceGray();
    CGContextRef dc=mask?f_CGBitmapContextCreate(mask,width,height,8,width,colors,kCGImageAlphaNone):0;
    if(colors)f_CGColorSpaceRelease(colors);if(!dc){free(mask);f_CFRelease(font);bit_die("cannot allocate text mask",line);}
    f_CGContextSetGrayFillColor(dc,1,1);double rowheight=ceil(f_CTFontGetAscent(font)+f_CTFontGetDescent(font)+f_CTFontGetLeading(font));double baseline=height-y-f_CTFontGetAscent(font);
    const char *p=text;int failed=0;
    do {const char *end=strchr(p,'\n');size_t n=end?(size_t)(end-p):strlen(p);CTLineRef l=make_line(font,p,n);
        if(!l){failed=1;break;}f_CGContextSetTextPosition(dc,x,baseline);f_CTLineDraw(l,dc);f_CFRelease(l);if(!end)break;p=end+1;baseline-=rowheight;
    }while(1);
    f_CGContextRelease(dc);f_CFRelease(font);
    if(!failed)for(I row=0;row<height;row++)for(I col=0;col<width;col++){
        unsigned coverage=mask[(size_t)row*width+col];if(!coverage)continue;unsigned char *dst=pixels->data+((size_t)row*width+col)*4;
        for(unsigned c=0;c<3;c++){unsigned ink=((U)color>>(c*8))&255;dst[c]=(unsigned char)((ink*coverage+dst[c]*(255-coverage)+127)/255);}dst[3]=(unsigned char)((U)color>>24);
    }
    free(mask);if(failed)bit_die("cannot render text; expected valid UTF-8",line);
}
