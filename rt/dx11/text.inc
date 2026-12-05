/* Native UTF-8 text resources; included only in the opt-in DX11 module.
 * GDI rasterizes a bounded grayscale mask once; a cached R8 texture is drawn
 * by DX11. No GDI operation paints the host window or its back buffer. */
#define TEXT_LIMIT 16384
#define TEXT_BUDGET (16u*1024u*1024u)
static I bit_dx11_font_generation;
static HRESULT bit_dx11_text_owner(void) {
 if(!m.chain)return E_HANDLE;
 if(m.owner!=GetCurrentThreadId())return RPC_E_WRONG_THREAD;
 return S_OK;
}
static TextFont *bit_dx11_text_font(I token){for(unsigned i=0;i<32;i++)if(m.fonts[i].token==token&&token>0)return &m.fonts[i];return 0;}
static void bit_dx11_text_label_free(TextLabel *l){
 if(!l->text)return;
 if(l->view)ID3D11ShaderResourceView_Release(l->view);
 free(l->text);free(l->wide);m.text_bytes-=l->cost;memset(l,0,sizeof(*l));
}
static int bit_dx11_text_room(size_t cost,TextLabel *except){
 if(cost>TEXT_BUDGET)return 0;
 while(m.text_bytes>TEXT_BUDGET-cost){
  TextLabel *old=0;
  for(unsigned i=0;i<64;i++){TextLabel *l=&m.labels[i];if(l->text&&l!=except&&(!old||l->tick<old->tick))old=l;}
  if(!old)return 0;bit_dx11_text_label_free(old);
 }
 return 1;
}
static void bit_dx11_text_font_done(TextFont *f){
 if(f->old_font)SelectObject(f->dc,f->old_font);
 if(f->font)DeleteObject(f->font);if(f->dc)DeleteDC(f->dc);memset(f,0,sizeof(*f));
}
static void bit_dx11_text_done(void){
 for(unsigned i=0;i<64;i++)bit_dx11_text_label_free(&m.labels[i]);
 for(unsigned i=0;i<32;i++)bit_dx11_text_font_done(&m.fonts[i]);
 if(m.text_shader)ID3D11PixelShader_Release(m.text_shader);
}
I bit_dx11_font(const char *,I) EXPORT(bit_dx11_font) BITABI;
I BITABI bit_dx11_font(const char *family,I size){
 HRESULT hr=bit_dx11_text_owner();if(FAILED(hr))return (I)(int32_t)hr;
 if(size<6||size>256)return result(E_INVALIDARG);
 wchar_t face[LF_FACESIZE],actual[LF_FACESIZE];
 if(!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,family,-1,face,LF_FACESIZE)||!face[0])return result(E_INVALIDARG);
 TextFont *target=0;for(unsigned i=0;i<32;i++)if(!m.fonts[i].token){target=&m.fonts[i];break;}
 if(!target||bit_dx11_font_generation==INT64_MAX)return result(E_OUTOFMEMORY);
 TextFont f={0};f.dc=CreateCompatibleDC(0);if(!f.dc)return result(E_FAIL);
 f.font=CreateFontW(-(int)size,0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,DEFAULT_PITCH|FF_DONTCARE,face);
 if(!f.font){bit_dx11_text_font_done(&f);return result(E_FAIL);}
 f.old_font=SelectObject(f.dc,f.font);
 if(!f.old_font||f.old_font==HGDI_ERROR){f.old_font=0;bit_dx11_text_font_done(&f);return result(E_FAIL);}
 TEXTMETRICW metrics;
 if(!GetTextFaceW(f.dc,LF_FACESIZE,actual)||CompareStringOrdinal(face,-1,actual,-1,TRUE)!=CSTR_EQUAL||!GetTextMetricsW(f.dc,&metrics)){bit_dx11_text_font_done(&f);return result(E_INVALIDARG);}
 f.height=metrics.tmHeight;f.token=++bit_dx11_font_generation;*target=f;return f.token;
}
I bit_dx11_font_free(I) EXPORT(bit_dx11_font_free) BITABI;
I BITABI bit_dx11_font_free(I token){
 HRESULT hr=bit_dx11_text_owner();if(FAILED(hr))return (I)(int32_t)hr;
 TextFont *f=bit_dx11_text_font(token);if(!f)return result(E_HANDLE);
 for(unsigned i=0;i<64;i++)if(m.labels[i].font==token)bit_dx11_text_label_free(&m.labels[i]);
 bit_dx11_text_font_done(f);return 0;
}
I bit_dx11_font_height(I) EXPORT(bit_dx11_font_height) BITABI;
I BITABI bit_dx11_font_height(I token){HRESULT hr=bit_dx11_text_owner();if(FAILED(hr))return (I)(int32_t)hr;TextFont *f=bit_dx11_text_font(token);if(!f)return result(E_HANDLE);return f->height;}
static HRESULT bit_dx11_text_label(const char *text,I token,TextLabel **out){
 TextFont *f=bit_dx11_text_font(token);if(!f)return E_HANDLE;
 size_t length=0;while(length<=TEXT_LIMIT&&text[length])length++;
 if(length>TEXT_LIMIT)return E_INVALIDARG;
 for(unsigned i=0;i<64;i++){TextLabel *l=&m.labels[i];if(l->text&&l->font==token&&!strcmp(l->text,text)){l->tick=++m.text_clock;*out=l;return S_OK;}}
 int count=length?MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)length,0,0):0;
 if(length&&!count)return E_INVALIDARG;
 size_t cost=length+1+((size_t)count+1)*sizeof(wchar_t);
 wchar_t *wide=malloc(((size_t)count+1)*sizeof(*wide));if(!wide)return E_OUTOFMEMORY;
 if(count&&!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)length,wide,count)){free(wide);return E_INVALIDARG;}wide[count]=0;
 RECT rect={0};
 if(count&&!DrawTextW(f->dc,wide,count,&rect,DT_LEFT|DT_TOP|DT_NOPREFIX|DT_EXPANDTABS|DT_CALCRECT)){free(wide);return E_FAIL;}
 if(rect.right<0||rect.bottom<0||rect.right>4096||rect.bottom>4096||(size_t)rect.right*rect.bottom>4u*1024u*1024u){free(wide);return E_INVALIDARG;}
 if(!bit_dx11_text_room(cost,0)){free(wide);return E_OUTOFMEMORY;}
 TextLabel *slot=0,*old=0;
 for(unsigned i=0;i<64;i++){TextLabel *l=&m.labels[i];if(!l->text){slot=l;break;}if(!old||l->tick<old->tick)old=l;}
 if(!slot){slot=old;bit_dx11_text_label_free(slot);}
 char *copy=malloc(length+1);if(!copy){free(wide);return E_OUTOFMEMORY;}memcpy(copy,text,length+1);
 slot->font=token;slot->text=copy;slot->wide=wide;slot->count=count;slot->width=rect.right;slot->height=rect.bottom;slot->cost=cost;slot->tick=++m.text_clock;m.text_bytes+=cost;*out=slot;return S_OK;
}
static HRESULT bit_dx11_text_texture(TextLabel *l){
 if(l->view||!l->width||!l->height)return S_OK;
 size_t pixels=(size_t)l->width*l->height;
 if(!bit_dx11_text_room(pixels,l))return E_OUTOFMEMORY;
 TextFont *f=bit_dx11_text_font(l->font);
 BITMAPINFO info={0};info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);info.bmiHeader.biWidth=l->width;info.bmiHeader.biHeight=-l->height;info.bmiHeader.biPlanes=1;info.bmiHeader.biBitCount=32;info.bmiHeader.biCompression=BI_RGB;
 void *bits=0;HBITMAP bitmap=CreateDIBSection(f->dc,&info,DIB_RGB_COLORS,&bits,0,0);if(!bitmap)return E_OUTOFMEMORY;
 HGDIOBJ previous=SelectObject(f->dc,bitmap);if(!previous||previous==HGDI_ERROR){DeleteObject(bitmap);return E_FAIL;}
 memset(bits,0,pixels*4);SetTextColor(f->dc,RGB(255,255,255));SetBkMode(f->dc,TRANSPARENT);
 RECT rect={0,0,l->width,l->height};HRESULT hr=S_OK;unsigned char *alpha=0;ID3D11Texture2D *texture=0;
 if(!DrawTextW(f->dc,l->wide,l->count,&rect,DT_LEFT|DT_TOP|DT_NOPREFIX|DT_EXPANDTABS)||!GdiFlush()){hr=E_FAIL;goto done;}
 alpha=malloc(pixels);if(!alpha){hr=E_OUTOFMEMORY;goto done;}
 for(size_t i=0;i<pixels;i++){unsigned char *p=(unsigned char *)bits+4*i;unsigned char a=p[0];if(p[1]>a)a=p[1];if(p[2]>a)a=p[2];alpha[i]=a;}
 D3D11_TEXTURE2D_DESC desc={0};desc.Width=l->width;desc.Height=l->height;desc.MipLevels=desc.ArraySize=1;desc.Format=DXGI_FORMAT_R8_UNORM;desc.SampleDesc.Count=1;desc.Usage=D3D11_USAGE_IMMUTABLE;desc.BindFlags=D3D11_BIND_SHADER_RESOURCE;
 D3D11_SUBRESOURCE_DATA data={alpha,(UINT)l->width,0};hr=ID3D11Device_CreateTexture2D(m.device,&desc,&data,&texture);
 if(SUCCEEDED(hr))hr=ID3D11Device_CreateShaderResourceView(m.device,(ID3D11Resource *)texture,0,&l->view);
 if(SUCCEEDED(hr)){m.text_bytes+=pixels;l->cost+=pixels;}
done:
 if(texture)ID3D11Texture2D_Release(texture);free(alpha);SelectObject(f->dc,previous);DeleteObject(bitmap);return hr;
}
static I bit_dx11_text_measure(const char *text,I font,int height){
 HRESULT hr=bit_dx11_text_owner();if(FAILED(hr))return (I)(int32_t)hr;TextLabel *l=0;hr=bit_dx11_text_label(text,font,&l);if(FAILED(hr))return result(hr);return height?l->height:l->width;
}
I bit_dx11_text_width(const char *,I) EXPORT(bit_dx11_text_width) BITABI;
I BITABI bit_dx11_text_width(const char *text,I font){return bit_dx11_text_measure(text,font,0);}
I bit_dx11_text_height(const char *,I) EXPORT(bit_dx11_text_height) BITABI;
I BITABI bit_dx11_text_height(const char *text,I font){return bit_dx11_text_measure(text,font,1);}
I bit_dx11_text(I,I,const char *,I,I) EXPORT(bit_dx11_text) BITABI;
I BITABI bit_dx11_text(I x,I y,const char *text,I color,I font){
 HRESULT hr=bit_dx11_text_owner();if(FAILED(hr))return (I)(int32_t)hr;
 if(!m.in_frame)return result(RPC_E_WRONG_THREAD);
 if(x<-10000000||x>10000000||y<-10000000||y>10000000||color<0||color>0xffffffffLL)return result(E_INVALIDARG);
 TextLabel *l=0;hr=bit_dx11_text_label(text,font,&l);if(FAILED(hr))return result(hr);
 if(!l->width||!l->height)return 0;
 if(x>=m.width||y>=m.height||x+l->width<=0||y+l->height<=0)return 0;
 if(m.draws>=4096)return result(HRESULT_FROM_WIN32(ERROR_BUFFER_OVERFLOW));
 hr=bit_dx11_text_texture(l);if(FAILED(hr))return result(hr);
 uint32_t p[12]={number(x),number(y),number(l->width),number(l->height),color_float[(color>>16)&255],color_float[(color>>8)&255],color_float[color&255],color_float[(color>>24)&255],number(m.width),number(m.height),0,0};
 ID3D11DeviceContext1_UpdateSubresource(m.context,(ID3D11Resource *)m.constants,0,0,p,0,0);
 ID3D11DeviceContext1_PSSetShader(m.context,m.text_shader,0,0);ID3D11DeviceContext1_PSSetShaderResources(m.context,0,1,&l->view);
 ID3D11DeviceContext1_Draw(m.context,6,0);++m.draws;
 ID3D11ShaderResourceView *none=0;ID3D11DeviceContext1_PSSetShaderResources(m.context,0,1,&none);ID3D11DeviceContext1_PSSetShader(m.context,m.pixel,0,0);return 0;
}
/* Dynamic integer labels do not require allocating a Bit string. */
static char *bit_dx11_text_integer(char *end,I value){
 *--end=0;uint64_t magnitude=value<0?0-(uint64_t)value:(uint64_t)value;
 do{*--end=(char)('0'+magnitude%10);magnitude/=10;}while(magnitude);
 if(value<0)*--end='-';return end;
}
I bit_dx11_number(I,I,I,I,I) EXPORT(bit_dx11_number) BITABI;
I BITABI bit_dx11_number(I x,I y,I value,I color,I font){char buffer[32];return bit_dx11_text(x,y,bit_dx11_text_integer(buffer+sizeof(buffer),value),color,font);}
I bit_dx11_number_width(I,I) EXPORT(bit_dx11_number_width) BITABI;
I BITABI bit_dx11_number_width(I value,I font){char buffer[32];return bit_dx11_text_measure(bit_dx11_text_integer(buffer+sizeof(buffer),value),font,0);}
