#include "platform.h"
#include <msctf.h>
#include <richedit.h>
#include <iostream>
using namespace win;
constexpr GUID cls={0xb7dfbc79,0xf966,0x4558,{0xb0,0x59,0x9b,0xc6,0x0d,0xa9,0x41,0x8c}};
constexpr GUID profile={0x166872b6,0x0fec,0x46a7,{0xa8,0xb7,0xa5,0x86,0x16,0xcb,0x7a,0x72}};
constexpr auto service=sizeof(void*)==4?L"SuiYiIME32.dll":L"SuiYiIME.dll";

static void pump(DWORD delay=500){
    DWORD end=GetTickCount()+delay;
    while(static_cast<LONG>(end-GetTickCount())>0){
        MSG msg;
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        Sleep(10);
    }
}
static bool testEditor(ITfThreadMgr* manager,HWND edit){
    ITfKeystrokeMgr* keyboard=nullptr;
    if(FAILED(manager->QueryInterface(IID_ITfKeystrokeMgr,reinterpret_cast<void**>(&keyboard))))return false;
    CLSID foreground{};
    auto foregroundStatus=keyboard->GetForeground(&foreground);
    std::cout<<"Foreground keyboard "<<std::hex<<foregroundStatus<<" matches "<<(foreground==cls)<<"\n";
    auto stroke=[&](WPARAM key){
        if(GetFocus()!=edit){std::cerr<<"Test field lost focus\n";return false;}
        LPARAM flags=1|(MapVirtualKeyW(UINT(key),MAPVK_VK_TO_VSC)<<16);
        BOOL accepted=FALSE;
        auto probe=keyboard->TestKeyDown(key,flags,&accepted);
        if(FAILED(probe)||!accepted){std::cerr<<"Rejected test key "<<std::hex<<probe<<"\n";return false;}
        auto status=keyboard->KeyDown(key,flags,&accepted);
        if(FAILED(status)||!accepted){std::cerr<<"Rejected input "<<std::hex<<status<<"\n";return false;}
        flags|=0xC0000000;
        if(SUCCEEDED(keyboard->TestKeyUp(key,flags,&accepted)) && accepted)keyboard->KeyUp(key,flags,&accepted);
        pump(40);
        return true;
    };
    auto matches=[&](const wchar_t* expected){
        wchar_t actual[80]={};
        GetWindowTextW(edit,actual,80);
        bool same=wcscmp(actual,expected)==0;
        if(!same)std::cerr<<"Sample mismatch expected length "<<wcslen(expected)<<" observed "<<wcslen(actual)<<"\n";
        return same;
    };
    bool ok=foregroundStatus==S_OK && foreground==cls;
    for(auto c:std::string("NIHAO"))ok=ok && stroke(c) && matches(L"");
    std::cout<<"Before space, no literal pinyin "<<ok<<"\n";
    ok=ok && stroke(VK_SPACE) && matches(L"你好");
    if(ok)std::cout<<"PASS nihao and one Space committed one greeting in a real RichEdit control\n";
    for(auto c:std::string("ZHONGWEM"))ok=ok && stroke(c);
    ok=ok && stroke(VK_BACK) && stroke('N') && stroke(VK_SPACE) && matches(L"你好中文");
    if(ok)std::cout<<"PASS correcting a spelling preserved the existing text\n";
    // In English mode the service leaves letters to the app. The app's own
    // insertion moves the caret, which must not bring Chinese input back.
    auto passed=[&](wchar_t c){
        if(GetFocus()!=edit){std::cerr<<"Test field lost focus\n";return false;}
        WPARAM key=LOBYTE(VkKeyScanW(c));
        LPARAM flags=1|(MapVirtualKeyW(UINT(key),MAPVK_VK_TO_VSC)<<16);
        BOOL accepted=TRUE;
        auto probe=keyboard->TestKeyDown(key,flags,&accepted);
        if(FAILED(probe)||accepted){std::cerr<<"English key was taken "<<std::hex<<probe<<"\n";return false;}
        SendMessageW(edit,WM_CHAR,c,flags);
        pump(40);
        return true;
    };
    ok=ok && stroke(VK_SHIFT);
    for(auto c:std::wstring(L"hello world"))ok=ok && passed(c);
    ok=ok && matches(L"你好中文hello world");
    if(ok)std::cout<<"PASS English mode lasted while the app typed two words\n";
    ok=ok && stroke(VK_SHIFT);
    for(auto c:std::string("NIHAO"))ok=ok && stroke(c);
    ok=ok && stroke(VK_SPACE) && matches(L"你好中文hello world你好");
    if(ok)std::cout<<"PASS Shift returned to Chinese\n";
    // Marks are Chinese. A dot or colon behind a digit is left to the app, like the digit.
    auto type=[&](wchar_t c){
        if(GetFocus()!=edit){std::cerr<<"Test field lost focus\n";return false;}
        const auto code=VkKeyScanW(c);
        const WPARAM key=LOBYTE(code);
        LPARAM flags=1|(MapVirtualKeyW(UINT(key),MAPVK_VK_TO_VSC)<<16);
        BYTE keys[256]={};
        GetKeyboardState(keys);
        keys[VK_SHIFT]=(HIBYTE(code)&1)?0x80:0;SetKeyboardState(keys);
        BOOL accepted=FALSE;
        bool sent=SUCCEEDED(keyboard->TestKeyDown(key,flags,&accepted));
        if(accepted)sent=sent && SUCCEEDED(keyboard->KeyDown(key,flags,&accepted)) && accepted;
        else SendMessageW(edit,WM_CHAR,c,flags);
        keyboard->TestKeyUp(key,flags|0xC0000000,&accepted);
        keys[VK_SHIFT]=0;SetKeyboardState(keys);
        pump(40);
        if(!sent)std::cerr<<"Rejected mark\n";
        return sent;
    };
    for(auto c:std::wstring(L"(3.5)12:30,<nihao >\"nihao 1\"\\^_$'"))ok=ok && type(c);
    ok=ok && matches(L"你好中文hello world你好（3.5）12:30，《你好》“你好1”、……——￥‘");
    if(ok)std::cout<<"PASS Chinese marks, a decimal and a time\n";
    keyboard->Release();
    return ok;
}

int run(bool installed){
    auto dir=folder(nullptr);
    HMODULE dll=LoadLibraryExW((dir+service).c_str(),nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32|LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR);
    if(!dll){std::cerr<<"DLL load failed "<<GetLastError()<<"\n";return 3;}
    auto create=reinterpret_cast<HRESULT(WINAPI*)(REFCLSID,REFIID,void**)>(GetProcAddress(dll,"DllGetClassObject"));
    auto unload=reinterpret_cast<HRESULT(WINAPI*)()>(GetProcAddress(dll,"DllCanUnloadNow"));
    if(!create||!unload||!GetProcAddress(dll,"DllRegisterServer")||!GetProcAddress(dll,"DllUnregisterServer"))return 4;
    IClassFactory* factory=nullptr;
    if(FAILED(create(cls,IID_IClassFactory,reinterpret_cast<void**>(&factory)))||!factory)return 5;
    ITfTextInputProcessor* ime=nullptr;
    HRESULT hr=factory->CreateInstance(nullptr,IID_ITfTextInputProcessor,reinterpret_cast<void**>(&ime));
    factory->Release();
    if(FAILED(hr)||!ime||unload()!=S_FALSE)return 6;
    ITfKeyEventSink* events=nullptr;
    if(FAILED(ime->QueryInterface(IID_ITfKeyEventSink,reinterpret_cast<void**>(&events))))return 7;
    BOOL consumed=TRUE;
    events->OnTestKeyDown(nullptr,'N',0,&consumed);
    if(consumed)return 8;
    events->Release();
    ime->Release();
    if(unload()!=S_OK)return 12;
    FreeLibrary(dll);
    std::cout<<"PASS DLL factory, COM interfaces and null context guard\n";
    if(installed){
        std::cout<<"InstallLayoutOrTip request "<<setProfile(true)<<"\n";
        ITfThreadMgr* mgr=nullptr;
        hr=CoCreateInstance(CLSID_TF_ThreadMgr,nullptr,CLSCTX_INPROC_SERVER,IID_ITfThreadMgr,reinterpret_cast<void**>(&mgr));
        if(FAILED(hr)||!mgr)return 9;
        TfClientId id=0;
        hr=mgr->Activate(&id);
        if(FAILED(hr)){std::cerr<<"Thread manager "<<std::hex<<hr<<"\n";return 10;}
        HWND host=CreateWindowExW(0,L"STATIC",L"SuiYi test",WS_OVERLAPPEDWINDOW|WS_VISIBLE,0,0,640,320,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
        HMODULE rich=LoadLibraryExW(L"msftedit.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
        if(!rich)return 18;
        HWND edit=CreateWindowExW(0,MSFTEDIT_CLASS,L"",WS_CHILD|WS_VISIBLE|ES_MULTILINE,0,0,500,160,host,nullptr,GetModuleHandleW(nullptr),nullptr);
        if(!host || !edit)return 17;
        SendMessageW(edit,EM_SETEDITSTYLE,SES_USECTF,SES_USECTF);
        SetFocus(edit);pump();
        ITfInputProcessorProfileMgr* profiles=nullptr;
        hr=CoCreateInstance(CLSID_TF_InputProcessorProfiles,nullptr,CLSCTX_INPROC_SERVER,__uuidof(ITfInputProcessorProfileMgr),reinterpret_cast<void**>(&profiles));
        if(FAILED(hr))return 13;
        ITfTextInputProcessor* installedIme=nullptr;
        hr=CoCreateInstance(cls,nullptr,CLSCTX_INPROC_SERVER,IID_ITfTextInputProcessor,reinterpret_cast<void**>(&installedIme));
        if(FAILED(hr)){std::cerr<<"COM registration "<<std::hex<<hr<<"\n";return 15;}
        installedIme->Release();
        std::cout<<"PASS installed COM class\n";
        LANGID priorLang=0;
        ITfInputProcessorProfiles* legacy=nullptr;
        if(SUCCEEDED(profiles->QueryInterface(IID_ITfInputProcessorProfiles,reinterpret_cast<void**>(&legacy)))){
            LANGID activeLang=0;BOOL isEnabled=FALSE;
            legacy->GetCurrentLanguage(&activeLang);
            auto enableResult=legacy->EnableLanguageProfile(cls,0x0804,profile,TRUE);
            std::cout<<"EnableLanguageProfile "<<std::hex<<enableResult<<"\n";
            auto check=legacy->IsEnabledLanguageProfile(cls,0x0804,profile,&isEnabled);
            std::cout<<"Current LANGID "<<std::hex<<activeLang<<" profile lookup "<<check<<" enabled "<<isEnabled<<"\n";
            priorLang=activeLang;
            if(activeLang!=0x0804){
                HRESULT switched=legacy->ChangeCurrentLanguage(0x0804);
                legacy->GetCurrentLanguage(&activeLang);
                std::cout<<"TEMP test language switch "<<std::hex<<switched<<" now "<<activeLang<<"\n";
            }
            BSTR description=nullptr;
            auto exists=legacy->GetLanguageProfileDescription(cls,0x0804,profile,&description);
            std::cout<<"Profile description status "<<std::hex<<exists<<"\n";
            if(description)SysFreeString(description);
        }
        TF_INPUTPROCESSORPROFILE control{};
        auto controlResult=profiles->GetActiveProfile(GUID_TFCAT_TIP_KEYBOARD,&control);
        std::cout<<"Baseline OS input profile "<<std::hex<<controlResult<<" LANGID "<<control.langid<<" test focus "<<(GetFocus()==edit)<<"\n";
        IEnumTfInputProcessorProfiles* it=nullptr;
        hr=profiles->EnumProfiles(0x0804,&it);
        int entries=0;bool found=false;
        if(it){
            TF_INPUTPROCESSORPROFILE item{};ULONG n=0;
            while(it->Next(1,&item,&n)==S_OK && n){
                entries++;if(item.clsid==cls)found=true;
                if(entries==1){
                    TF_INPUTPROCESSORPROFILE other{};
                    auto checked=profiles->GetProfile(item.dwProfileType,item.langid,item.clsid,item.guidProfile,item.hkl,&other);
                    std::cout<<"Existing profile control "<<std::hex<<checked<<"\n";
                }
            }
            it->Release();
        }
        std::cout<<"Chinese profiles "<<std::dec<<entries<<" includes ours "<<found<<" enumeration "<<std::hex<<hr<<"\n";
        TF_INPUTPROCESSORPROFILE info{};
        hr=profiles->GetProfile(TF_PROFILETYPE_INPUTPROCESSOR,0x0804,cls,profile,nullptr,&info);
        bool registered=hr==S_OK && info.clsid==cls;
        std::cout<<"Profile registration result "<<std::hex<<hr<<" matches "<<registered<<"\n";
        // Only TSF may activate a keyboard service. Ask the OS for this
        // registered profile in the disposable runner's test process.
        constexpr DWORD enableForProcess=0x10000001; // TF_IPPMF_FORPROCESS | TF_IPPMF_ENABLEPROFILE
        hr=profiles->ActivateProfile(TF_PROFILETYPE_INPUTPROCESSOR,0x0804,cls,profile,nullptr,enableForProcess);
        if(FAILED(hr) && legacy){
            HRESULT legacyActivation=legacy->ActivateLanguageProfile(cls,0x0804,profile);
            std::cout<<"ActivateLanguageProfile "<<std::hex<<legacyActivation<<"\n";
        }
        std::cout<<"ActivateProfile result "<<std::hex<<hr<<"\n";
        pump();
        TF_INPUTPROCESSORPROFILE active{};
        HRESULT read=profiles->GetActiveProfile(GUID_TFCAT_TIP_KEYBOARD,&active);
        bool enabled=SUCCEEDED(hr) && read==S_OK && active.clsid==cls && active.guidProfile==profile;
        std::cout<<"Active profile query "<<std::hex<<read<<" LANGID "<<active.langid<<" matches "<<enabled<<"\n";
        bool wrote=enabled && testEditor(mgr,edit);
        if(enabled)profiles->DeactivateProfile(TF_PROFILETYPE_INPUTPROCESSOR,0x0804,cls,profile,nullptr,0);
        if(legacy){
            if(priorLang && priorLang!=0x0804)legacy->ChangeCurrentLanguage(priorLang);
            legacy->Release();
        }
        DestroyWindow(host);
        profiles->Release();mgr->Deactivate();mgr->Release();
        if(!registered)return 14;
        if(!enabled){std::cerr<<"Active profile did not match "<<std::hex<<read<<"\n";return 16;}
        std::cout<<"PASS Windows TSF selected the registered profile\n";
        if(!wrote){std::cerr<<"RichEdit typing did not pass\n";return 19;}
    }
    return 0;
}
int main(int argc,char**){
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 1;
    int result=run(argc>1);
    CoUninitialize();
    return result;
}
