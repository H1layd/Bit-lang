/* Optional DLL-only DX11 module. No code runs from DllMain.
 * The owning host supplies a live swap chain and pauses Present before uninstall.
 * Bit-facing exports use SysV words; Present and callbacks use Windows x64 ABI. */
#define COBJMACROS
#define WINVER 0x0A00
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <wchar.h>
#include <d3d11_1.h>
#include <dxgi1_5.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define m bit_dx11_private_m
#define generation bit_dx11_private_generation
#define present_hook bit_dx11_private_present_hook
#define dispose bit_dx11_private_dispose
#define memory_ok bit_dx11_private_memory_ok
#define number bit_dx11_private_number
#define result bit_dx11_private_result
#define device_iid bit_dx11_private_device_iid
#define device1_iid bit_dx11_private_device1_iid
#define context1_iid bit_dx11_private_context1_iid
#define texture_iid bit_dx11_private_texture_iid
#define swap_iid bit_dx11_private_swap_iid
#define swap_iids bit_dx11_private_swap_iids
#define swap_sizes bit_dx11_private_swap_sizes
#define vertex_shader bit_dx11_private_vertex_shader
#define pixel_shader bit_dx11_private_pixel_shader
#define color_float bit_dx11_private_color_float
#define text_pixel_shader bit_dx11_private_text_pixel_shader
#include "shaders.h"
#define BITABI __attribute__((sysv_abi))
#define EXPORT(n) __asm__("_" #n)
typedef int64_t I;
typedef HRESULT (STDMETHODCALLTYPE *PresentFn)(IDXGISwapChain *,UINT,UINT);
typedef void (*FrameFn)(I,I,I,I);
static const GUID device_iid={0xdb6f6ddb,0xac77,0x4e88,{0x82,0x53,0x81,0x9d,0xf9,0xbb,0xf1,0x40}};
static const GUID device1_iid={0xa04bfb29,0x08ef,0x43d6,{0xa4,0x9c,0xa9,0xbd,0xbd,0xcb,0xe6,0x86}};
static const GUID context1_iid={0xbb2c6faa,0xb5fb,0x4082,{0x8e,0x6b,0x38,0x8b,0x8c,0xfa,0x90,0xe1}};
static const GUID texture_iid={0x6f15aaf2,0xd208,0x4e89,{0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c}};
static const GUID swap_iid={0x310d36a0,0xd2e7,0x4c0a,{0xaa,0x04,0x6a,0x9d,0x23,0xb8,0x88,0x6a}};
static const GUID swap_iids[]={
 {0x3d585d5a,0xbd4a,0x489e,{0xb1,0xf4,0x3d,0xbc,0xb6,0x45,0x2f,0xfb}},
 {0x94d99bdb,0xf1f8,0x4ab0,{0xb2,0x36,0x7d,0xa0,0x17,0x0e,0xda,0xb1}},
 {0xa8be2ac4,0x199f,0x4946,{0xb3,0x31,0x79,0x59,0x9f,0x9b,0x8d,0xe7}},
 {0x790a45f7,0x0d42,0x4876,{0x98,0x3a,0x0a,0x55,0xcf,0xe6,0xf4,0xaa}}};
static const size_t swap_sizes[]={sizeof(IDXGISwapChain4Vtbl),sizeof(IDXGISwapChain3Vtbl),sizeof(IDXGISwapChain2Vtbl),sizeof(IDXGISwapChain1Vtbl)};
typedef struct { I token; HDC dc; HFONT font; HGDIOBJ old_font; int height; } TextFont;
typedef struct { I font; char *text; wchar_t *wide; int count,width,height; size_t cost; ULONGLONG tick; ID3D11ShaderResourceView *view; } TextLabel;
typedef struct {
 IDXGISwapChain *chain; void **original,**clone; PresentFn present; FrameFn callback;
 ID3D11Device *device; ID3D11DeviceContext1 *context; ID3DDeviceContextState *state;
 ID3D11VertexShader *vertex; ID3D11PixelShader *pixel; ID3D11Buffer *constants;
 ID3D11BlendState *blend; ID3D11DepthStencilState *depth; ID3D11RasterizerState *raster;
 DWORD owner; I token,frames; ULONGLONG started; HRESULT error;
 UINT width,height,draws; int in_frame;
 TextFont fonts[32]; TextLabel labels[64]; size_t text_bytes; ULONGLONG text_clock;
 ID3D11PixelShader *text_shader;
} Module;
static Module m;
static I generation;
static I result(HRESULT hr) { if (FAILED(hr) && SUCCEEDED(m.error)) m.error=hr;return (I)(int32_t)hr; }
static int memory_ok(const void *p,size_t bytes,int executable,int writable) {
 uintptr_t start=(uintptr_t)p,end=start+bytes;
 if (!start || end<start) return 0;
 while (start<end) {
  MEMORY_BASIC_INFORMATION q;
  if (!VirtualQuery((void *)start,&q,sizeof(q)) || q.State!=MEM_COMMIT || (q.Protect&(PAGE_NOACCESS|PAGE_GUARD))) return 0;
  if (executable && !(q.Protect&(PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY))) return 0;
  if (writable && !(q.Protect&(PAGE_READWRITE|PAGE_WRITECOPY|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY))) return 0;
  uintptr_t next=(uintptr_t)q.BaseAddress+q.RegionSize;if(next<=start)return 0;start=next;
 }
 return 1;
}
static void bit_dx11_text_done(void);
static void dispose(void) {
 bit_dx11_text_done();
 if(m.raster)ID3D11RasterizerState_Release(m.raster);
 if(m.depth)ID3D11DepthStencilState_Release(m.depth);
 if(m.blend)ID3D11BlendState_Release(m.blend);
 if(m.constants)ID3D11Buffer_Release(m.constants);
 if(m.vertex)ID3D11VertexShader_Release(m.vertex);
 if(m.pixel)ID3D11PixelShader_Release(m.pixel);
 if(m.state)ID3DDeviceContextState_Release(m.state);
 if(m.context)ID3D11DeviceContext1_Release(m.context);
 if(m.device)ID3D11Device_Release(m.device);
 if(m.chain)IDXGISwapChain_Release(m.chain);
 free(m.clone);memset(&m,0,sizeof(m));
}
/* Integers within +/-2^24 have exact binary32 encodings. This avoids adding a
 * host float ABI to Bit's word-based bridge. The GPU performs the real math. */
static uint32_t number(I value) {
 uint32_t sign=0;if(value<0){sign=0x80000000u;value=-value;}
 if(!value)return 0;
 unsigned exponent=0;uint32_t n=(uint32_t)value;for(uint32_t x=n;x>1;x>>=1)++exponent;
 return sign|((exponent+127)<<23)|((n<<(23-exponent))&0x7fffffu);
}
static HRESULT STDMETHODCALLTYPE present_hook(IDXGISwapChain *chain,UINT sync,UINT flags) {
 PresentFn original=m.present;
 if(chain!=m.chain || m.owner!=GetCurrentThreadId() || m.in_frame || (flags&DXGI_PRESENT_TEST))return original(chain,sync,flags);
 ID3D11Texture2D *back=0;ID3D11RenderTargetView *target=0;ID3DDeviceContextState *previous=0;
 HRESULT hr=IDXGISwapChain_GetBuffer(chain,0,&texture_iid,(void **)&back);
 D3D11_TEXTURE2D_DESC desc;
 if(SUCCEEDED(hr)) {
  ID3D11Texture2D_GetDesc(back,&desc);
  if(desc.Width>32768 || desc.Height>32768 || !desc.Width || !desc.Height)hr=E_INVALIDARG;
  if(desc.SampleDesc.Count!=1 || (desc.Format!=DXGI_FORMAT_B8G8R8A8_UNORM && desc.Format!=DXGI_FORMAT_R8G8B8A8_UNORM))hr=DXGI_ERROR_UNSUPPORTED;
 }
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateRenderTargetView(m.device,(ID3D11Resource *)back,0,&target);
 m.error=hr;
 if(SUCCEEDED(hr)) {
  m.width=desc.Width;m.height=desc.Height;m.draws=0;
  ID3D11DeviceContext1_SwapDeviceContextState(m.context,m.state,&previous);
  ID3D11DeviceContext1_OMSetRenderTargets(m.context,1,&target,0);
  float factors[4]={0,0,0,0};
  ID3D11DeviceContext1_OMSetBlendState(m.context,m.blend,factors,0xffffffffu);
  ID3D11DeviceContext1_OMSetDepthStencilState(m.context,m.depth,0);
  ID3D11DeviceContext1_RSSetState(m.context,m.raster);
  union { D3D11_VIEWPORT view;uint32_t words[6]; } v={{0}};
  v.words[2]=number(desc.Width);v.words[3]=number(desc.Height);v.words[5]=0x3f800000;
  ID3D11DeviceContext1_RSSetViewports(m.context,1,&v.view);
  D3D11_RECT scissor={0,0,(LONG)desc.Width,(LONG)desc.Height};
  ID3D11DeviceContext1_RSSetScissorRects(m.context,1,&scissor);
  ID3D11DeviceContext1_IASetInputLayout(m.context,0);
  ID3D11DeviceContext1_IASetPrimitiveTopology(m.context,D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
  ID3D11DeviceContext1_VSSetShader(m.context,m.vertex,0,0);
  ID3D11DeviceContext1_PSSetShader(m.context,m.pixel,0,0);
  ID3D11DeviceContext1_VSSetConstantBuffers(m.context,0,1,&m.constants);
  ID3D11DeviceContext1_PSSetConstantBuffers(m.context,0,1,&m.constants);
  m.in_frame=1;m.callback(desc.Width,desc.Height,++m.frames,GetTickCount64()-m.started);m.in_frame=0;
  /* Do not retain a back buffer in the inactive overlay state: host ResizeBuffers
   * must work without the overlay hooking ResizeBuffers or owning its lifetime. */
  ID3D11DeviceContext1_OMSetRenderTargets(m.context,0,0,0);
  ID3D11DeviceContext1_SwapDeviceContextState(m.context,previous,0);
  if(previous)ID3DDeviceContextState_Release(previous);
 }
 if(target)ID3D11RenderTargetView_Release(target);
 if(back)ID3D11Texture2D_Release(back);
 return original(chain,sync,flags);
}
I bit_dx11_install(I,I) EXPORT(bit_dx11_install) BITABI;
I BITABI bit_dx11_install(I address,I callback) {
 if(m.chain)return (I)(int32_t)HRESULT_FROM_WIN32(ERROR_ALREADY_EXISTS);
 if(!memory_ok((void *)address,sizeof(void *),0,1) || !memory_ok((void *)callback,1,1,0))return (I)(int32_t)E_POINTER;
 IDXGISwapChain *chain=(IDXGISwapChain *)(uintptr_t)address;void **table=*(void ***)chain;
 if(!memory_ok(table,sizeof(IUnknownVtbl),0,0) || !memory_ok(table[0],1,1,0))return (I)(int32_t)E_POINTER;
 /* Readability is not a COM type check: a device pointer is readable too, but
  * calling its slot 7 as GetDevice would use an incompatible function ABI.
  * Require the canonical base swap-chain interface before any such call. */
 IDXGISwapChain *verified=0;
 HRESULT identity=IUnknown_QueryInterface((IUnknown *)chain,&swap_iid,(void **)&verified);
 if(FAILED(identity))return (I)(int32_t)identity;
 if(!verified)return (I)(int32_t)E_NOINTERFACE;
 int canonical=verified==chain;IDXGISwapChain_Release(verified);
 if(!canonical)return (I)(int32_t)E_NOINTERFACE;
 if(!memory_ok(table,sizeof(IDXGISwapChainVtbl),0,0) || !memory_ok(table[8],1,1,0))return (I)(int32_t)E_POINTER;
 size_t bytes=sizeof(IDXGISwapChainVtbl);
 for(unsigned i=0;i<4;i++) {
  IUnknown *view=0;
  if(SUCCEEDED(IDXGISwapChain_QueryInterface(chain,&swap_iids[i],(void **)&view))) {
   if(*(void ***)view==table && swap_sizes[i]>bytes)bytes=swap_sizes[i];
   IUnknown_Release(view);
  }
 }
 if(!memory_ok(table,bytes,0,0))return (I)(int32_t)E_POINTER;
 m.clone=malloc(bytes);if(!m.clone)return (I)(int32_t)E_OUTOFMEMORY;
 memcpy(m.clone,table,bytes);m.original=table;m.present=(PresentFn)table[8];m.callback=(FrameFn)(uintptr_t)callback;
 m.chain=chain;IDXGISwapChain_AddRef(chain);
 HRESULT hr=IDXGISwapChain_GetDevice(chain,&device_iid,(void **)&m.device);
 ID3D11Device1 *device1=0;ID3D11DeviceContext *context=0;
 if(SUCCEEDED(hr))hr=ID3D11Device_QueryInterface(m.device,&device1_iid,(void **)&device1);
 if(SUCCEEDED(hr)) {
  ID3D11Device_GetImmediateContext(m.device,&context);
  hr=ID3D11DeviceContext_QueryInterface(context,&context1_iid,(void **)&m.context);ID3D11DeviceContext_Release(context);
 }
 if(SUCCEEDED(hr)) {
  D3D_FEATURE_LEVEL level=ID3D11Device_GetFeatureLevel(m.device);
  UINT flags=ID3D11Device_GetCreationFlags(m.device)&D3D11_CREATE_DEVICE_SINGLETHREADED?D3D11_1_CREATE_DEVICE_CONTEXT_STATE_SINGLETHREADED:0;
  hr=ID3D11Device1_CreateDeviceContextState(device1,flags,&level,1,D3D11_SDK_VERSION,&device_iid,0,&m.state);
 }
 if(device1)ID3D11Device1_Release(device1);
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateVertexShader(m.device,vertex_shader,sizeof(vertex_shader),0,&m.vertex);
 if(SUCCEEDED(hr))hr=ID3D11Device_CreatePixelShader(m.device,pixel_shader,sizeof(pixel_shader),0,&m.pixel);
 if(SUCCEEDED(hr))hr=ID3D11Device_CreatePixelShader(m.device,text_pixel_shader,sizeof(text_pixel_shader),0,&m.text_shader);
 D3D11_BUFFER_DESC cb={0};cb.ByteWidth=48;cb.Usage=D3D11_USAGE_DEFAULT;cb.BindFlags=D3D11_BIND_CONSTANT_BUFFER;
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateBuffer(m.device,&cb,0,&m.constants);
 D3D11_BLEND_DESC blend={0};D3D11_RENDER_TARGET_BLEND_DESC *b=&blend.RenderTarget[0];
 b->BlendEnable=TRUE;b->SrcBlend=D3D11_BLEND_SRC_ALPHA;b->DestBlend=D3D11_BLEND_INV_SRC_ALPHA;b->BlendOp=D3D11_BLEND_OP_ADD;
 b->SrcBlendAlpha=D3D11_BLEND_ONE;b->DestBlendAlpha=D3D11_BLEND_INV_SRC_ALPHA;b->BlendOpAlpha=D3D11_BLEND_OP_ADD;b->RenderTargetWriteMask=D3D11_COLOR_WRITE_ENABLE_ALL;
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateBlendState(m.device,&blend,&m.blend);
 D3D11_DEPTH_STENCIL_DESC depth={0};depth.DepthWriteMask=D3D11_DEPTH_WRITE_MASK_ZERO;depth.DepthFunc=D3D11_COMPARISON_ALWAYS;
 depth.StencilReadMask=255;depth.StencilWriteMask=255;depth.FrontFace.StencilFailOp=depth.FrontFace.StencilDepthFailOp=depth.FrontFace.StencilPassOp=D3D11_STENCIL_OP_KEEP;depth.FrontFace.StencilFunc=D3D11_COMPARISON_ALWAYS;depth.BackFace=depth.FrontFace;
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateDepthStencilState(m.device,&depth,&m.depth);
 D3D11_RASTERIZER_DESC raster={0};raster.FillMode=D3D11_FILL_SOLID;raster.CullMode=D3D11_CULL_NONE;raster.DepthClipEnable=TRUE;raster.ScissorEnable=TRUE;
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateRasterizerState(m.device,&raster,&m.raster);
 if(FAILED(hr)){dispose();return (I)(int32_t)hr;}
 if(generation==INT64_MAX){dispose();return (I)(int32_t)E_OUTOFMEMORY;}
 m.owner=GetCurrentThreadId();m.started=GetTickCount64();m.token=++generation;m.clone[8]=(void *)present_hook;
 if(InterlockedCompareExchangePointer((void *volatile *)chain,m.clone,table)!=table){dispose();return (I)(int32_t)E_ABORT;}
 return m.token;
}
I bit_dx11_uninstall(I) EXPORT(bit_dx11_uninstall) BITABI;
I BITABI bit_dx11_uninstall(I token) {
 if(!m.chain || token!=m.token)return (I)(int32_t)E_HANDLE;
 if(m.owner!=GetCurrentThreadId())return (I)(int32_t)RPC_E_WRONG_THREAD;
 if(m.in_frame)return result(RPC_E_WRONG_THREAD);
 if(InterlockedCompareExchangePointer((void *volatile *)m.chain,m.original,m.clone)!=m.clone)return result(E_ABORT);
 dispose();return 0;
}
I bit_dx11_status(I) EXPORT(bit_dx11_status) BITABI;
I BITABI bit_dx11_status(I token){if(!m.chain||token!=m.token)return (I)(int32_t)E_HANDLE;if(m.owner!=GetCurrentThreadId())return (I)(int32_t)RPC_E_WRONG_THREAD;return (I)(int32_t)m.error;}
I bit_dx11_round(I,I,I,I,I,I) EXPORT(bit_dx11_round) BITABI;
I BITABI bit_dx11_round(I x,I y,I width,I height,I color,I radius) {
 if(m.owner!=GetCurrentThreadId())return (I)(int32_t)RPC_E_WRONG_THREAD;
 if(!m.in_frame)return result(RPC_E_WRONG_THREAD);
 if(width<0||height<0||width>32768||height>32768||x<-10000000||x>10000000||y<-10000000||y>10000000||radius<0||radius>16384||color<0||color>0xffffffffLL)return result(E_INVALIDARG);
 if(!width||!height)return 0;
 if(m.draws>=4096)return result(HRESULT_FROM_WIN32(ERROR_BUFFER_OVERFLOW));
 if(radius>width/2)radius=width/2;if(radius>height/2)radius=height/2;
 uint32_t p[12]={number(x),number(y),number(width),number(height),
  color_float[(color>>16)&255],color_float[(color>>8)&255],color_float[color&255],color_float[(color>>24)&255],number(m.width),number(m.height),number(radius),0};
 ID3D11DeviceContext1_UpdateSubresource(m.context,(ID3D11Resource *)m.constants,0,0,p,0,0);
 ID3D11DeviceContext1_Draw(m.context,6,0);++m.draws;return 0;
}
I bit_dx11_clip(I,I,I,I) EXPORT(bit_dx11_clip) BITABI;
I BITABI bit_dx11_clip(I x,I y,I width,I height) {
 if(m.owner!=GetCurrentThreadId())return (I)(int32_t)RPC_E_WRONG_THREAD;
 if(!m.in_frame)return result(RPC_E_WRONG_THREAD);
 if(x<-10000000||x>10000000||y<-10000000||y>10000000||width<0||height<0||width>32768||height>32768)return result(E_INVALIDARG);
 I right=x+width,bottom=y+height;if(x<0)x=0;if(y<0)y=0;if(x>m.width)x=m.width;if(y>m.height)y=m.height;
 if(right<x)right=x;if(bottom<y)bottom=y;if(right>m.width)right=m.width;if(bottom>m.height)bottom=m.height;
 D3D11_RECT r={(LONG)x,(LONG)y,(LONG)right,(LONG)bottom};ID3D11DeviceContext1_RSSetScissorRects(m.context,1,&r);return 0;
}

#include "text.inc"
