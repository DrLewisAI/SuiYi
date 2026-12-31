#include "platform.h"
#include "panel.h"
#include "request.h"
#include <msctf.h>
#include <initguid.h>
#include <inputscope.h>
#include <atomic>
#include <memory>
#include <new>
#include <algorithm>
#include <cwchar>

namespace {
using namespace win;
using namespace sy;
using C=Command;
constexpr GUID cls={0xb7dfbc79,0xf966,0x4558,{0xb0,0x59,0x9b,0xc6,0x0d,0xa9,0x41,0x8c}};
constexpr GUID profile={0x166872b6,0x0fec,0x46a7,{0xa8,0xb7,0xa5,0x86,0x16,0xcb,0x7a,0x72}};
// Desktop input indicator category (GUID_TFCAT_TIPCAP_SYSTRAYSUPPORT).
// MinGW releases may omit the newer interface from msctf.h. Use its
// published ABI and IID with both compilers.
struct ProcessorEx : ITfTextInputProcessor {
    virtual HRESULT STDMETHODCALLTYPE ActivateEx(ITfThreadMgr*,TfClientId,DWORD) = 0;
};
constexpr GUID extended={0x6e4e2102,0xf9cd,0x433d,{0xb4,0x96,0x30,0x3c,0xe0,0x3a,0x65,0x07}};
constexpr GUID immersive={0x13a016df,0x560b,0x46cd,{0x94,0x7a,0x4c,0x3a,0xf1,0xe0,0xe3,0x5d}};
constexpr GUID tray={0x25504fb4,0x7bab,0x4bc1,{0x9c,0x69,0xcf,0x81,0x89,0x0f,0x0e,0xf5}};
constexpr LANGID lang=MAKELANGID(LANG_CHINESE,SUBLANG_CHINESE_SIMPLIFIED);
constexpr auto desc=L"随译社区版";
HINSTANCE module=nullptr;
std::atomic<long> instances{0};

template<class T> struct Ref {
    T* ptr=nullptr;
    Ref()=default;
    Ref(const Ref&)=delete;
    Ref& operator=(const Ref&)=delete;
    ~Ref(){clear();}
    void clear(){if(ptr){auto old=ptr;ptr=nullptr;old->Release();}}
    T** out(){clear();return &ptr;}
    T* operator->()const{return ptr;}
    bool query(IUnknown* obj){return obj && SUCCEEDED(obj->QueryInterface(__uuidof(T),reinterpret_cast<void**>(out()))) && ptr;}
    bool create(REFCLSID id){return SUCCEEDED(CoCreateInstance(id,nullptr,CLSCTX_INPROC_SERVER,__uuidof(T),reinterpret_cast<void**>(out()))) && ptr;}
};

struct Mapped {
    Handle file,map;
    const uint8_t* bytes=nullptr;size_t size=0;
    explicit Mapped(const wchar_t* name){
        auto dir=folder(module);if(dir.empty())return;
        file.h=CreateFileW((dir+name).c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
        LARGE_INTEGER length{};
        if(file.h==INVALID_HANDLE_VALUE || !GetFileSizeEx(file.h,&length) || length.QuadPart<=0 || length.QuadPart>64000000)return;
        map.h=CreateFileMappingW(file.h,nullptr,PAGE_READONLY,0,0,nullptr);
        if(!map.h)return;
        bytes=static_cast<const uint8_t*>(MapViewOfFile(map.h,FILE_MAP_READ,0,0,0));
        if(bytes)size=size_t(length.QuadPart);
    }
    ~Mapped(){if(bytes)UnmapViewOfFile(bytes);}
};

bool protectedContext(ITfContext* context){
    if(!context)return true;
    TF_STATUS s{};
    if(FAILED(context->GetStatus(&s)) || (s.dwDynamicFlags&(TF_SD_READONLY|TF_SD_LOADING)))return true;
    HWND focus=GetFocus();
    if(focus && (GetWindowLongPtrW(focus,GWL_STYLE)&ES_PASSWORD)){
        wchar_t clsName[64]={}; GetClassNameW(focus,clsName,64);
        if(!_wcsicmp(clsName,L"Edit") || !_wcsnicmp(clsName,L"RichEdit",8))return true;
    }
    Ref<ITfCompartmentMgr> compartments;
    if(compartments.query(context)){
        for(auto key:{GUID_COMPARTMENT_KEYBOARD_DISABLED,GUID_COMPARTMENT_EMPTYCONTEXT}){
            Ref<ITfCompartment> item;
            if(SUCCEEDED(compartments->GetCompartment(key,item.out())) && item.ptr){
                VARIANT value;VariantInit(&value);
                item->GetValue(&value);
                bool blocked=value.vt==VT_I4 && value.lVal!=0;
                VariantClear(&value);
                if(blocked)return true;
            }
        }
    }
    return false;
}

// TSF grants a short-lived edit cookie. Read only selection metadata and
// input scope. No surrounding document text is used to create an AI request.
class Edit final: public ITfEditSession {
    LONG refs=1;
    ITfContext* context;
    std::wstring output;
    bool allowSelection;
public:
    RECT caret{};
    bool allowed=false,inserted=false,selected=false;
    Edit(ITfContext* c,const Text& text,bool replace):context(c),output(wide(text)),allowSelection(replace){context->AddRef();++instances;}
    ~Edit(){context->Release();--instances;}
    ULONG STDMETHODCALLTYPE AddRef()override{return InterlockedIncrement(&refs);}
    ULONG STDMETHODCALLTYPE Release()override{ULONG n=InterlockedDecrement(&refs);if(!n)delete this;return n;}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** dst)override{
        if(!dst)return E_POINTER;*dst=nullptr;
        if(id!=IID_IUnknown && id!=IID_ITfEditSession)return E_NOINTERFACE;
        *dst=static_cast<ITfEditSession*>(this);AddRef();return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DoEditSession(TfEditCookie ec)override{
        TF_SELECTION sel{};ULONG got=0;
        if(FAILED(context->GetSelection(ec,TF_DEFAULT_SELECTION,1,&sel,&got))||!got||!sel.range)return E_FAIL;
        Ref<ITfRange> range;range.ptr=sel.range;
        BOOL empty=FALSE;
        if(FAILED(range->IsEmpty(ec,&empty)))return E_FAIL;
        selected=!empty;
        Ref<ITfReadOnlyProperty> prop;
        if(SUCCEEDED(context->GetAppProperty(GUID_PROP_INPUTSCOPE,prop.out())) && prop.ptr){
            VARIANT value;VariantInit(&value);
            bool privateInput=false;
            if(SUCCEEDED(prop->GetValue(ec,range.ptr,&value)) && value.vt==VT_UNKNOWN){
                Ref<ITfInputScope> scope;
                if(scope.query(value.punkVal)){
                    InputScope* list=nullptr;UINT size=0;
                    if(SUCCEEDED(scope->GetInputScopes(&list,&size))){
                        for(UINT i=0;list && i<size;i++)
                            if(list[i]==IS_PASSWORD || list[i]==IS_PRIVATE || (int(list[i])>=63 && int(list[i])<=66))
                                privateInput=true;
                        CoTaskMemFree(list);
                    }
                }
            }
            VariantClear(&value);
            if(privateInput)return E_ACCESSDENIED;
        }
        allowed=true;
        Ref<ITfContextView> view;
        if(SUCCEEDED(context->GetActiveView(view.out())) && view.ptr){
            BOOL clipped=FALSE;
            if(FAILED(view->GetTextExt(ec,range.ptr,&caret,&clipped)))caret={};
        }
        if(output.empty())return S_OK;
        if(!allowSelection && selected)return E_ACCESSDENIED;
        // Write to the exact range inspected under this edit cookie. A
        // failed caret move must never cause the insertion to be replayed.
        HRESULT hr=range->SetText(ec,0,output.data(),LONG(output.size()));
        inserted=hr==S_OK;
        if(inserted && SUCCEEDED(range->Collapse(ec,TF_ANCHOR_END))){
            TF_SELECTION next={};
            next.range=range.ptr;
            next.style.ase=TF_AE_NONE;
            next.style.fInterimChar=FALSE;
            context->SetSelection(ec,1,&next);
        }
        return hr;
    }
};

class Service final: public ProcessorEx,public ITfKeyEventSink,public ITfThreadMgrEventSink,public ITfTextEditSink {
    LONG refs=1;
    ITfThreadMgr* manager=nullptr;
    TfClientId client=0;
    DWORD events=TF_INVALID_COOKIE,edits=TF_INVALID_COOKIE;
    ITfContext* current=nullptr;
    bool shiftAlone=false,writing=false,localOnly=false,suspended=false;
    Mapped dictionary{L"Pinyin.bin"},segments{L"PhoneSegments.bin"};
    Dictionary dict{dictionary.bytes,dictionary.size,segments.bytes,segments.size};
    Session state{dict};
    Panel panel;Translation job;
    Punctuation marks;
    WPARAM held=0; // last key, until its release or a click
    bool passed=false; // the app types that key itself
    bool clicked=false; // flips with each click
    RECT anchor{};
    RECT told{}; // where the app last said the text is
    bool stale=false; // clicked since then
    unsigned page=0;
    // A click moves the caret. Some apps report that late. In apps that never
    // do, such as Notepad, a double click goes unnoticed.
    void click(){
        if(bool(GetKeyState(VK_LBUTTON)&1)!=clicked){clicked=!clicked;stale=true;held=0;marks.moved();}
    }
    // The app's own typing, clicks and focus changes all end up here. They drop
    // the current input, but only Shift switches between Chinese and English.
    void forget(){
        const bool latin=state.latin;
        click();
        shiftAlone=false;job.discard();state.reset();state.latin=latin;panel.hide();page=0;anchor={};
    }
    void track(ITfContext* c){
        click();
        if(c==current)return;
        forget();
        // A digit or mark can open the field itself, as in a spreadsheet cell.
        if(current && !symbol(held))marks.entered();
        Ref<ITfSource> source;
        if(current){
            if(edits!=TF_INVALID_COOKIE && source.query(current))source->UnadviseSink(edits);
            edits=TF_INVALID_COOKIE;
            current->Release();current=nullptr;
        }
        if(c){
            current=c;current->AddRef();
            if(source.query(c))source->AdviseSink(IID_ITfTextEditSink,static_cast<ITfTextEditSink*>(this),&edits);
        }
    }
    bool activeTarget(){
        if(!manager || !current)return false;
        Ref<ITfDocumentMgr> doc;
        Ref<ITfContext> top;
        return SUCCEEDED(manager->GetFocus(doc.out()))&&doc.ptr&&SUCCEEDED(doc->GetTop(top.out()))&&top.ptr==current;
    }
    // Where to show the candidates. Older apps that draw their own caret, such
    // as WPS, report where the last word went, if anything. Then a click counts
    // more, and a place outside the field is wrong.
    RECT place(const RECT& text){
        if(!EqualRect(&text,&told)){told=text;stale=false;}
        POINT pt={},mouse={};
        RECT box={};
        TF_STATUS status={};
        GUITHREADINFO info={};info.cbSize=sizeof(info);
        HWND focus=GetFocus();
        const bool known=text.bottom>text.top;
        GetGUIThreadInfo(GetCurrentThreadId(),&info);
        if(known && (info.hwndCaret || FAILED(current->GetStatus(&status)) || !(status.dwStaticFlags&TF_SS_TRANSITORY)))return text;
        const bool field=focus && IsWindowVisible(focus) && GetWindowRect(focus,&box);
        const bool pointed=field && GetCursorPos(&mouse) && PtInRect(&box,mouse);
        if(known && (!field || PtInRect(&box,{text.left,text.top})) && !(stale && pointed))return text;
        // Without a system caret, GetCaretPos still succeeds with 0,0.
        if(!info.hwndCaret && pointed)pt=mouse;
        else if(focus && GetCaretPos(&pt))ClientToScreen(focus,&pt);
        else GetCursorPos(&pt);
        const int dpi=GetDpiForWindow(focus);
        const LONG line=std::max<LONG>(MulDiv(20,dpi?dpi:96,96),info.rcCaret.bottom-info.rcCaret.top);
        return {pt.x,pt.y,pt.x+1,pt.y+line};
    }
    bool inspect(const Text& text={}){
        if(!current || protectedContext(current) || !activeTarget())return false;
        bool write=!text.empty();
        auto* action=new Edit(current,text,!state.translate);
        HRESULT result=E_FAIL;
        writing=write;
        auto hr=current->RequestEditSession(client,action,TF_ES_SYNC|(write?TF_ES_READWRITE:TF_ES_READ),&result);
        writing=false;
        bool ok=SUCCEEDED(hr) && result==S_OK && action->allowed && (!write || action->inserted);
        if(!write && ok && !panel.state)anchor={};
        if(!write && ok && (!IsWindowVisible(panel.hwnd)||anchor.bottom<=anchor.top)){
            anchor=place(action->caret);
        }
        action->Release();return ok;
    }
    void draw(){panel.show(state,page,anchor);}
    bool execute(C op,int index=0,const Text& value={}){
        if(!inspect()){forget();return false;}
        auto original=state;
        auto r=state.act(op,index,value);
        if(!r.handled)return false;
        if(!state.busy() && job.request)job.discard();
        if(!r.output.empty()){
            bool inserted=inspect(r.output);
            if(!inserted){
                state=std::move(original);
                state.notice="无法填入或有选区，原文已保留";
            }else{state.confirmInsertion(true);marks.typed(r.output);}
        }
        if(r.request.id && localOnly){
            state.receive(r.request.id,{},"此应用仅支持离线全拼");
        }else if(r.request.id && !job.launch(module,r.request)){
            job.discard();state.receive(r.request.id,{},"无法打开翻译服务");
        }
        page=0;draw();return true;
    }
    static bool shortcut(){
        return GetKeyState(VK_CONTROL)<0||GetKeyState(VK_MENU)<0||GetKeyState(VK_LWIN)<0||GetKeyState(VK_RWIN)<0;
    }
    // The character on a US keyboard, or 0 when the key types no digit or mark.
    static char symbol(WPARAM k){
        const bool shift=GetKeyState(VK_SHIFT)<0;
        if(k>='0'&&k<='9')return shift?")!@#$%^&*("[k-'0']:char(k);
        if(k>=VK_NUMPAD0&&k<=VK_DIVIDE)return "0123456789*+,-./"[k-VK_NUMPAD0];
        switch(k){
        case VK_OEM_COMMA:return shift?'<':',';
        case VK_OEM_PERIOD:return shift?'>':'.';
        case VK_OEM_1:return shift?':':';';
        case VK_OEM_2:return shift?'?':'/';
        case VK_OEM_3:return shift?'~':'`';
        case VK_OEM_4:return shift?'{':'[';
        case VK_OEM_5:return shift?'|':'\\';
        case VK_OEM_6:return shift?'}':']';
        case VK_OEM_7:return shift?'"':'\'';
        case VK_OEM_PLUS:return shift?'+':'=';
        case VK_OEM_MINUS:return shift?'_':'-';
        }
        return 0;
    }
    // The Chinese mark this key types now, or empty for its own character.
    Text mark(WPARAM k)const{
        if(state.latin||(passed&&k==held)||(k>=VK_NUMPAD0&&k<=VK_DIVIDE)||(GetKeyState(VK_CAPITAL)&1))return {};
        auto before=marks;
        if(state.translate){before={};before.typed(std::string_view(state.draft).substr(0,state.draftCaret()));}
        if(state.composing())before.moved(); // The chosen word goes in first.
        return before.mark(symbol(k));
    }
    // The app types this key itself. Some apps report one press twice.
    void pass(WPARAM k,LPARAM flags){
        if(passed && k==held && !(flags&(1L<<30)))return;
        passed=true;held=shortcut()?0:k;
        if(const char c=symbol(held))marks.typed(Text(1,c));
        else if(held==VK_BACK)marks.erased();
        else marks.moved();
    }
    bool accepts(WPARAM k)const{
        if(suspended||!current||!dict.available()||protectedContext(current)||shortcut())return false;
        if(k==VK_SHIFT||k==VK_LSHIFT||k==VK_RSHIFT)return true;
        if(k==VK_SPACE && GetKeyState(VK_SHIFT)<0)return !localOnly;
        if(state.latin && !state.translate)return false;
        if(k>='A'&&k<='Z')return state.translate||state.composing()||(!(GetKeyState(VK_CAPITAL)&1)&&GetKeyState(VK_SHIFT)>=0);
        if(symbol(k))return state.translate||state.composing()||!mark(k).empty();
        if(!state.translate&&!state.composing())return false;
        if(k==VK_PRIOR||k==VK_NEXT)return state.composing();
        if(k==VK_TAB)return state.translate && state.hasPreview();
        return k==VK_BACK||k==VK_SPACE||k==VK_RETURN||k==VK_ESCAPE||k==VK_LEFT||k==VK_RIGHT;
    }
    bool key(ITfContext* context,WPARAM k,LPARAM flags){
        track(context);
        if(k==VK_SHIFT||k==VK_LSHIFT||k==VK_RSHIFT){
            if(!(flags&(1L<<30)))shiftAlone=true;return true;
        }
        shiftAlone=false;
        if(!accepts(k))return false;
        held=k;passed=false;
        bool shift=GetKeyState(VK_SHIFT)<0;
        if(flags&(1L<<30)){
            if(k==VK_SPACE||k==VK_RETURN||k==VK_TAB)return true;
        }
        if(k==VK_SPACE && shift)return execute(C::Translate);
        if(state.composing() && !shift){
            if(k>='1'&&k<='5')return execute(C::Select,int(page*5+k-'1'));
            if(k==VK_PRIOR||k==VK_OEM_MINUS){if(page)page--;draw();return true;}
            if(k==VK_NEXT||k==VK_OEM_PLUS){if((page+1)*5<state.choices.size())page++;draw();return true;}
            if(k==VK_OEM_7)return execute(C::Letter,0,"'");
        }
        switch(k){
        case VK_TAB:return execute(C::Rewrite);
        case VK_SPACE:return execute(C::Space);
        case VK_RETURN:return execute(C::Enter);
        case VK_BACK:return execute(C::Back);
        case VK_ESCAPE:return execute(C::Escape);
        case VK_LEFT:return execute(state.hasPreview()?C::Previous:C::Move,-1);
        case VK_RIGHT:return execute(state.hasPreview()?C::Next:C::Move,1);
        }
        if(k>='A'&&k<='Z'){
            bool upper=bool(GetKeyState(VK_CAPITAL)&1)!=shift;
            if(!state.latin && !upper)return execute(C::Letter,0,Text(1,char(k-'A'+'a')));
            return execute(C::Literal,0,Text(1,char(upper?k:k+32)));
        }
        const char c=symbol(k);
        if(!c)return false;
        const Text chinese=mark(k);
        return execute(C::Literal,0,chinese.empty()?Text(1,c):chinese);
    }
public:
    Service(){++instances;}
    ~Service(){--instances;}
    ULONG STDMETHODCALLTYPE AddRef()override{return InterlockedIncrement(&refs);}
    ULONG STDMETHODCALLTYPE Release()override{ULONG n=InterlockedDecrement(&refs);if(!n)delete this;return n;}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,void** out)override{
        if(!out)return E_POINTER;*out=nullptr;
        if(riid==IID_IUnknown||riid==IID_ITfTextInputProcessor)*out=static_cast<ITfTextInputProcessor*>(this);
        else if(riid==extended)*out=static_cast<ProcessorEx*>(this);
        else if(riid==IID_ITfKeyEventSink)*out=static_cast<ITfKeyEventSink*>(this);
        else if(riid==IID_ITfThreadMgrEventSink)*out=static_cast<ITfThreadMgrEventSink*>(this);
        else if(riid==IID_ITfTextEditSink)*out=static_cast<ITfTextEditSink*>(this);
        else return E_NOINTERFACE;
        AddRef();return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Activate(ITfThreadMgr* mgr,TfClientId id)override{
        return ActivateEx(mgr,id,0);
    }
    HRESULT STDMETHODCALLTYPE ActivateEx(ITfThreadMgr* mgr,TfClientId id,DWORD flags)override{
        if(!mgr||manager)return E_INVALIDARG;
        Ref<ITfThreadMgrEx> advanced;
        DWORD active=0;
        if(advanced.query(mgr)&&SUCCEEDED(advanced->GetActiveFlags(&active)))flags|=active;
        localOnly=(flags&TF_TMF_IMMERSIVEMODE)!=0;
        suspended=(flags&(TF_TMF_SECUREMODE|TF_TMF_UIELEMENTENABLEDONLY))!=0;
        if(suspended)return S_OK;
        if(!dict.available())return HRESULT_FROM_WIN32(ERROR_BAD_FORMAT);
        manager=mgr;manager->AddRef();client=id;
        Ref<ITfKeystrokeMgr> keyboard;
        Ref<ITfSource> src;
        HRESULT hr=S_OK;
        if(!panel.create(module))hr=HRESULT_FROM_WIN32(ERROR_INVALID_WINDOW_HANDLE);
        else if(!src.query(mgr)||!keyboard.query(mgr))hr=E_NOINTERFACE;
        else {
            hr=src->AdviseSink(IID_ITfThreadMgrEventSink,static_cast<ITfThreadMgrEventSink*>(this),&events);
            if(SUCCEEDED(hr))hr=keyboard->AdviseKeyEventSink(client,this,TRUE);
        }
        if(FAILED(hr)){Deactivate();return hr;}
        panel.invoke=[this](C c,int arg){if(activeTarget())execute(c,arg);else forget();};
        panel.poll=[this]{
            if(!activeTarget()){forget();return;}
            if(job.poll(state))draw();
        };
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Deactivate()override{
        // Coming back from another keyboard starts in Chinese again.
        track(nullptr);forget();state.reset();marks={};held=0;panel.close();
        if(manager){
            Ref<ITfKeystrokeMgr> k;Ref<ITfSource> src;
            if(k.query(manager))k->UnadviseKeyEventSink(client);
            if(events!=TF_INVALID_COOKIE && src.query(manager))src->UnadviseSink(events);
            events=TF_INVALID_COOKIE;manager->Release();manager=nullptr;
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnSetFocus(BOOL active)override{if(!active){track(nullptr);held=0;}return S_OK;}
    HRESULT STDMETHODCALLTYPE OnSetFocus(ITfDocumentMgr*,ITfDocumentMgr*)override{track(nullptr);return S_OK;}
    HRESULT STDMETHODCALLTYPE OnInitDocumentMgr(ITfDocumentMgr*)override{return S_OK;}
    HRESULT STDMETHODCALLTYPE OnUninitDocumentMgr(ITfDocumentMgr*)override{return S_OK;}
    HRESULT STDMETHODCALLTYPE OnPushContext(ITfContext*)override{track(nullptr);return S_OK;}
    HRESULT STDMETHODCALLTYPE OnPopContext(ITfContext*)override{track(nullptr);return S_OK;}
    HRESULT STDMETHODCALLTYPE OnEndEdit(ITfContext* c,TfEditCookie,ITfEditRecord* record)override{
        if(c!=current||writing)return S_OK;
        BOOL moved=FALSE;
        if(!record || FAILED(record->GetSelectionStatus(&moved)) || moved)forget();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnTestKeyDown(ITfContext* c,WPARAM k,LPARAM l,BOOL* eat)override{
        if(!eat)return E_POINTER;
        track(c);
        if(k!=VK_SHIFT && k!=VK_LSHIFT && k!=VK_RSHIFT)shiftAlone=false;
        *eat=accepts(k);
        if(!*eat)pass(k,l);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnKeyDown(ITfContext* c,WPARAM k,LPARAM l,BOOL* eat)override{
        if(!eat)return E_POINTER;*eat=FALSE;
        try{*eat=key(c,k,l);}catch(...){forget();}
        if(*eat)passed=false;else pass(k,l);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnTestKeyUp(ITfContext*,WPARAM k,LPARAM,BOOL* eat)override{
        if(!eat)return E_POINTER;
        if(k==held)held=0;
        *eat=(k==VK_SHIFT||k==VK_RSHIFT||k==VK_LSHIFT)&&shiftAlone;return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnKeyUp(ITfContext*,WPARAM k,LPARAM,BOOL* eat)override{
        if(!eat)return E_POINTER;
        *eat=FALSE;
        if((k==VK_SHIFT||k==VK_RSHIFT||k==VK_LSHIFT)&&shiftAlone){
            shiftAlone=false;marks.moved();*eat=execute(C::Language);
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnPreservedKey(ITfContext*,REFGUID,BOOL* eat)override{
        if(eat)*eat=FALSE;return S_OK;
    }
};

class Factory final: public IClassFactory {
    LONG refs=1;
public:
    Factory(){++instances;}
    ~Factory(){--instances;}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid,void** out)override{
        if(!out)return E_POINTER;*out=nullptr;
        if(iid!=IID_IUnknown&&iid!=IID_IClassFactory)return E_NOINTERFACE;
        *out=static_cast<IClassFactory*>(this);AddRef();return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef()override{return InterlockedIncrement(&refs);}
    ULONG STDMETHODCALLTYPE Release()override{ULONG n=InterlockedDecrement(&refs);if(!n)delete this;return n;}
    HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer,REFIID iid,void** out)override{
        if(!out)return E_POINTER;*out=nullptr;
        if(outer)return CLASS_E_NOAGGREGATION;
        try{auto* item=new Service();auto hr=item->QueryInterface(iid,out);item->Release();return hr;}
        catch(...){return E_OUTOFMEMORY;}
    }
    HRESULT STDMETHODCALLTYPE LockServer(BOOL lock)override{if(lock)++instances;else --instances;return S_OK;}
};
}
BOOL WINAPI DllMain(HINSTANCE instance,DWORD why,LPVOID){
    if(why==DLL_PROCESS_ATTACH)module=instance;
    return TRUE;
}
#define SY_EXPORT extern "C" HRESULT WINAPI
SY_EXPORT DllGetClassObject(REFCLSID id,REFIID iid,void** out){
    if(!out)return E_POINTER;
    *out=nullptr;
    if(id!=cls)return CLASS_E_CLASSNOTAVAILABLE;
    auto* factory=new(std::nothrow) Factory();
    if(!factory)return E_OUTOFMEMORY;
    auto h=factory->QueryInterface(iid,out);factory->Release();return h;
}
SY_EXPORT DllCanUnloadNow(){return instances==0?S_OK:S_FALSE;}

// The installer owns the COM class path. Only the OS profile and category
// are managed here, using the documented TSF registration APIs.
static HRESULT registration(bool installing){
    HRESULT init=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    if(FAILED(init)&&init!=RPC_E_CHANGED_MODE)return init;
    HRESULT hr=E_FAIL;
    {
        Ref<ITfInputProcessorProfileMgr> profiles;
        Ref<ITfCategoryMgr> categories;
        if(profiles.create(CLSID_TF_InputProcessorProfiles) && categories.create(CLSID_TF_CategoryMgr)){
            if(installing){
                auto file=folder(module)+L"SuiYi.exe";
                hr=profiles->RegisterProfile(cls,lang,profile,desc,ULONG(wcslen(desc)),file.data(),ULONG(file.size()),0,nullptr,0,TRUE,0);
                if(SUCCEEDED(hr)){
                    hr=categories->RegisterCategory(cls,GUID_TFCAT_TIP_KEYBOARD,cls);
                    if(SUCCEEDED(hr))hr=categories->RegisterCategory(cls,tray,cls);
                    if(SUCCEEDED(hr))hr=categories->RegisterCategory(cls,immersive,cls);
                    if(FAILED(hr)){
                        categories->UnregisterCategory(cls,tray,cls);
                        categories->UnregisterCategory(cls,GUID_TFCAT_TIP_KEYBOARD,cls);
                        profiles->UnregisterProfile(cls,lang,profile,0);
                    }
                }
            }else{
                setProfile(false);
                categories->UnregisterCategory(cls,immersive,cls);
                categories->UnregisterCategory(cls,tray,cls);
                auto a=categories->UnregisterCategory(cls,GUID_TFCAT_TIP_KEYBOARD,cls);
                auto b=profiles->UnregisterProfile(cls,lang,profile,0);
                hr=FAILED(b)?b:a;
                // UnregisterProfile can leave the service container behind.
                // This class owns just one language, so remove its class via TSF too.
                Ref<ITfInputProcessorProfiles> all;
                if(all.query(profiles.ptr)){
                    auto removed=all->Unregister(cls);
                    if(SUCCEEDED(removed))hr=S_OK;
                }
            }
        }
    }
    if(SUCCEEDED(init))CoUninitialize();
    return hr;
}
SY_EXPORT DllRegisterServer(){return registration(true);}
SY_EXPORT DllUnregisterServer(){return registration(false);}
