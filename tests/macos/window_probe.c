/* Native framework events, real NSWindow raster capture; no Accessibility grant.
 * Linked by Bit's own Mach-O writer, not a system linker. */
#include "../../rt/window/macos.c"
#include <assert.h>
#include <stdio.h>
#include <setjmp.h>
#include <unistd.h>
static jmp_buf recovery;static int catching;static const char *failure;
void bit_die(const char *s,I line){(void)line;if(catching){failure=s;longjmp(recovery,1);}fprintf(stderr,"FAIL: %s\n",s);exit(1);}
void *bit_mas_register(void *p,U kind){assert(kind==(U)frame_kind);return p;}
char *bit_str_adopt(char *s){return s;}
static void free_frame(U *f){if(*(char*)f[17])free((void*)f[17]);free(f);}
static int native_queue;
static Obj string(const char *s){return S1(Obj,getclass("NSString"),"stringWithUTF8String:",const char*,s);}
static void post_key(Window *w,unsigned code,const char *chars,U flags,int down){
    Obj e=((Obj(*)(Obj,Sel,U,CGPoint,U,double,I,Obj,Obj,Obj,char,unsigned short))send_message)(
      getclass("NSEvent"),selector("keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:"),
      down?10:11,(CGPoint){0,0},flags,0,S0(I,w->object,"windowNumber"),0,string(chars),string(chars),0,code);
    assert(e);if(native_queue)S2(void,app,"postEvent:atStart:",Obj,e,char,0);else event(e);

}
static void post_mouse(Window *w,U type,int x,int y){
    Obj e=((Obj(*)(Obj,Sel,U,CGPoint,U,double,I,Obj,I,I,float))send_message)(
      getclass("NSEvent"),selector("mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:"),
      type,(CGPoint){x,w->height-y},0,0,S0(I,w->object,"windowNumber"),0,1,1,1);
    assert(e);S2(void,app,"postEvent:atStart:",Obj,e,char,0);
}
static void pixel(Obj rep,int x,int y,int red,int green,int blue){
    I stride=S0(I,rep,"bytesPerRow"),samples=S0(I,rep,"samplesPerPixel"),format=S0(I,rep,"bitmapFormat");
    unsigned char *data=S0(unsigned char*,rep,"bitmapData");
    assert(S0(I,rep,"bitsPerSample")==8&&samples==4&&(format&1)==0);
    unsigned char *p=data+y*stride+x*samples;int r=p[0],g=p[1],b=p[2];
    if(abs(r-red)>2||abs(g-green)>2||abs(b-blue)>2){fprintf(stderr,"pixel %d,%d = %d,%d,%d expected %d,%d,%d\n",x,y,r,g,b,red,green,blue);exit(1);}

}
static void capture(Window *w,const char *path){
    CGRect bounds=rect_of(w->view,"bounds");Obj rep=S1(Obj,w->view,"bitmapImageRepForCachingDisplayInRect:",CGRect,bounds);assert(rep);
    S2(void,w->view,"cacheDisplayInRect:toBitmapImageRep:",CGRect,bounds,Obj,rep);
    I pw=S0(I,rep,"pixelsWide"),ph=S0(I,rep,"pixelsHigh");double sx=(double)pw/w->width,sy=(double)ph/w->height;
    pixel(rep,(int)(20*sx),(int)(20*sy),255,64,64);pixel(rep,(int)(20*sx),(int)((w->height-20)*sy),64,128,255);
    Obj empty=S0(Obj,getclass("NSDictionary"),"dictionary");Obj data=S2(Obj,rep,"representationUsingType:properties:",U,4,Obj,empty);
    assert(S2(char,data,"writeToFile:atomically:",Obj,string(path),char,1));
}
static U shared;static int guards;
static void *other_thread(void *unused){(void)unused;Bytes b={0};
    for(int i=0;i<3;i++){catching=1;if(!setjmp(recovery)){if(i==0)bit_window_poll(shared,0);else if(i==1)bit_window_present(shared,&b,0);else bit_window_close(shared,0);assert(0);}else{assert(strstr(failure,"main thread"));guards++;}catching=0;}
    return 0;
}
int main(int argc,char **argv){
    common(0);void *pool=pool_push();
    shared=bit_window_new("Bit macOS — Привет",400,240,0);Window *w=lookup(shared,0,0);U *f=bit_window_poll(shared,0);assert(f[0]==400&&f[1]==240);free_frame(f);
    Bytes p={malloc(400*240*4),400*240*4};for(int y=0;y<240;y++)for(int x=0;x<400;x++)((unsigned*)p.data)[y*400+x]=y<120?0xffff4040:0xff4080ff;
    I args[]={400,240,40,40,0xffffffff};Geometry g={args,5,5,-1};
    assert(bit_ui_text_width("Привет","sans",20,0)>0);assert(bit_ui_text_width("","sans",20,0)==0);assert(bit_ui_font_height("mono",20,0)>=20);
    bit_ui_text(&p,&g,"Привет, macOS!\nUnicode: Жё", "sans",20,0);
    bit_window_present(shared,&p,0);capture(w,argc>1?argv[1]:"macos-window.png");free(p.data);
    post_key(w,0,"AЖ🙂\r\t",0,1);post_key(w,0,"",0,0);post_mouse(w,1,50,60);post_mouse(w,2,50,60);
    f=bit_window_poll(shared,0);fprintf(stderr,"first Unicode snapshot [%s]\n",(char*)f[17]);assert(!strcmp((char*)f[17],"AЖ🙂\n\t"));assert(f[2]==50&&f[3]==60&&f[6]&&f[7]);assert(bit_window_key(shared,65,1,0)&&bit_window_key(shared,65,2,0));free_frame(f);
    f=bit_window_poll(shared,0);assert(!*(char*)f[17]&&!f[18]&&!f[6]&&!f[7]);free_frame(f);
    /* Cocoa re-translates posted keycodes using the live layout; do not pretend
     * synthetic characters survive the native queue. Exercise that path too. */
    native_queue=1;post_key(w,0,"a",0,1);post_key(w,0,"",0,0);f=bit_window_poll(shared,0);
    assert(*(char*)f[17]&&bit_window_key(shared,65,1,0)&&bit_window_key(shared,65,2,0));
    fprintf(stderr,"native queued layout text: %s\n",(char*)f[17]);free_frame(f);native_queue=0;
    char many[601];memset(many,'x',600);many[600]=0;post_key(w,0,many,0,1);f=bit_window_poll(shared,0);assert(strlen((char*)f[17])==256&&f[18]);free_frame(f);
    U second=bit_window_new("Second",100,80,0);Window *s=lookup(second,0,0);post_key(w,0,"Ж",0,1);post_key(s,0,"Я",0,1);
    f=bit_window_poll(second,0);assert(!strcmp((char*)f[17],"Я"));free_frame(f);f=bit_window_poll(shared,0);assert(!strcmp((char*)f[17],"Ж"));free_frame(f);bit_window_close(second,0);
    post_key(w,123,"\xEF\x9C\x82",0,1);f=bit_window_poll(shared,0);assert(!*(char*)f[17]&&bit_window_key(shared,37,1,0));free_frame(f);
    S1(void,w->object,"setContentSize:",CGSize,((CGSize){500,320}));f=bit_window_poll(shared,0);assert(f[0]==500&&f[1]==320&&f[14]);free_frame(f);
    S1(void,w->object,"performClose:",Obj,0);f=bit_window_poll(shared,0);assert(f[15]&&bit_window_alive(shared,0));free_frame(f);
    pthread_t thread;assert(!pthread_create(&thread,0,other_thread,0));pthread_join(thread,0);assert(guards==3);
    U stale=shared;bit_window_close(shared,0);assert(!bit_window_alive(stale,0));
    for(int i=0;i<100;i++){U h=bit_window_new("Lifecycle",64,64,0);U *frame=bit_window_poll(h,0);free_frame(frame);bit_window_close(stale,0);assert(bit_window_alive(h,0));bit_window_close(h,0);}
    for(size_t i=0;i<slot_count;i++)assert(!slots[i].window);
    catching=1;if(!setjmp(recovery)){bit_ui_font_height("bit-no-such-font-92741",20,0);assert(0);}else assert(strstr(failure,"invalid or not installed"));catching=0;
    for(int i=0;i<1000;i++)assert(bit_ui_text_width("Abg Привет",i%2?"sans":"mono",18,0)>0);
    pool_pop(pool);puts("macOS: image orientation, Cyrillic, text/events, overflow, windows, resize, close, 3 thread guards, 100 lifecycle and 1000 font cycles passed");return 0;
}
