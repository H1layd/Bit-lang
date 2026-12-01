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

typedef struct {
    HWND handle;
    DWORD owner;
    U token, frame;
    int width, height, polled_width, polled_height, has_frame;
    int mouse_x, mouse_y, wheel, resized, requested;
    unsigned char down[256], pressed[256], released[256];
    unsigned char key_down[256], key_pressed[256], key_released[256];
    unsigned char mouse[3], mouse_pressed[3], mouse_released[3];
    unsigned char *pixels;
    size_t pixel_size;
    int pixel_width, pixel_height;
} Window;
typedef struct { Window *window; uint32_t generation; } Slot;
static Slot *slots;
static size_t slot_count;
static const wchar_t class_name[] = L"bit.native.window.v1";
static const U frame_kind[] = {17, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
typedef struct { unsigned char *data; U length; } Bytes;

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
    U *f=calloc(17,sizeof(U)); if (!f) bit_die("cannot allocate window frame",line);
    f[0]=width;f[1]=height;f[2]=(I)w->mouse_x;f[3]=(I)w->mouse_y;f[4]=(I)w->wheel;
    for (int i=0;i<3;i++) { f[5+i*3]=w->mouse[i];f[6+i*3]=w->mouse_pressed[i];f[7+i*3]=w->mouse_released[i]; }
    f[14]=w->resized;f[15]=w->requested;f[16]=++w->frame;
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
