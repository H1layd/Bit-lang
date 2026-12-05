/* Test-only cooperative DX11 host. Loads our DLL in its own process. */
#define _WIN32_WINNT 0x0A00
#define COBJMACROS
#define UNICODE 1
#include <windows.h>
#include <d3d11_1.h>
#include <dxgi1_5.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../../rt/dx11/shaders.h"
typedef int64_t I;
typedef I (*Attach)(I,I);typedef I (*Query)(void);typedef void (*Frame)(I,I,I,I);
static HWND window;static int closing,width=640,height=400,need_pixels=1;
static IDXGISwapChain *chain;static ID3D11Device *device;static ID3D11DeviceContext *context;
static ID3D11Texture2D *back;static ID3D11RenderTargetView *target;static ID3D11RasterizerState *raster;
static ID3D11VertexShader *vertex;static ID3D11PixelShader *pixel;
static HMODULE module;static Attach attach;static Query detach,status,count,outside;static Frame frame;
static I hook;
static void fail(const char *text,HRESULT hr){fprintf(stderr,"%s: 0x%08lx\n",text,(unsigned long)hr);fflush(stderr);exit(1);}
#define CHECK(x) do{if(!(x))fail(#x,E_FAIL);}while(0)
#define HR(x) do{HRESULT result=(x);if(FAILED(result))fail(#x,result);}while(0)
static const GUID texture_iid={0x6f15aaf2,0xd208,0x4e89,{0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c}};
static const GUID swap1_iid={0x790a45f7,0x0d42,0x4876,{0x98,0x3a,0x0a,0x55,0xcf,0xe6,0xf4,0xaa}};
static LRESULT CALLBACK proc(HWND h,UINT msg,WPARAM a,LPARAM b){if(msg==WM_CLOSE){closing=1;return 0;}return DefWindowProcW(h,msg,a,b);}
static void signal_file(const char *name,const char *value){FILE *f=fopen(name,"wb");CHECK(f);fputs(value,f);fclose(f);}
static int exists(const char *name){return GetFileAttributesA(name)!=INVALID_FILE_ATTRIBUTES;}
static void pump(void){MSG msg;while(PeekMessageW(&msg,0,0,0,PM_REMOVE)){TranslateMessage(&msg);DispatchMessageW(&msg);}}
static void buffers(void){
 HR(IDXGISwapChain_GetBuffer(chain,0,&texture_iid,(void **)&back));
 HR(ID3D11Device_CreateRenderTargetView(device,(ID3D11Resource *)back,0,&target));
}
static void check_pixel(const unsigned char *data,UINT pitch,int x,int y,int r,int g,int b){
 const unsigned char *p=data+y*pitch+x*4;
 if(abs((int)p[2]-r)>1||abs((int)p[1]-g)>1||abs((int)p[0]-b)>1){fprintf(stderr,"pixel %d,%d = %u,%u,%u, wanted %d,%d,%d\n",x,y,p[2],p[1],p[0],r,g,b);exit(1);}
}
static void verify_pixels(int overlay){
 D3D11_TEXTURE2D_DESC desc;ID3D11Texture2D_GetDesc(back,&desc);desc.BindFlags=0;desc.MiscFlags=0;desc.Usage=D3D11_USAGE_STAGING;desc.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
 ID3D11Texture2D *staging=0;HR(ID3D11Device_CreateTexture2D(device,&desc,0,&staging));
 ID3D11DeviceContext_CopyResource(context,(ID3D11Resource *)staging,(ID3D11Resource *)back);
 D3D11_MAPPED_SUBRESOURCE map;HR(ID3D11DeviceContext_Map(context,(ID3D11Resource *)staging,0,D3D11_MAP_READ,0,&map));
 check_pixel(map.pData,map.RowPitch,5,5,16,24,32);
 if(overlay){
  check_pixel(map.pData,map.RowPitch,40,40,106,176,146);
  check_pixel(map.pData,map.RowPitch,40,120,255,178,112);
  check_pixel(map.pData,map.RowPitch,20,100,16,24,32);
  check_pixel(map.pData,map.RowPitch,240,60,128,191,255);
  check_pixel(map.pData,map.RowPitch,210,30,16,24,32);
  check_pixel(map.pData,map.RowPitch,310,30,255,178,112);
  check_pixel(map.pData,map.RowPitch,330,30,16,24,32);
 }else check_pixel(map.pData,map.RowPitch,40,40,16,24,32);
 ID3D11DeviceContext_Unmap(context,(ID3D11Resource *)staging,0);ID3D11Texture2D_Release(staging);
}
static void resize(void){
 RECT r;CHECK(GetClientRect(window,&r));if(IsIconic(window)||r.right<=0||r.bottom<=0)return;
 if(r.right==width&&r.bottom==height)return;
 ID3D11DeviceContext_OMSetRenderTargets(context,0,0,0);
 ID3D11RenderTargetView_Release(target);ID3D11Texture2D_Release(back);target=0;back=0;
 HR(IDXGISwapChain_ResizeBuffers(chain,1,r.right,r.bottom,DXGI_FORMAT_UNKNOWN,0));width=r.right;height=r.bottom;buffers();need_pixels=1;
}
static void render(int overlay,int verify){
 resize();if(IsIconic(window))return;
 float background[4]={16.0f/255,24.0f/255,32.0f/255,1};
 ID3D11DeviceContext_OMSetRenderTargets(context,1,&target,0);ID3D11DeviceContext_ClearRenderTargetView(context,target,background);
 ID3D11DeviceContext_IASetPrimitiveTopology(context,D3D11_PRIMITIVE_TOPOLOGY_LINESTRIP);
 ID3D11DeviceContext_VSSetShader(context,vertex,0,0);ID3D11DeviceContext_PSSetShader(context,pixel,0,0);
 ID3D11DeviceContext_RSSetState(context,raster);
 D3D11_VIEWPORT viewport={5,6,(float)width-10,(float)height-12,0.2f,0.9f};ID3D11DeviceContext_RSSetViewports(context,1,&viewport);
 D3D11_RECT scissor={7,8,width-7,height-8};ID3D11DeviceContext_RSSetScissorRects(context,1,&scissor);
 float blend_factors[4]={.1f,.2f,.3f,.4f};ID3D11DeviceContext_OMSetBlendState(context,0,blend_factors,0x55aa55aa);ID3D11DeviceContext_OMSetDepthStencilState(context,0,42);
 HR(IDXGISwapChain_Present(chain,1,0));
 if(overlay)CHECK(status()==0);
 D3D11_PRIMITIVE_TOPOLOGY topology;ID3D11DeviceContext_IAGetPrimitiveTopology(context,&topology);CHECK(topology==D3D11_PRIMITIVE_TOPOLOGY_LINESTRIP);
 D3D11_VIEWPORT restored;UINT n=1;ID3D11DeviceContext_RSGetViewports(context,&n,&restored);CHECK(n==1&&!memcmp(&restored,&viewport,sizeof(viewport)));
 D3D11_RECT restored_clip;n=1;ID3D11DeviceContext_RSGetScissorRects(context,&n,&restored_clip);CHECK(n==1&&!memcmp(&scissor,&restored_clip,sizeof(scissor)));
 ID3D11RasterizerState *rs=0;ID3D11DeviceContext_RSGetState(context,&rs);CHECK(rs==raster);if(rs)ID3D11RasterizerState_Release(rs);
 ID3D11VertexShader *vs=0;ID3D11DeviceContext_VSGetShader(context,&vs,0,0);CHECK(vs==vertex);if(vs)ID3D11VertexShader_Release(vs);
 ID3D11PixelShader *ps=0;ID3D11DeviceContext_PSGetShader(context,&ps,0,0);CHECK(ps==pixel);if(ps)ID3D11PixelShader_Release(ps);
 ID3D11BlendState *blend=0;UINT mask=0;float factors[4];ID3D11DeviceContext_OMGetBlendState(context,&blend,factors,&mask);CHECK(!blend&&mask==0x55aa55aa&&!memcmp(factors,blend_factors,sizeof(factors)));
 ID3D11DepthStencilState *depth=0;UINT stencil=0;ID3D11DeviceContext_OMGetDepthStencilState(context,&depth,&stencil);CHECK(!depth&&stencil==42);
 if(verify)verify_pixels(overlay);
}
static DWORD WINAPI foreign_thread(void *unused){(void)unused;CHECK(status()==(I)(int32_t)RPC_E_WRONG_THREAD);CHECK(detach()==(I)(int32_t)RPC_E_WRONG_THREAD);return 0;}
static void load(const wchar_t *path){
 module=LoadLibraryExW(path,0,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);if(!module)fail("LoadLibraryExW",HRESULT_FROM_WIN32(GetLastError()));
 attach=(Attach)GetProcAddress(module,"attach");frame=(Frame)GetProcAddress(module,"frame");detach=(Query)GetProcAddress(module,"detach");status=(Query)GetProcAddress(module,"status");count=(Query)GetProcAddress(module,"count");outside=(Query)GetProcAddress(module,"outside");CHECK(attach&&frame&&detach&&status&&count&&outside);
 CHECK(attach(0,0)==(I)(int32_t)E_POINTER);
 CHECK(count()==0);hook=attach((I)(uintptr_t)chain,(I)(uintptr_t)frame);if(hook<=0)fail("attach",(HRESULT)hook);
 CHECK(attach((I)(uintptr_t)chain,(I)(uintptr_t)frame)<0);
 CHECK(outside()==(I)(int32_t)RPC_E_WRONG_THREAD);
 HANDLE worker=CreateThread(0,0,foreign_thread,0,0,0);CHECK(worker);CHECK(WaitForSingleObject(worker,INFINITE)==WAIT_OBJECT_0);CHECK(CloseHandle(worker));
 IDXGISwapChain1 *newer=0;
 if(SUCCEEDED(IDXGISwapChain_QueryInterface(chain,&swap1_iid,(void **)&newer))){DXGI_SWAP_CHAIN_DESC1 desc;HR(IDXGISwapChain1_GetDesc1(newer,&desc));CHECK(desc.Format==DXGI_FORMAT_B8G8R8A8_UNORM);IDXGISwapChain1_Release(newer);}
}
static void unload(void){CHECK(detach()==0);CHECK(detach()<0);CHECK(FreeLibrary(module));module=0;}
static DWORD handles(void){DWORD n;CHECK(GetProcessHandleCount(GetCurrentProcess(),&n));return n;}
static void idle_resources(DWORD *gdi,DWORD *user,DWORD *process_handles){
 /* Presentation drivers can retain a transient GDI object until a queued frame
  * completes. Compare idle minima over identical bounded sampling windows. */
 ID3D11DeviceContext_Flush(context);*gdi=*user=*process_handles=MAXDWORD;
 for(int i=0;i<30;i++){pump();Sleep(10);DWORD g=GetGuiResources(GetCurrentProcess(),0),u=GetGuiResources(GetCurrentProcess(),1),h=handles();if(g<*gdi)*gdi=g;if(u<*user)*user=u;if(h<*process_handles)*process_handles=h;}
}
int main(int argc,char **argv){
 if(argc<2)return 2;
 SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
 wchar_t path[32768];CHECK(GetFullPathNameW(L"overlay.dll",32768,path,0));
 WNDCLASSW c={0};c.hInstance=GetModuleHandleW(0);c.lpszClassName=L"Bit.DX11.OwnHost";c.lpfnWndProc=proc;CHECK(RegisterClassW(&c));
 RECT r={0,0,width,height};CHECK(AdjustWindowRect(&r,WS_OVERLAPPEDWINDOW,FALSE));window=CreateWindowExW(0,c.lpszClassName,L"Bit DX11 / Present overlay",WS_OVERLAPPEDWINDOW,40,40,r.right-r.left,r.bottom-r.top,0,0,c.hInstance,0);CHECK(window);
 DXGI_SWAP_CHAIN_DESC swap={0};swap.BufferDesc.Width=width;swap.BufferDesc.Height=height;swap.BufferDesc.Format=DXGI_FORMAT_B8G8R8A8_UNORM;swap.SampleDesc.Count=1;swap.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;swap.BufferCount=1;swap.OutputWindow=window;swap.Windowed=TRUE;swap.SwapEffect=DXGI_SWAP_EFFECT_SEQUENTIAL;
 D3D_FEATURE_LEVEL level=D3D_FEATURE_LEVEL_11_0;
 HR(D3D11CreateDeviceAndSwapChain(0,argc>2?D3D_DRIVER_TYPE_HARDWARE:D3D_DRIVER_TYPE_WARP,0,0,&level,1,D3D11_SDK_VERSION,&swap,&chain,&device,0,&context));buffers();
 D3D11_RASTERIZER_DESC rs={0};rs.FillMode=D3D11_FILL_WIREFRAME;rs.CullMode=D3D11_CULL_BACK;rs.DepthClipEnable=TRUE;HR(ID3D11Device_CreateRasterizerState(device,&rs,&raster));
 HR(ID3D11Device_CreateVertexShader(device,vertex_shader,sizeof(vertex_shader),0,&vertex));HR(ID3D11Device_CreatePixelShader(device,pixel_shader,sizeof(pixel_shader),0,&pixel));
 ShowWindow(window,SW_SHOW);pump();render(0,1);void **original=*(void ***)chain;
 load(path);CHECK(*(void ***)chain!=original);render(1,1);CHECK(count()>0);
 I before=count();HR(IDXGISwapChain_Present(chain,0,DXGI_PRESENT_TEST));CHECK(count()==before);
 signal_file("ready.flag","ready");
 while(!closing){pump();render(1,need_pixels);need_pixels=0;if(width==800&&height==480)signal_file("resized.flag","800,480");Sleep(10);}
 unload();CHECK(*(void ***)chain==original);render(0,1);
 for(int i=0;i<5;i++){load(path);render(1,0);unload();}
 DWORD gdi,user,process_handles;idle_resources(&gdi,&user,&process_handles);
 for(int i=0;i<100;i++){load(path);render(1,i==0||i==99);unload();CHECK(*(void ***)chain==original);if(i%10==9)fprintf(stderr,"cycle %d: gdi=%lu user=%lu handles=%lu\n",i+1,GetGuiResources(GetCurrentProcess(),0),GetGuiResources(GetCurrentProcess(),1),handles());}
 fprintf(stderr,"baseline: gdi=%lu user=%lu handles=%lu; final: gdi=%lu user=%lu handles=%lu\n",gdi,user,process_handles,GetGuiResources(GetCurrentProcess(),0),GetGuiResources(GetCurrentProcess(),1),handles());
 render(0,1);DWORD final_gdi,final_user,final_handles;idle_resources(&final_gdi,&final_user,&final_handles);CHECK(gdi==final_gdi);CHECK(user==final_user);CHECK(process_handles==final_handles);
 printf("{\"cycles\":100,\"gpu_pixels\":true,\"state_restore\":true,\"resize\":true,\"gdi\":%lu,\"user\":%lu,\"handles\":%lu}\n",gdi,user,process_handles);fflush(stdout);
 ID3D11DeviceContext_ClearState(context);ID3D11PixelShader_Release(pixel);ID3D11VertexShader_Release(vertex);ID3D11RasterizerState_Release(raster);ID3D11RenderTargetView_Release(target);ID3D11Texture2D_Release(back);IDXGISwapChain_Release(chain);ID3D11DeviceContext_Release(context);ID3D11Device_Release(device);DestroyWindow(window);return 0;
}
