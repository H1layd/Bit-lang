/* Native Windows windows. Checked-in assembly is embedded by bitc.
 * Win32 callbacks use the Windows ABI; Bit-facing entry points use System V. */
#define UNICODE 1
#define _UNICODE 1
#define WINVER 0x0A00
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define BITABI __attribute__((sysv_abi))
#define EXPORT(n) __asm__("_" #n)
typedef uint64_t U;
typedef int64_t I;
extern void bit_die(const char *, I) EXPORT(bit_die) BITABI __attribute__((noreturn));
extern void bit_lock(void) EXPORT(bit_lock) BITABI;
extern void bit_unlock(void) EXPORT(bit_unlock) BITABI;
extern void *bit_mas_register(void *, U) EXPORT(bit_mas_register) BITABI;
extern char *bit_str_adopt(char *) __asm__("_bit_str_adopt") BITABI;

typedef struct {
    __typeof__(&GetClientRect) GetClientRect;
    __typeof__(&IsIconic) IsIconic;
    __typeof__(&FillRect) FillRect;
    __typeof__(&GetWindowLongPtrW) GetWindowLongPtrW;
    __typeof__(&SetWindowLongPtrW) SetWindowLongPtrW;
    __typeof__(&DefWindowProcW) DefWindowProcW;
    __typeof__(&SetCapture) SetCapture;
    __typeof__(&ReleaseCapture) ReleaseCapture;
    __typeof__(&BeginPaint) BeginPaint;
    __typeof__(&EndPaint) EndPaint;
    __typeof__(&RegisterClassExW) RegisterClassExW;
    __typeof__(&LoadCursorW) LoadCursorW;
    __typeof__(&AdjustWindowRectEx) AdjustWindowRectEx;
    __typeof__(&CreateWindowExW) CreateWindowExW;
    __typeof__(&ShowWindow) ShowWindow;
    __typeof__(&UpdateWindow) UpdateWindow;
    __typeof__(&PeekMessageW) PeekMessageW;
    __typeof__(&TranslateMessage) TranslateMessage;
    __typeof__(&DispatchMessageW) DispatchMessageW;
    __typeof__(&SetThreadDpiAwarenessContext) SetThreadDpiAwarenessContext;
    __typeof__(&GetDC) GetDC;
    __typeof__(&ReleaseDC) ReleaseDC;
    __typeof__(&DestroyWindow) DestroyWindow;
    __typeof__(&SetDIBitsToDevice) SetDIBitsToDevice;
    __typeof__(&GetStockObject) GetStockObject;
    __typeof__(&CreateCompatibleDC) CreateCompatibleDC;
    __typeof__(&CreateFontW) CreateFontW;
    __typeof__(&GetTextMetricsW) GetTextMetricsW;
    __typeof__(&GetTextFaceW) GetTextFaceW;
    __typeof__(&SelectObject) SelectObject;
    __typeof__(&DeleteObject) DeleteObject;
    __typeof__(&DeleteDC) DeleteDC;
    __typeof__(&CreateDIBSection) CreateDIBSection;
    __typeof__(&SetTextColor) SetTextColor;
    __typeof__(&SetBkColor) SetBkColor;
    __typeof__(&SetBkMode) SetBkMode;
    __typeof__(&GdiFlush) GdiFlush;
    __typeof__(&DrawTextW) DrawTextW;
    __typeof__(&CompareStringOrdinal) CompareStringOrdinal;
} WindowAPI;
static WindowAPI api;
static INIT_ONCE api_once = INIT_ONCE_STATIC_INIT;
static int api_ready;
static BOOL CALLBACK initialize_api(PINIT_ONCE once, PVOID parameter, PVOID *context) {
    HMODULE user=LoadLibraryW(L"user32.dll"), gdi=LoadLibraryW(L"gdi32.dll");
    (void)once; (void)parameter; (void)context;
    if (!user || !gdi) goto failed;
    api.GetClientRect=(__typeof__(api.GetClientRect))GetProcAddress(user,"GetClientRect"); if (!api.GetClientRect) goto failed;
    api.IsIconic=(__typeof__(api.IsIconic))GetProcAddress(user,"IsIconic"); if (!api.IsIconic) goto failed;
    api.FillRect=(__typeof__(api.FillRect))GetProcAddress(user,"FillRect"); if (!api.FillRect) goto failed;
    api.GetWindowLongPtrW=(__typeof__(api.GetWindowLongPtrW))GetProcAddress(user,"GetWindowLongPtrW"); if (!api.GetWindowLongPtrW) goto failed;
    api.SetWindowLongPtrW=(__typeof__(api.SetWindowLongPtrW))GetProcAddress(user,"SetWindowLongPtrW"); if (!api.SetWindowLongPtrW) goto failed;
    api.DefWindowProcW=(__typeof__(api.DefWindowProcW))GetProcAddress(user,"DefWindowProcW"); if (!api.DefWindowProcW) goto failed;
    api.SetCapture=(__typeof__(api.SetCapture))GetProcAddress(user,"SetCapture"); if (!api.SetCapture) goto failed;
    api.ReleaseCapture=(__typeof__(api.ReleaseCapture))GetProcAddress(user,"ReleaseCapture"); if (!api.ReleaseCapture) goto failed;
    api.BeginPaint=(__typeof__(api.BeginPaint))GetProcAddress(user,"BeginPaint"); if (!api.BeginPaint) goto failed;
    api.EndPaint=(__typeof__(api.EndPaint))GetProcAddress(user,"EndPaint"); if (!api.EndPaint) goto failed;
    api.RegisterClassExW=(__typeof__(api.RegisterClassExW))GetProcAddress(user,"RegisterClassExW"); if (!api.RegisterClassExW) goto failed;
    api.LoadCursorW=(__typeof__(api.LoadCursorW))GetProcAddress(user,"LoadCursorW"); if (!api.LoadCursorW) goto failed;
    api.AdjustWindowRectEx=(__typeof__(api.AdjustWindowRectEx))GetProcAddress(user,"AdjustWindowRectEx"); if (!api.AdjustWindowRectEx) goto failed;
    api.CreateWindowExW=(__typeof__(api.CreateWindowExW))GetProcAddress(user,"CreateWindowExW"); if (!api.CreateWindowExW) goto failed;
    api.ShowWindow=(__typeof__(api.ShowWindow))GetProcAddress(user,"ShowWindow"); if (!api.ShowWindow) goto failed;
    api.UpdateWindow=(__typeof__(api.UpdateWindow))GetProcAddress(user,"UpdateWindow"); if (!api.UpdateWindow) goto failed;
    api.PeekMessageW=(__typeof__(api.PeekMessageW))GetProcAddress(user,"PeekMessageW"); if (!api.PeekMessageW) goto failed;
    api.TranslateMessage=(__typeof__(api.TranslateMessage))GetProcAddress(user,"TranslateMessage"); if (!api.TranslateMessage) goto failed;
    api.DispatchMessageW=(__typeof__(api.DispatchMessageW))GetProcAddress(user,"DispatchMessageW"); if (!api.DispatchMessageW) goto failed;
    api.SetThreadDpiAwarenessContext=(__typeof__(api.SetThreadDpiAwarenessContext))GetProcAddress(user,"SetThreadDpiAwarenessContext"); if (!api.SetThreadDpiAwarenessContext) goto failed;
    api.GetDC=(__typeof__(api.GetDC))GetProcAddress(user,"GetDC"); if (!api.GetDC) goto failed;
    api.ReleaseDC=(__typeof__(api.ReleaseDC))GetProcAddress(user,"ReleaseDC"); if (!api.ReleaseDC) goto failed;
    api.DestroyWindow=(__typeof__(api.DestroyWindow))GetProcAddress(user,"DestroyWindow"); if (!api.DestroyWindow) goto failed;
    api.SetDIBitsToDevice=(__typeof__(api.SetDIBitsToDevice))GetProcAddress(gdi,"SetDIBitsToDevice"); if (!api.SetDIBitsToDevice) goto failed;
    api.GetStockObject=(__typeof__(api.GetStockObject))GetProcAddress(gdi,"GetStockObject"); if (!api.GetStockObject) goto failed;
    api.CreateCompatibleDC=(__typeof__(api.CreateCompatibleDC))GetProcAddress(gdi,"CreateCompatibleDC"); if (!api.CreateCompatibleDC) goto failed;
    api.CreateFontW=(__typeof__(api.CreateFontW))GetProcAddress(gdi,"CreateFontW"); if (!api.CreateFontW) goto failed;
    api.GetTextMetricsW=(__typeof__(api.GetTextMetricsW))GetProcAddress(gdi,"GetTextMetricsW"); if (!api.GetTextMetricsW) goto failed;
    api.GetTextFaceW=(__typeof__(api.GetTextFaceW))GetProcAddress(gdi,"GetTextFaceW"); if (!api.GetTextFaceW) goto failed;
    api.SelectObject=(__typeof__(api.SelectObject))GetProcAddress(gdi,"SelectObject"); if (!api.SelectObject) goto failed;
    api.DeleteObject=(__typeof__(api.DeleteObject))GetProcAddress(gdi,"DeleteObject"); if (!api.DeleteObject) goto failed;
    api.DeleteDC=(__typeof__(api.DeleteDC))GetProcAddress(gdi,"DeleteDC"); if (!api.DeleteDC) goto failed;
    api.CreateDIBSection=(__typeof__(api.CreateDIBSection))GetProcAddress(gdi,"CreateDIBSection"); if (!api.CreateDIBSection) goto failed;
    api.SetTextColor=(__typeof__(api.SetTextColor))GetProcAddress(gdi,"SetTextColor"); if (!api.SetTextColor) goto failed;
    api.SetBkColor=(__typeof__(api.SetBkColor))GetProcAddress(gdi,"SetBkColor"); if (!api.SetBkColor) goto failed;
    api.SetBkMode=(__typeof__(api.SetBkMode))GetProcAddress(gdi,"SetBkMode"); if (!api.SetBkMode) goto failed;
    api.GdiFlush=(__typeof__(api.GdiFlush))GetProcAddress(gdi,"GdiFlush"); if (!api.GdiFlush) goto failed;
    api.DrawTextW=(__typeof__(api.DrawTextW))GetProcAddress(user,"DrawTextW"); if (!api.DrawTextW) goto failed;
    api.CompareStringOrdinal=(__typeof__(api.CompareStringOrdinal))GetProcAddress(GetModuleHandleW(L"kernel32.dll"),"CompareStringOrdinal"); if (!api.CompareStringOrdinal) goto failed;
    api_ready=1; return TRUE;
failed:
    if (user) FreeLibrary(user); if (gdi) FreeLibrary(gdi); return TRUE;
}
#define GetClientRect api.GetClientRect
#define IsIconic api.IsIconic
#define FillRect api.FillRect
#define GetWindowLongPtrW api.GetWindowLongPtrW
#define SetWindowLongPtrW api.SetWindowLongPtrW
#define DefWindowProcW api.DefWindowProcW
#define SetCapture api.SetCapture
#define ReleaseCapture api.ReleaseCapture
#define BeginPaint api.BeginPaint
#define EndPaint api.EndPaint
#define RegisterClassExW api.RegisterClassExW
#define LoadCursorW api.LoadCursorW
#define AdjustWindowRectEx api.AdjustWindowRectEx
#define CreateWindowExW api.CreateWindowExW
#define ShowWindow api.ShowWindow
#define UpdateWindow api.UpdateWindow
#define PeekMessageW api.PeekMessageW
#define TranslateMessage api.TranslateMessage
#define DispatchMessageW api.DispatchMessageW
#define SetThreadDpiAwarenessContext api.SetThreadDpiAwarenessContext
#define GetDC api.GetDC
#define ReleaseDC api.ReleaseDC
#define DestroyWindow api.DestroyWindow
#define SetDIBitsToDevice api.SetDIBitsToDevice
#define GetStockObject api.GetStockObject
#define CreateCompatibleDC api.CreateCompatibleDC
#define CreateFontW api.CreateFontW
#define GetTextMetricsW api.GetTextMetricsW
#define GetTextFaceW api.GetTextFaceW
#define SelectObject api.SelectObject
#define DeleteObject api.DeleteObject
#define DeleteDC api.DeleteDC
#define CreateDIBSection api.CreateDIBSection
#define SetTextColor api.SetTextColor
#define SetBkColor api.SetBkColor
#define SetBkMode api.SetBkMode
#define GdiFlush api.GdiFlush
#define DrawTextW api.DrawTextW
#define CompareStringOrdinal api.CompareStringOrdinal

typedef struct {
    HWND handle;
    DWORD owner;
    U token, frame;
    int width, height, polled_width, polled_height, has_frame;
    int mouse_x, mouse_y, wheel, resized, requested;
    unsigned char down[256], pressed[256], released[256];
    unsigned char key_down[256], key_pressed[256], key_released[256];
    unsigned char mouse[3], mouse_pressed[3], mouse_released[3];
    char typed[1025]; unsigned typed_bytes, typed_count; unsigned short high_surrogate; unsigned high_repeat; int typed_overflow;
    unsigned char *pixels;
    size_t pixel_size;
    int pixel_width, pixel_height;
} Window;
typedef struct { Window *window; uint32_t generation; } Slot;
static Slot *slots;
static size_t slot_count;
static const wchar_t class_name[] = L"bit.native.window.v1";
static const U frame_kind[20] = {19, [18]=1};
typedef struct { unsigned char *data; U length; } Bytes;

/* Native font rendering uses a clipped grayscale mask, not a copy of the
 * whole frame. Every GDI object belongs to this call and is released on error. */
typedef struct { I *data; U length, capacity; I limit; } TextGeometry;
typedef struct { HDC dc; HFONT font; HGDIOBJ old_font; } FontContext;
static void font_done(FontContext *f) {
    if (f->old_font) SelectObject(f->dc,f->old_font);
    if (f->font) DeleteObject(f->font);
    if (f->dc) DeleteDC(f->dc);
}
static int font_open(FontContext *f,const char *family,I size) {
    if (!strcmp(family,"sans")) family="Segoe UI"; else if (!strcmp(family,"mono")) family="Consolas"; else if (!strcmp(family,"serif")) family="Times New Roman";
    wchar_t face[LF_FACESIZE], actual[LF_FACESIZE];
    memset(f,0,sizeof(*f));
    if (size<6 || size>256) return 0;
    int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,family,-1,face,LF_FACESIZE);
    if (count<2) return 0;
    f->dc=CreateCompatibleDC(0);
    if (!f->dc) return 0;
    f->font=CreateFontW(-(int)size,0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,
        DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,
        DEFAULT_PITCH|FF_DONTCARE,face);
    if (!f->font) { font_done(f); return 0; }
    f->old_font=SelectObject(f->dc,f->font);
    if (!f->old_font || f->old_font==HGDI_ERROR || !GetTextFaceW(f->dc,LF_FACESIZE,actual) ||
        CompareStringOrdinal(face,-1,actual,-1,TRUE)!=CSTR_EQUAL) {
        if (f->old_font==HGDI_ERROR) f->old_font=0;
        font_done(f); return 0;
    }
    return 1;
}
I bit_ui_font_height(const char *,I,I) EXPORT(bit_ui_font_height) BITABI;
void bit_ui_text(Bytes *,TextGeometry *,const char *,const char *,I,I) EXPORT(bit_ui_text) BITABI;
I BITABI bit_ui_font_height(const char *family,I size,I line) {
    InitOnceExecuteOnce(&api_once,initialize_api,0,0);
    if (!api_ready) bit_die("Windows font APIs are unavailable",line);
    if (size<6 || size>256) bit_die("font size must be in 6..256 pixels",line);
    FontContext f;TEXTMETRICW metrics;
    if (!font_open(&f,family,size)) bit_die("font family is invalid or not installed",line);
    int ok=GetTextMetricsW(f.dc,&metrics);font_done(&f);
    if (!ok) bit_die("cannot measure font",line);
    return metrics.tmHeight;
}
I bit_ui_text_width(const char *,const char *,I,I) __asm__("_bit_ui_text_width") BITABI;
I BITABI bit_ui_text_width(const char *text,const char *family,I size,I line){
    InitOnceExecuteOnce(&api_once,initialize_api,0,0);
    if(!api_ready)bit_die("Windows font APIs are unavailable",line);
    size_t length=strlen(text);if(length>1048576)bit_die("text exceeds one MiB of UTF-8",line);
    FontContext f;if(!font_open(&f,family,size))bit_die("font family or size is invalid",line);
    if(!length){font_done(&f);return 0;}
    int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)length,0,0);
    if(!count){font_done(&f);bit_die("text must be valid UTF-8",line);}
    wchar_t *wide=malloc(((size_t)count+1)*sizeof(*wide));if(!wide){font_done(&f);bit_die("cannot allocate text",line);}
    if(!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)length,wide,count)){free(wide);font_done(&f);bit_die("text must be valid UTF-8",line);}
    wide[count]=0;RECT extent={0};int ok=DrawTextW(f.dc,wide,count,&extent,DT_LEFT|DT_TOP|DT_NOPREFIX|DT_EXPANDTABS|DT_CALCRECT);
    free(wide);font_done(&f);if(!ok)bit_die("cannot measure text",line);return extent.right;
}
void BITABI bit_ui_text(Bytes *pixels,TextGeometry *g,const char *text,const char *family,I size,I line) {
    InitOnceExecuteOnce(&api_once,initialize_api,0,0);
    if (!api_ready) bit_die("Windows font APIs are unavailable",line);
    if (!pixels || !g || g->length!=5) bit_die("text geometry requires width, height, x, y and color",line);
    I width=g->data[0],height=g->data[1],x=g->data[2],y=g->data[3],color=g->data[4];
    if (width<0 || height<0 || width>32768 || height>32768 ||
        pixels->length!=(U)width*(U)height*4 || (pixels->length && !pixels->data))
        bit_die("text buffer dimensions do not match its byte length",line);
    if (x < -1000000000 || x>1000000000 || y < -1000000000 || y>1000000000)
        bit_die("text coordinates are outside the supported range",line);
    if (color<0 || (U)color>0xffffffffu) bit_die("text color must be in 0x00000000..0xFFFFFFFF",line);
    if (size<6 || size>256) bit_die("font size must be in 6..256 pixels",line);
    size_t input_size=strlen(text);
    if (input_size>1048576) bit_die("text exceeds one MiB of UTF-8",line);
    FontContext f;
    if (!font_open(&f,family,size)) bit_die("font family is invalid or not installed",line);
    const char *error=0;wchar_t *wide=0;HBITMAP bitmap=0;HGDIOBJ old_bitmap=0;void *mask=0;
    int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)input_size,0,0);
    if (!input_size) goto done;
    if (!count) { error="text must be valid UTF-8"; goto done; }
    wide=malloc(((size_t)count+1)*sizeof(*wide));
    if (!wide) { error="cannot allocate text"; goto done; }
    if (!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)input_size,wide,count)) { error="text must be valid UTF-8"; goto done; }
    wide[count]=0;
    RECT extent={0,0,0,0};
    UINT flags=DT_LEFT|DT_TOP|DT_NOPREFIX|DT_EXPANDTABS;
    if (!DrawTextW(f.dc,wide,count,&extent,flags|DT_CALCRECT)) { error="cannot measure text"; goto done; }
    I left=x<0?0:x,top=y<0?0:y,right=x+extent.right,bottom=y+extent.bottom;
    if (right>width) right=width;if (bottom>height) bottom=height;
    if (left>=right || top>=bottom) goto done;
    int cw=(int)(right-left),ch=(int)(bottom-top);
    BITMAPINFO info;memset(&info,0,sizeof(info));
    info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);info.bmiHeader.biWidth=cw;
    info.bmiHeader.biHeight=-ch;info.bmiHeader.biPlanes=1;info.bmiHeader.biBitCount=32;info.bmiHeader.biCompression=BI_RGB;
    bitmap=CreateDIBSection(f.dc,&info,DIB_RGB_COLORS,&mask,0,0);
    if (!bitmap || !mask) { error="cannot allocate text mask"; goto done; }
    old_bitmap=SelectObject(f.dc,bitmap);
    if (!old_bitmap || old_bitmap==HGDI_ERROR) { old_bitmap=0;error="cannot select text mask";goto done; }
    memset(mask,0,(size_t)cw*(size_t)ch*4);
    SetTextColor(f.dc,RGB(255,255,255));SetBkColor(f.dc,RGB(0,0,0));SetBkMode(f.dc,TRANSPARENT);
    RECT target={(LONG)(x-left),(LONG)(y-top),(LONG)(x-left+extent.right),(LONG)(y-top+extent.bottom)};
    if (!DrawTextW(f.dc,wide,count,&target,flags) || !GdiFlush()) { error="cannot render text";goto done; }
    for (int row=0;row<ch;++row) for (int col=0;col<cw;++col) {
        unsigned coverage=((unsigned char*)mask)[((size_t)row*cw+col)*4];
        if (!coverage) continue;
        unsigned char *dst=pixels->data+(((size_t)(top+row)*width)+(size_t)(left+col))*4;
        for (unsigned channel=0;channel<3;++channel) {
            unsigned ink=((U)color>>(channel*8))&255;
            dst[channel]=(unsigned char)((ink*coverage+dst[channel]*(255-coverage)+127)/255);
        }
        dst[3]=(unsigned char)((U)color>>24);
    }
done:
    if (old_bitmap) SelectObject(f.dc,old_bitmap);
    if (bitmap) DeleteObject(bitmap);
    free(wide);font_done(&f);
    if (error) bit_die(error,line);
}

static void size_of(Window *w, int *width, int *height) {
    RECT r;
    if (!GetClientRect(w->handle, &r)) { *width = *height = 0; return; }
    *width = IsIconic(w->handle) ? 0 : r.right - r.left;
    *height = IsIconic(w->handle) ? 0 : r.bottom - r.top;
}
static int draw(HDC dc, int width, int height, const void *pixels) {
    BITMAPINFO info;
    memset(&info, 0, sizeof(info));
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = width;
    info.bmiHeader.biHeight = -height; /* top row is first in memory */
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    return SetDIBitsToDevice(dc, 0, 0, width, height, 0, 0, 0, height, pixels, &info, DIB_RGB_COLORS);
}
static void repaint(Window *w, HDC dc) {
    int width, height; size_of(w, &width, &height);
    if (w->pixels && width == w->pixel_width && height == w->pixel_height)
        draw(dc, width, height, w->pixels);
    else { RECT r; GetClientRect(w->handle, &r); FillRect(dc, &r, GetStockObject(BLACK_BRUSH)); }
}
static void mouse(Window *w, int button, int down) {
    if (down && !w->mouse[button]) w->mouse_pressed[button] = 1;
    if (!down && w->mouse[button]) w->mouse_released[button] = 1;
    w->mouse[button] = down;
}
/* Text is queued as complete Unicode scalars, independently for each window.
 * WM_CHAR already incorporates keyboard layout, Shift and AltGr. */
static void typed_scalar(Window *w,unsigned c) {
    if(c>0x10ffff || (c>=0xd800 && c<=0xdfff))c=0xfffd;
    if(c==13)c=10;
    if((c<32 && c!=9 && c!=10) || (c>=0x7f && c<0xa0))return;
    if(w->typed_count>=256){w->typed_overflow=1;return;}
    unsigned n=w->typed_bytes;
    if(c<0x80)w->typed[n++]=(char)c;
    else if(c<0x800){w->typed[n++]=(char)(0xc0|(c>>6));w->typed[n++]=(char)(0x80|(c&63));}
    else if(c<0x10000){w->typed[n++]=(char)(0xe0|(c>>12));w->typed[n++]=(char)(0x80|((c>>6)&63));w->typed[n++]=(char)(0x80|(c&63));}
    else{w->typed[n++]=(char)(0xf0|(c>>18));w->typed[n++]=(char)(0x80|((c>>12)&63));w->typed[n++]=(char)(0x80|((c>>6)&63));w->typed[n++]=(char)(0x80|(c&63));}
    w->typed_bytes=n;w->typed[n]=0;++w->typed_count;
}
static void typed_repeat(Window *w,unsigned c,unsigned repeat){
    if(!repeat)repeat=1;if(repeat>257)repeat=257;
    for(unsigned i=0;i<repeat;i++)typed_scalar(w,c);
}
static void typed_utf16(Window *w,unsigned c,unsigned repeat){
    if(w->high_surrogate){unsigned high=w->high_surrogate;w->high_surrogate=0;
        if(c>=0xdc00 && c<=0xdfff){typed_repeat(w,0x10000+((high-0xd800)<<10)+(c-0xdc00),repeat>w->high_repeat?repeat:w->high_repeat);return;}
        typed_repeat(w,0xfffd,w->high_repeat);
    }
    if(c>=0xd800 && c<=0xdbff){w->high_surrogate=(unsigned short)c;w->high_repeat=repeat;}
    else typed_repeat(w,c,repeat);
}
static LRESULT CALLBACK window_proc(HWND h, UINT m, WPARAM a, LPARAM b) {
    Window *w = (Window *)GetWindowLongPtrW(h, GWLP_USERDATA);
    if (m == WM_NCCREATE) {
        w = (Window *)((CREATESTRUCTW *)b)->lpCreateParams;
        w->handle = h;
        SetWindowLongPtrW(h, GWLP_USERDATA, (LONG_PTR)w);
    }
    if (!w) return DefWindowProcW(h, m, a, b);
    if (m>=WM_MOUSEFIRST && m<=WM_MOUSELAST && m!=WM_MOUSEWHEEL && m!=WM_MOUSEHWHEEL) {
        w->mouse_x=GET_X_LPARAM(b); w->mouse_y=GET_Y_LPARAM(b);
    }
    switch (m) {
    case WM_CHAR: typed_utf16(w,a>0xffff?0xfffd:(unsigned)a,(unsigned)b&0xffff);return 0;
    case WM_UNICHAR:
        if(a==UNICODE_NOCHAR)return TRUE;
        if(w->high_surrogate){w->high_surrogate=0;typed_repeat(w,0xfffd,w->high_repeat);}
        typed_repeat(w,a>0x10ffff?0xfffd:(unsigned)a,(unsigned)b&0xffff);return 0;
    case WM_CLOSE: w->requested = 1; return 0;
    case WM_NCDESTROY:
        SetWindowLongPtrW(h, GWLP_USERDATA, 0); w->handle = 0;
        return DefWindowProcW(h, m, a, b);
    case WM_SIZE: w->resized = 1; return 0;
    case WM_MOUSEMOVE: w->mouse_x = GET_X_LPARAM(b); w->mouse_y = GET_Y_LPARAM(b); return 0;
    case WM_LBUTTONDOWN: mouse(w,0,1); SetCapture(h); return 0;
    case WM_LBUTTONUP: mouse(w,0,0); if (!w->mouse[1] && !w->mouse[2]) ReleaseCapture(); return 0;
    case WM_RBUTTONDOWN: mouse(w,1,1); SetCapture(h); return 0;
    case WM_RBUTTONUP: mouse(w,1,0); if (!w->mouse[0] && !w->mouse[2]) ReleaseCapture(); return 0;
    case WM_MBUTTONDOWN: mouse(w,2,1); SetCapture(h); return 0;
    case WM_MBUTTONUP: mouse(w,2,0); if (!w->mouse[0] && !w->mouse[1]) ReleaseCapture(); return 0;
    case WM_MOUSEWHEEL: w->wheel += GET_WHEEL_DELTA_WPARAM(a); return 0;
    case WM_CAPTURECHANGED: for (int i=0;i<3;i++) mouse(w,i,0); return 0;
    case WM_KILLFOCUS:
        if(w->high_surrogate){w->high_surrogate=0;typed_repeat(w,0xfffd,w->high_repeat);}
        for (int i=0;i<256;i++) if (w->down[i]) { w->released[i]=1; w->down[i]=0; }
        for (int i=0;i<3;i++) mouse(w,i,0);
        return 0;
    case WM_KEYDOWN: case WM_SYSKEYDOWN:
        if (a<256) { if (!w->down[a]) w->pressed[a]=1; w->down[a]=1; }
        break;
    case WM_KEYUP: case WM_SYSKEYUP:
        if (a<256) { if (w->down[a]) w->released[a]=1; w->down[a]=0; }
        break;
    case WM_ERASEBKGND: return 1;
    case WM_PAINT: { PAINTSTRUCT p; HDC dc=BeginPaint(h,&p); repaint(w,dc); EndPaint(h,&p); return 0; }
    case WM_PRINTCLIENT: repaint(w,(HDC)a); return 0;
    }
    return DefWindowProcW(h,m,a,b);
}
static Window *lookup(U token, I line, int missing_ok) {
    U index=(uint32_t)token; uint32_t generation=(uint32_t)(token>>32);
    Window *w=0;
    bit_lock();
    if (index && index<=slot_count && slots[index-1].generation==generation) w=slots[index-1].window;
    if (w && w->owner!=GetCurrentThreadId()) {
        bit_unlock(); bit_die("window operation must run on its creator thread",line);
    }
    bit_unlock();
    if (!w && !missing_ok) bit_die("window is closed or its token is stale",line);
    return w;
}
U bit_window_new(const char *,I,I,I) EXPORT(bit_window_new) BITABI;
U bit_window_alive(U,I) EXPORT(bit_window_alive) BITABI;
void *bit_window_poll(U,I) EXPORT(bit_window_poll) BITABI;
U bit_window_key(U,I,U,I) EXPORT(bit_window_key) BITABI;
void bit_window_present(U,Bytes *,I) EXPORT(bit_window_present) BITABI;
void bit_window_close(U,I) EXPORT(bit_window_close) BITABI;
U BITABI bit_window_new(const char *title,I width,I height,I line) {
    InitOnceExecuteOnce(&api_once,initialize_api,0,0);
    if (!api_ready) bit_die("window APIs unavailable (Windows 10 or later is required)",line);
    if (width<=0 || height<=0 || width>32768 || height>32768)
        bit_die("window dimensions must be in 1..32768",line);
    int length=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,title,-1,0,0);
    if (!length) bit_die("window title must be valid UTF-8",line);
    wchar_t *wide=malloc((size_t)length*sizeof(wchar_t));
    Window *w=calloc(1,sizeof(*w));
    if (!wide || !w) { free(wide); free(w); bit_die("cannot allocate window",line); }
    MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,title,-1,wide,length);
    WNDCLASSEXW c; memset(&c,0,sizeof(c)); c.cbSize=sizeof(c);
    c.lpfnWndProc=window_proc; c.hInstance=GetModuleHandleW(0);
    c.hCursor=LoadCursorW(0,IDC_ARROW); c.lpszClassName=class_name;
    if (!RegisterClassExW(&c) && GetLastError()!=ERROR_CLASS_ALREADY_EXISTS) {
        free(wide); free(w); bit_die("cannot register window class",line);
    }
    /* The window thread uses physical client pixels, without changing other threads. */
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    w->owner=GetCurrentThreadId();
    bit_lock();
    size_t index=0;
    while (index<slot_count && (slots[index].window || slots[index].generation>=0x7fffffff)) ++index;
    if (index==slot_count) {
        if (slot_count>=0xffffffffULL/sizeof(Slot)-16) { bit_unlock(); free(wide);free(w);bit_die("window registry exhausted",line); }
        size_t count=slot_count+16; Slot *grown=realloc(slots,count*sizeof(*slots));
        if (!grown) { bit_unlock(); free(wide);free(w);bit_die("cannot allocate window registry",line); }
        memset(grown+slot_count,0,(count-slot_count)*sizeof(*slots)); slots=grown; slot_count=count;
    }
    ++slots[index].generation; slots[index].window=w;
    w->token=((U)slots[index].generation<<32)|(index+1);
    bit_unlock();
    RECT r={0,0,(LONG)width,(LONG)height}; AdjustWindowRectEx(&r,WS_OVERLAPPEDWINDOW,FALSE,0);
    HWND h=CreateWindowExW(0,class_name,wide,WS_OVERLAPPEDWINDOW,CW_USEDEFAULT,CW_USEDEFAULT,
        r.right-r.left,r.bottom-r.top,0,0,c.hInstance,w);
    free(wide);
    if (!h) {
        bit_lock(); slots[index].window=0; bit_unlock(); free(w);
        bit_die("cannot create window",line);
    }
    ShowWindow(h,SW_SHOW); UpdateWindow(h);
    return w->token;
}
U BITABI bit_window_alive(U token,I line) { Window *w=lookup(token,line,1); return w && w->handle; }
void *BITABI bit_window_poll(U token,I line) {
    Window *w=lookup(token,line,0);
    if (!w->handle) bit_die("window is closed",line);
    MSG m;
    for (unsigned messages=0; messages<4096 && PeekMessageW(&m,0,0,0,PM_REMOVE); ++messages) {
        if (m.message==WM_QUIT) {
            bit_lock(); for (size_t i=0;i<slot_count;i++)
                if (slots[i].window && slots[i].window->owner==GetCurrentThreadId()) slots[i].window->requested=1;
            bit_unlock();
        } else { TranslateMessage(&m); DispatchMessageW(&m); }
    }
    int width,height; size_of(w,&width,&height);
    if (width!=w->width || height!=w->height) w->resized=1;
    w->width=width; w->height=height;
    U *f=calloc(19,sizeof(U)); if (!f) bit_die("cannot allocate window frame",line);
    f[0]=width;f[1]=height;f[2]=(I)w->mouse_x;f[3]=(I)w->mouse_y;f[4]=(I)w->wheel;
    for (int i=0;i<3;i++) { f[5+i*3]=w->mouse[i];f[6+i*3]=w->mouse_pressed[i];f[7+i*3]=w->mouse_released[i]; }
    f[14]=w->resized;f[15]=w->requested;f[16]=++w->frame;
    if(w->typed_bytes){
        char *text=malloc(w->typed_bytes+1);if(!text){free(f);bit_die("cannot allocate window text",line);}
        memcpy(text,w->typed,w->typed_bytes+1);f[17]=(U)bit_str_adopt(text);
    }else f[17]=(U)"";
    f[18]=w->typed_overflow;
    w->typed_bytes=w->typed_count=0;w->typed[0]=0;w->typed_overflow=0;
    memcpy(w->key_down,w->down,256);memcpy(w->key_pressed,w->pressed,256);memcpy(w->key_released,w->released,256);
    memset(w->pressed,0,256);memset(w->released,0,256);
    memset(w->mouse_pressed,0,3);memset(w->mouse_released,0,3);
    w->resized=0;w->wheel=0;w->requested=0;w->has_frame=1;w->polled_width=width;w->polled_height=height;
    return bit_mas_register(f,(U)frame_kind);
}
U BITABI bit_window_key(U token,I code,U mode,I line) {
    Window *w=lookup(token,line,0);
    if (code<0 || code>255) bit_die("key code must be in 0..255",line);
    if (!w->has_frame) bit_die("poll window before reading keys",line);
    return mode==0?w->key_down[code]:(mode==1?w->key_pressed[code]:w->key_released[code]);
}
void BITABI bit_window_present(U token,Bytes *b,I line) {
    Window *w=lookup(token,line,0);
    if (!w->handle || !w->has_frame) bit_die("poll a live window before present",line);
    int width,height;size_of(w,&width,&height);
    if (width!=w->polled_width || height!=w->polled_height)
        bit_die("window resized after poll; poll again and recreate the frame buffer",line);
    U size=(U)width*(U)height*4;
    if (!b || b->length!=size) bit_die("frame buffer size must equal width*height*4",line);
    if (!size) return;
    unsigned char *p=realloc(w->pixels,(size_t)size);
    if (!p) bit_die("cannot allocate window repaint buffer",line);
    w->pixels=p;w->pixel_size=size;w->pixel_width=width;w->pixel_height=height;
    memcpy(p,b->data,(size_t)size);
    HDC dc=GetDC(w->handle);
    if (!dc) bit_die("cannot obtain window device context",line);
    int ok=draw(dc,width,height,p); ReleaseDC(w->handle,dc);
    if (!ok) bit_die("cannot present window frame",line);
}
void BITABI bit_window_close(U token,I line) {
    Window *w=lookup(token,line,1); if (!w) return;
    if (w->handle && !DestroyWindow(w->handle)) bit_die("cannot close window",line);
    bit_lock(); slots[(uint32_t)token-1].window=0; bit_unlock();
    free(w->pixels); free(w);
}
