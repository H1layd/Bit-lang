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
static ID3D11Buffer *host_data,*host_constants;
static ID3D11Texture2D *host_texture;static ID3D11ShaderResourceView *host_view;
static ID3D11SamplerState *host_sampler;static ID3D11Predicate *host_predicate;
static HMODULE module;static Attach attach;static Query detach,status,count,outside;static Frame frame;
static I hook;
typedef I (*One)(I);
#ifdef BIT_DX11_STRESS
static One scenario,drop;static Query observation;
#endif
#ifdef BIT_DX11_TEXT
static One metric,release_font,text_scenario,text_page;static Query create_font,text_observation;
#endif
static I expected_error;
static int rgba_mode,flip_mode,buffer_count=1;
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
 if(abs((int)p[rgba_mode?0:2]-r)>1||abs((int)p[1]-g)>1||abs((int)p[rgba_mode?2:0]-b)>1){fprintf(stderr,"pixel %d,%d = %u,%u,%u, wanted %d,%d,%d\n",x,y,p[rgba_mode?0:2],p[1],p[rgba_mode?2:0],r,g,b);exit(1);}
}
#ifdef BIT_DX11_TEXT
static unsigned text_ink(const unsigned char *data,UINT pitch,int left,int top,int width,int height){
 unsigned count=0;for(int y=top;y<top+height;y++)for(int x=left;x<left+width;x++){
  const unsigned char *p=data+y*pitch+4*x;if(abs((int)p[rgba_mode?0:2]-16)>4||abs((int)p[1]-24)>4||abs((int)p[rgba_mode?2:0]-32)>4)count++;
 }return count;
}
static void verify_text_clip(int transparent){
 ID3D11Predicate *saved=0;BOOL condition=FALSE;ID3D11DeviceContext_GetPredication(context,&saved,&condition);ID3D11DeviceContext_SetPredication(context,0,FALSE);
 D3D11_TEXTURE2D_DESC desc;ID3D11Texture2D_GetDesc(back,&desc);desc.BindFlags=desc.MiscFlags=0;desc.Usage=D3D11_USAGE_STAGING;desc.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
 ID3D11Texture2D *staging=0;HR(ID3D11Device_CreateTexture2D(device,&desc,0,&staging));ID3D11DeviceContext_CopyResource(context,(ID3D11Resource *)staging,(ID3D11Resource *)back);
 D3D11_MAPPED_SUBRESOURCE map;HR(ID3D11DeviceContext_Map(context,(ID3D11Resource *)staging,0,D3D11_MAP_READ,0,&map));
 unsigned inside=text_ink(map.pData,map.RowPitch,20,190,20,20);CHECK(transparent?inside==0:inside>0);
 CHECK(text_ink(map.pData,map.RowPitch,41,180,450,80)==0);
 ID3D11DeviceContext_Unmap(context,(ID3D11Resource *)staging,0);ID3D11Texture2D_Release(staging);ID3D11DeviceContext_SetPredication(context,saved,condition);if(saved)ID3D11Predicate_Release(saved);
}
#endif
static void verify_pixels(int overlay){
 ID3D11Predicate *saved=0;BOOL condition=FALSE;ID3D11DeviceContext_GetPredication(context,&saved,&condition);ID3D11DeviceContext_SetPredication(context,0,FALSE);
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
#ifdef BIT_DX11_TEXT
  CHECK(text_ink(map.pData,map.RowPitch,20,190,350,32)>100);
  CHECK(text_ink(map.pData,map.RowPitch,20,230,500,40)>100);
  CHECK(text_ink(map.pData,map.RowPitch,20,280,300,60)>100);
  check_pixel(map.pData,map.RowPitch,410,200,0,0,255);
#endif
 }else check_pixel(map.pData,map.RowPitch,40,40,16,24,32);
 ID3D11DeviceContext_Unmap(context,(ID3D11Resource *)staging,0);ID3D11Texture2D_Release(staging);
 ID3D11DeviceContext_SetPredication(context,saved,condition);if(saved)ID3D11Predicate_Release(saved);
}
static void create_bindings(void){
 D3D11_BUFFER_DESC b={0};b.ByteWidth=128;b.Usage=D3D11_USAGE_DEFAULT;b.BindFlags=D3D11_BIND_VERTEX_BUFFER|D3D11_BIND_INDEX_BUFFER;
 HR(ID3D11Device_CreateBuffer(device,&b,0,&host_data));b.ByteWidth=64;b.BindFlags=D3D11_BIND_CONSTANT_BUFFER;HR(ID3D11Device_CreateBuffer(device,&b,0,&host_constants));
 D3D11_TEXTURE2D_DESC t={0};t.Width=t.Height=t.MipLevels=t.ArraySize=1;t.Format=DXGI_FORMAT_R8G8B8A8_UNORM;t.SampleDesc.Count=1;t.Usage=D3D11_USAGE_DEFAULT;t.BindFlags=D3D11_BIND_SHADER_RESOURCE;
 HR(ID3D11Device_CreateTexture2D(device,&t,0,&host_texture));HR(ID3D11Device_CreateShaderResourceView(device,(ID3D11Resource *)host_texture,0,&host_view));
 D3D11_SAMPLER_DESC sampler={0};sampler.Filter=D3D11_FILTER_MIN_MAG_MIP_POINT;sampler.AddressU=sampler.AddressV=sampler.AddressW=D3D11_TEXTURE_ADDRESS_CLAMP;sampler.MaxAnisotropy=1;sampler.ComparisonFunc=D3D11_COMPARISON_NEVER;sampler.MaxLOD=D3D11_FLOAT32_MAX;
 HR(ID3D11Device_CreateSamplerState(device,&sampler,&host_sampler));
 D3D11_QUERY_DESC query={D3D11_QUERY_OCCLUSION_PREDICATE,0};HR(ID3D11Device_CreatePredicate(device,&query,&host_predicate));
 ID3D11DeviceContext_Begin(context,(ID3D11Asynchronous *)host_predicate);ID3D11DeviceContext_End(context,(ID3D11Asynchronous *)host_predicate);
}
static void bind_host_state(void){
 UINT stride=8,offset=4;ID3D11DeviceContext_IASetVertexBuffers(context,0,1,&host_data,&stride,&offset);ID3D11DeviceContext_IASetIndexBuffer(context,host_data,DXGI_FORMAT_R16_UINT,2);
 ID3D11DeviceContext_VSSetConstantBuffers(context,0,1,&host_constants);ID3D11DeviceContext_PSSetConstantBuffers(context,0,1,&host_constants);
 ID3D11DeviceContext_VSSetShaderResources(context,0,1,&host_view);ID3D11DeviceContext_PSSetShaderResources(context,0,1,&host_view);
 ID3D11DeviceContext_VSSetSamplers(context,0,1,&host_sampler);ID3D11DeviceContext_PSSetSamplers(context,0,1,&host_sampler);
 ID3D11DeviceContext_SetPredication(context,host_predicate,TRUE);
}
static void check_bindings(void){
 ID3D11Buffer *b=0;UINT stride=0,offset=0;ID3D11DeviceContext_IAGetVertexBuffers(context,0,1,&b,&stride,&offset);CHECK(b==host_data&&stride==8&&offset==4);if(b)ID3D11Buffer_Release(b);
 DXGI_FORMAT format;ID3D11DeviceContext_IAGetIndexBuffer(context,&b,&format,&offset);CHECK(b==host_data&&format==DXGI_FORMAT_R16_UINT&&offset==2);if(b)ID3D11Buffer_Release(b);
 ID3D11DeviceContext_VSGetConstantBuffers(context,0,1,&b);CHECK(b==host_constants);if(b)ID3D11Buffer_Release(b);ID3D11DeviceContext_PSGetConstantBuffers(context,0,1,&b);CHECK(b==host_constants);if(b)ID3D11Buffer_Release(b);
 ID3D11ShaderResourceView *v=0;ID3D11DeviceContext_VSGetShaderResources(context,0,1,&v);CHECK(v==host_view);if(v)ID3D11ShaderResourceView_Release(v);ID3D11DeviceContext_PSGetShaderResources(context,0,1,&v);CHECK(v==host_view);if(v)ID3D11ShaderResourceView_Release(v);
 ID3D11SamplerState *sampler=0;ID3D11DeviceContext_VSGetSamplers(context,0,1,&sampler);CHECK(sampler==host_sampler);if(sampler)ID3D11SamplerState_Release(sampler);ID3D11DeviceContext_PSGetSamplers(context,0,1,&sampler);CHECK(sampler==host_sampler);if(sampler)ID3D11SamplerState_Release(sampler);
 ID3D11Predicate *predicate=0;BOOL condition=FALSE;ID3D11DeviceContext_GetPredication(context,&predicate,&condition);CHECK(predicate==host_predicate&&condition);if(predicate)ID3D11Predicate_Release(predicate);
}
static void resize(void){
 RECT r;CHECK(GetClientRect(window,&r));if(IsIconic(window)||r.right<=0||r.bottom<=0)return;
 if(r.right==width&&r.bottom==height)return;
 ID3D11DeviceContext_OMSetRenderTargets(context,0,0,0);
 ID3D11RenderTargetView_Release(target);ID3D11Texture2D_Release(back);target=0;back=0;
 HR(IDXGISwapChain_ResizeBuffers(chain,buffer_count,r.right,r.bottom,DXGI_FORMAT_UNKNOWN,0));width=r.right;height=r.bottom;buffers();need_pixels=1;
}
static void render(int overlay,int verify){
 resize();if(IsIconic(window))return;
 ID3D11DeviceContext_SetPredication(context,0,FALSE);
 float background[4]={16.0f/255,24.0f/255,32.0f/255,1};
 ID3D11DeviceContext_OMSetRenderTargets(context,1,&target,0);ID3D11DeviceContext_ClearRenderTargetView(context,target,background);
 ID3D11DeviceContext_IASetPrimitiveTopology(context,D3D11_PRIMITIVE_TOPOLOGY_LINESTRIP);
 ID3D11DeviceContext_VSSetShader(context,vertex,0,0);ID3D11DeviceContext_PSSetShader(context,pixel,0,0);
 ID3D11DeviceContext_RSSetState(context,raster);
 D3D11_VIEWPORT viewport={5,6,(float)width-10,(float)height-12,0.2f,0.9f};ID3D11DeviceContext_RSSetViewports(context,1,&viewport);
 D3D11_RECT scissor={7,8,width-7,height-8};ID3D11DeviceContext_RSSetScissorRects(context,1,&scissor);
 float blend_factors[4]={.1f,.2f,.3f,.4f};ID3D11DeviceContext_OMSetBlendState(context,0,blend_factors,0x55aa55aa);ID3D11DeviceContext_OMSetDepthStencilState(context,0,42);
 bind_host_state();
 HR(IDXGISwapChain_Present(chain,1,0));
 if(overlay)CHECK(status()==expected_error);
 D3D11_PRIMITIVE_TOPOLOGY topology;ID3D11DeviceContext_IAGetPrimitiveTopology(context,&topology);CHECK(topology==D3D11_PRIMITIVE_TOPOLOGY_LINESTRIP);
 D3D11_VIEWPORT restored;UINT n=1;ID3D11DeviceContext_RSGetViewports(context,&n,&restored);CHECK(n==1&&!memcmp(&restored,&viewport,sizeof(viewport)));
 D3D11_RECT restored_clip;n=1;ID3D11DeviceContext_RSGetScissorRects(context,&n,&restored_clip);CHECK(n==1&&!memcmp(&scissor,&restored_clip,sizeof(scissor)));
 ID3D11RasterizerState *rs=0;ID3D11DeviceContext_RSGetState(context,&rs);CHECK(rs==raster);if(rs)ID3D11RasterizerState_Release(rs);
 ID3D11VertexShader *vs=0;ID3D11DeviceContext_VSGetShader(context,&vs,0,0);CHECK(vs==vertex);if(vs)ID3D11VertexShader_Release(vs);
 ID3D11PixelShader *ps=0;ID3D11DeviceContext_PSGetShader(context,&ps,0,0);CHECK(ps==pixel);if(ps)ID3D11PixelShader_Release(ps);
 ID3D11BlendState *blend=0;UINT mask=0;float factors[4];ID3D11DeviceContext_OMGetBlendState(context,&blend,factors,&mask);CHECK(!blend&&mask==0x55aa55aa&&!memcmp(factors,blend_factors,sizeof(factors)));
 ID3D11DepthStencilState *depth=0;UINT stencil=0;ID3D11DeviceContext_OMGetDepthStencilState(context,&depth,&stencil);CHECK(!depth&&stencil==42);
 check_bindings();
 if(verify&&!flip_mode)verify_pixels(overlay);
}
static DWORD WINAPI foreign_thread(void *unused){(void)unused;CHECK(status()==(I)(int32_t)RPC_E_WRONG_THREAD);CHECK(detach()==(I)(int32_t)RPC_E_WRONG_THREAD);
#ifdef BIT_DX11_TEXT
 CHECK(metric(0)==(I)(int32_t)RPC_E_WRONG_THREAD);CHECK(create_font()==(I)(int32_t)RPC_E_WRONG_THREAD);
#endif
 return 0;}
/* A different IUnknown may expose a swap chain through QueryInterface without
 * itself having the swap-chain method layout. Do not patch that alias pointer. */
static HRESULT STDMETHODCALLTYPE alias_query(IUnknown *self,REFIID iid,void **out){(void)self;return IDXGISwapChain_QueryInterface(chain,iid,out);}
static ULONG STDMETHODCALLTYPE alias_add(IUnknown *self){(void)self;return IDXGISwapChain_AddRef(chain);}
static ULONG STDMETHODCALLTYPE alias_release(IUnknown *self){(void)self;return IDXGISwapChain_Release(chain);}
static IUnknownVtbl alias_table={alias_query,alias_add,alias_release};
static IUnknown alias_object={&alias_table};
static void load(const wchar_t *path){
 module=LoadLibraryExW(path,0,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);if(!module)fail("LoadLibraryExW",HRESULT_FROM_WIN32(GetLastError()));
 attach=(Attach)GetProcAddress(module,"attach");frame=(Frame)GetProcAddress(module,"frame");detach=(Query)GetProcAddress(module,"detach");status=(Query)GetProcAddress(module,"status");count=(Query)GetProcAddress(module,"count");outside=(Query)GetProcAddress(module,"outside");CHECK(attach&&frame&&detach&&status&&count&&outside);
 CHECK(attach(0,0)==(I)(int32_t)E_POINTER);
 /* A readable COM object of the wrong interface must be rejected, not called
  * through an incompatible swap-chain vtable. */
 CHECK(attach((I)(uintptr_t)device,(I)(uintptr_t)frame)==(I)(int32_t)E_NOINTERFACE);
 CHECK(attach((I)(uintptr_t)&alias_object,(I)(uintptr_t)frame)==(I)(int32_t)E_NOINTERFACE);
#ifdef BIT_DX11_STRESS
 scenario=(One)GetProcAddress(module,"scenario");drop=(One)GetProcAddress(module,"drop");observation=(Query)GetProcAddress(module,"observation");CHECK(scenario&&drop&&observation);
#endif
#ifdef BIT_DX11_TEXT
 metric=(One)GetProcAddress(module,"metric");release_font=(One)GetProcAddress(module,"free_font");create_font=(Query)GetProcAddress(module,"new_font");text_scenario=(One)GetProcAddress(module,"text_scenario");text_observation=(Query)GetProcAddress(module,"text_observation");text_page=(One)GetProcAddress(module,"text_page");CHECK(metric&&release_font&&create_font&&text_scenario&&text_observation&&text_page);
#endif
 CHECK(count()==0);hook=attach((I)(uintptr_t)chain,(I)(uintptr_t)frame);if(hook<=0)fail("attach",(HRESULT)hook);
 CHECK(attach((I)(uintptr_t)chain,(I)(uintptr_t)frame)<0);
 CHECK(outside()==(I)(int32_t)RPC_E_WRONG_THREAD);
 HANDLE worker=CreateThread(0,0,foreign_thread,0,0,0);CHECK(worker);CHECK(WaitForSingleObject(worker,INFINITE)==WAIT_OBJECT_0);CHECK(CloseHandle(worker));
 IDXGISwapChain1 *newer=0;
 if(SUCCEEDED(IDXGISwapChain_QueryInterface(chain,&swap1_iid,(void **)&newer))){DXGI_SWAP_CHAIN_DESC1 desc;HR(IDXGISwapChain1_GetDesc1(newer,&desc));CHECK(desc.Format==(rgba_mode?DXGI_FORMAT_R8G8B8A8_UNORM:DXGI_FORMAT_B8G8R8A8_UNORM));IDXGISwapChain1_Release(newer);}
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
 int hardware=0;for(int i=2;i<argc;i++){if(!strcmp(argv[i],"hardware"))hardware=1;else if(!strcmp(argv[i],"--rgba"))rgba_mode=1;else if(!strcmp(argv[i],"--flip"))flip_mode=1;else return 2;}
 buffer_count=flip_mode?2:1;
 SetErrorMode(SEM_FAILCRITICALERRORS|SEM_NOGPFAULTERRORBOX);
 SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
 wchar_t path[32768];CHECK(GetFullPathNameW(L"overlay.dll",32768,path,0));
 WNDCLASSW c={0};c.hInstance=GetModuleHandleW(0);c.lpszClassName=L"Bit.DX11.OwnHost";c.lpfnWndProc=proc;CHECK(RegisterClassW(&c));
 RECT r={0,0,width,height};CHECK(AdjustWindowRect(&r,WS_OVERLAPPEDWINDOW,FALSE));window=CreateWindowExW(0,c.lpszClassName,L"Bit DX11 / Present overlay",WS_OVERLAPPEDWINDOW,40,40,r.right-r.left,r.bottom-r.top,0,0,c.hInstance,0);CHECK(window);
 DXGI_SWAP_CHAIN_DESC swap={0};swap.BufferDesc.Width=width;swap.BufferDesc.Height=height;swap.BufferDesc.Format=rgba_mode?DXGI_FORMAT_R8G8B8A8_UNORM:DXGI_FORMAT_B8G8R8A8_UNORM;swap.SampleDesc.Count=1;swap.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;swap.BufferCount=buffer_count;swap.OutputWindow=window;swap.Windowed=TRUE;swap.SwapEffect=flip_mode?DXGI_SWAP_EFFECT_FLIP_DISCARD:DXGI_SWAP_EFFECT_SEQUENTIAL;
 D3D_FEATURE_LEVEL level=D3D_FEATURE_LEVEL_11_0;
 HR(D3D11CreateDeviceAndSwapChain(0,hardware?D3D_DRIVER_TYPE_HARDWARE:D3D_DRIVER_TYPE_WARP,0,0,&level,1,D3D11_SDK_VERSION,&swap,&chain,&device,0,&context));buffers();
 D3D11_RASTERIZER_DESC rs={0};rs.FillMode=D3D11_FILL_WIREFRAME;rs.CullMode=D3D11_CULL_BACK;rs.DepthClipEnable=TRUE;HR(ID3D11Device_CreateRasterizerState(device,&rs,&raster));
 HR(ID3D11Device_CreateVertexShader(device,vertex_shader,sizeof(vertex_shader),0,&vertex));HR(ID3D11Device_CreatePixelShader(device,pixel_shader,sizeof(pixel_shader),0,&pixel));
 create_bindings();
 ShowWindow(window,SW_SHOW);pump();render(0,1);void **original=*(void ***)chain;
 load(path);CHECK(*(void ***)chain!=original);render(1,1);CHECK(count()>0);
 I before=count();HR(IDXGISwapChain_Present(chain,0,DXGI_PRESENT_TEST));CHECK(count()==before);
#ifdef BIT_DX11_STRESS
 const I invalid=(I)(int32_t)E_INVALIDARG,limit=(I)(int32_t)HRESULT_FROM_WIN32(ERROR_BUFFER_OVERFLOW);
 I errors[]={0,invalid,0,limit,0,invalid,invalid,0,invalid,invalid,invalid,0,0,invalid,invalid};
 for(I choice=1;choice<=14;choice++){
  fprintf(stderr,"scenario %lld expected %lld\n",choice,errors[choice]);
  CHECK(scenario(choice)==0);expected_error=errors[choice];render(1,0);CHECK(observation()==(choice==6?invalid:errors[choice]));if(choice==11&&!flip_mode)verify_pixels(0);
 }
 CHECK(scenario(0)==0);expected_error=0;render(1,1);
 for(int i=0;i<8;i++){I stale=hook;CHECK(detach()==0);CHECK(drop(stale)==(I)(int32_t)E_HANDLE);hook=attach((I)(uintptr_t)chain,(I)(uintptr_t)frame);CHECK(hook>stale);CHECK(drop(stale)==(I)(int32_t)E_HANDLE);render(1,1);CHECK(count()==1);}
#endif
#ifdef BIT_DX11_TEXT
 CHECK(metric(0)>0);CHECK(metric(1)==metric(2));CHECK(metric(3)>metric(4));CHECK(metric(5)==metric(6));CHECK(metric(7)<metric(8));CHECK(metric(9)==2*metric(2));CHECK(metric(10)==0&&metric(11)==0);CHECK(metric(12)==(I)(int32_t)E_HANDLE);
 for(I i=13;i<=16;i++)CHECK(metric(i)==(I)(int32_t)E_INVALIDARG);
 for(I i=17;i<=19;i++)CHECK(metric(i)==0);
 CHECK(metric(20)>0&&metric(21)>metric(20));CHECK(metric(22)>0&&metric(23)>0);
 I fonts[32];int n=0;I created;while((created=create_font())>0){CHECK(n<32);fonts[n++]=created;}CHECK(created==(I)(int32_t)E_OUTOFMEMORY&&n==28);
 for(int i=0;i<n;i++)CHECK(release_font(fonts[i])==0);CHECK(release_font(fonts[0])==(I)(int32_t)E_HANDLE);
 I text_errors[]={0,(I)(int32_t)E_HANDLE,(I)(int32_t)E_INVALIDARG,(I)(int32_t)E_INVALIDARG,0,(I)(int32_t)E_INVALIDARG,0,0};
 for(I i=1;i<=7;i++){fprintf(stderr,"text scenario %lld\n",i);CHECK(text_scenario(i)==0);expected_error=text_errors[i];render(1,0);CHECK(text_observation()==text_errors[i]);if((i==6||i==7)&&!flip_mode)verify_text_clip(i==7);}
 CHECK(text_scenario(0)==0);expected_error=0;
 for(I i=0;i<100;i++){CHECK(text_page(i)==0);render(1,0);}
 render(1,1);
#endif
 signal_file("ready.flag","ready");
 while(!closing){pump();render(1,need_pixels);need_pixels=0;if(width==800&&height==480)signal_file("resized.flag","800,480");Sleep(10);}
 unload();CHECK(*(void ***)chain==original);render(0,1);
 for(int i=0;i<5;i++){load(path);render(1,0);unload();}
 DWORD gdi,user,process_handles;idle_resources(&gdi,&user,&process_handles);
 for(int i=0;i<100;i++){load(path);render(1,i==0||i==99);unload();CHECK(*(void ***)chain==original);if(i%10==9)fprintf(stderr,"cycle %d: gdi=%lu user=%lu handles=%lu\n",i+1,GetGuiResources(GetCurrentProcess(),0),GetGuiResources(GetCurrentProcess(),1),handles());}
 fprintf(stderr,"baseline: gdi=%lu user=%lu handles=%lu; final: gdi=%lu user=%lu handles=%lu\n",gdi,user,process_handles,GetGuiResources(GetCurrentProcess(),0),GetGuiResources(GetCurrentProcess(),1),handles());
 render(0,1);DWORD final_gdi,final_user,final_handles;idle_resources(&final_gdi,&final_user,&final_handles);CHECK(gdi==final_gdi);CHECK(user==final_user);CHECK(process_handles==final_handles);
 printf("{\"cycles\":100,\"gpu_pixels\":%s,\"format\":\"%s\",\"swap_effect\":\"%s\",\"state_restore\":true,\"resize\":true,\"gdi\":%lu,\"user\":%lu,\"handles\":%lu}\n",flip_mode?"false":"true",rgba_mode?"RGBA":"BGRA",flip_mode?"flip-discard":"sequential",gdi,user,process_handles);fflush(stdout);
 ID3D11DeviceContext_ClearState(context);ID3D11Predicate_Release(host_predicate);ID3D11SamplerState_Release(host_sampler);ID3D11ShaderResourceView_Release(host_view);ID3D11Texture2D_Release(host_texture);ID3D11Buffer_Release(host_constants);ID3D11Buffer_Release(host_data);ID3D11PixelShader_Release(pixel);ID3D11VertexShader_Release(vertex);ID3D11RasterizerState_Release(raster);ID3D11RenderTargetView_Release(target);ID3D11Texture2D_Release(back);IDXGISwapChain_Release(chain);ID3D11DeviceContext_Release(context);ID3D11Device_Release(device);DestroyWindow(window);return 0;
}
