#include "platform.h"
#include <msctf.h>
#include <iostream>
using namespace win;
constexpr GUID cls={0xb7dfbc79,0xf966,0x4558,{0xb0,0x59,0x9b,0xc6,0x0d,0xa9,0x41,0x8c}};
constexpr GUID profile={0x166872b6,0x0fec,0x46a7,{0xa8,0xb7,0xa5,0x86,0x16,0xcb,0x7a,0x72}};

static void pump(){
    DWORD end=GetTickCount()+500;
    while(static_cast<LONG>(end-GetTickCount())>0){
        MSG msg;
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        Sleep(10);
    }
}
int run(bool installed){
    auto dir=folder(nullptr);
    HMODULE dll=LoadLibraryExW((dir+L"SuiYiIME.dll").c_str(),nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32|LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR);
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
        HWND edit=CreateWindowExW(0,L"EDIT",L"",WS_CHILD|WS_VISIBLE|ES_MULTILINE,0,0,500,160,host,nullptr,GetModuleHandleW(nullptr),nullptr);
        if(!host || !edit)return 17;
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
    }
    return 0;
}
int main(int argc,char**){
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 1;
    int result=run(argc>1);
    CoUninitialize();
    return result;
}
