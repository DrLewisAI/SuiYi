#include "platform.h"
#include <msctf.h>
#include <iostream>
using namespace win;
constexpr GUID cls={0xb7dfbc79,0xf966,0x4558,{0xb0,0x59,0x9b,0xc6,0x0d,0xa9,0x41,0x8c}};
constexpr GUID profile={0x166872b6,0x0fec,0x46a7,{0xa8,0xb7,0xa5,0x86,0x16,0xcb,0x7a,0x72}};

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
    ITfThreadMgr* mgr=nullptr;
    hr=CoCreateInstance(CLSID_TF_ThreadMgr,nullptr,CLSCTX_INPROC_SERVER,IID_ITfThreadMgr,reinterpret_cast<void**>(&mgr));
    if(FAILED(hr)||!mgr)return 9;
    TfClientId id=0;
    hr=mgr->Activate(&id);
    if(FAILED(hr)){std::cerr<<"Thread manager "<<std::hex<<hr<<"\n";return 10;}
    // The document manager and the text service have different TSF client IDs.
    ITfClientId* ids=nullptr;
    hr=mgr->QueryInterface(__uuidof(ITfClientId),reinterpret_cast<void**>(&ids));
    if(FAILED(hr))return 15;
    TfClientId serviceId=0;
    hr=ids->GetClientId(cls,&serviceId);ids->Release();
    if(FAILED(hr)){std::cerr<<"Client ID "<<std::hex<<hr<<"\n";return 16;}
    hr=ime->Activate(mgr,serviceId);
    if(FAILED(hr)){std::cerr<<"Input service "<<std::hex<<hr<<"\n";return 11;}
    ime->Deactivate();ime->Release();mgr->Deactivate();mgr->Release();
    if(unload()!=S_OK)return 12;
    FreeLibrary(dll);
    if(installed){
        ITfInputProcessorProfileMgr* profiles=nullptr;
        hr=CoCreateInstance(CLSID_TF_InputProcessorProfiles,nullptr,CLSCTX_INPROC_SERVER,__uuidof(ITfInputProcessorProfileMgr),reinterpret_cast<void**>(&profiles));
        if(FAILED(hr))return 13;
        TF_INPUTPROCESSORPROFILE info{};
        hr=profiles->GetProfile(1,0x0804,cls,profile,nullptr,&info);
        profiles->Release();
        if(hr!=S_OK||info.clsid!=cls)return 14;
    }
    std::cout<<"PASS DLL, COM, TSF activation and deactivation, missing context guard\n";
    return 0;
}
int main(int argc,char**){
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 1;
    int result=run(argc>1);
    CoUninitialize();
    return result;
}
