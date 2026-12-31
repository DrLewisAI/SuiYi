#pragma once
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef UNICODE
#define UNICODE
#define _UNICODE
#endif
#include <windows.h>
#include <array>
#include <cstdint>
#include <string>
#include <vector>
#include "core.h"

namespace win {
inline std::wstring wide(const sy::Text& text) {
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),int(text.size()),nullptr,0);
    std::wstring s(n,L'\0');
    if(n)MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),int(text.size()),s.data(),n);
    return s;
}
inline sy::Text utf8(const std::wstring& w){
    int n=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w.data(),int(w.size()),nullptr,0,nullptr,nullptr);
    sy::Text s(n,'\0');
    if(n)WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w.data(),int(w.size()),s.data(),n,nullptr,nullptr);
    return s;
}
struct Handle {
    HANDLE h=nullptr;
    Handle()=default;
    explicit Handle(HANDLE value):h(value){}
    Handle(const Handle&)=delete;
    Handle& operator=(const Handle&)=delete;
    void close(){if(h && h!=INVALID_HANDLE_VALUE)CloseHandle(h);h=nullptr;}
    ~Handle(){close();}
};
inline std::wstring folder(HMODULE mod){
    std::wstring file(32768,L'\0');
    DWORD n=GetModuleFileNameW(mod,file.data(),DWORD(file.size()));
    if(n==0 || n>=file.size())return {};
    file.resize(n);return file.substr(0,file.find_last_of(L"\\")+1);
}
inline bool transfer(HANDLE h,void* data,DWORD bytes,bool writing){
    char* p=static_cast<char*>(data);
    while(bytes){
        DWORD done=0;
        if(!(writing?WriteFile(h,p,bytes,&done,nullptr):ReadFile(h,p,bytes,&done,nullptr)) || !done)return false;
        bytes-=done;p+=done;
    }
    return true;
}
inline bool sendText(HANDLE h,const sy::Text& text){
    DWORD size=DWORD(text.size());
    return size<=8192 && transfer(h,&size,sizeof(size),true) &&
           transfer(h,const_cast<char*>(text.data()),size,true);
}
inline bool readText(HANDLE h,sy::Text& text,DWORD maximum=8192){
    DWORD size=0;
    if(!transfer(h,&size,sizeof(size),false)||size>maximum)return false;
    text.resize(size);return transfer(h,text.data(),size,false);
}
}

namespace win {
// Only change this input profile. Do not set a default or reorder other keyboards.
inline bool setProfile(bool enabled) {
    constexpr auto profile=L"0x0804:{B7DFBC79-F966-4558-B059-9BC60DA9418C}{166872B6-0FEC-46A7-A8B7-A58616CB7A72}";
    HMODULE api=LoadLibraryExW(L"input.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
    if(!api)return false;
    auto toggle=reinterpret_cast<BOOL(WINAPI*)(LPCWSTR,DWORD)>(GetProcAddress(api,"InstallLayoutOrTip"));
    constexpr DWORD uninstall=0x00000001;
    bool ok=toggle && toggle(profile,enabled?0:uninstall);
    FreeLibrary(api);
    return ok;
}
}
