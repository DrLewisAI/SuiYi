#pragma once
#include "platform.h"

namespace win {
// A single on-demand job runs outside the host document's process. Only the
// two anonymous pipe handles are inherited. The command line contains no data.
struct Translation {
    Handle process,reader;
    uint64_t request=0;
    ULONGLONG deadline=0;
    void discard(){reader.close();process.close();request=0;}
    bool launch(HMODULE module,const sy::Request& task){
        discard();
        auto dir=folder(module);
        if(dir.empty())return false;
        auto exe=dir+L"SuiYi.exe";
        auto arg=L"\""+exe+L"\" --translation";
        Handle input,writer,output;
        SECURITY_ATTRIBUTES security={sizeof(SECURITY_ATTRIBUTES),nullptr,TRUE};
        if(!CreatePipe(&input.h,&writer.h,&security,65536) ||
           !CreatePipe(&reader.h,&output.h,&security,16384))return false;
        if(!SetHandleInformation(reader.h,HANDLE_FLAG_INHERIT,0) ||
           !SetHandleInformation(writer.h,HANDLE_FLAG_INHERIT,0))return false;
        STARTUPINFOEXW si={};
        si.StartupInfo.cb=sizeof(si);
        si.StartupInfo.dwFlags=STARTF_USESTDHANDLES;
        si.StartupInfo.hStdInput=input.h;
        si.StartupInfo.hStdOutput=output.h;
        si.StartupInfo.hStdError=output.h;
        SIZE_T n=0;
        InitializeProcThreadAttributeList(nullptr,1,0,&n);
        if(!n || n>65536)return false;
        std::vector<BYTE> attrs(n);
        si.lpAttributeList=reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attrs.data());
        if(!InitializeProcThreadAttributeList(si.lpAttributeList,1,0,&n))return false;
        HANDLE handles[]={input.h,output.h};
        PROCESS_INFORMATION pi={};
        BOOL ok=UpdateProcThreadAttribute(si.lpAttributeList,0,PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                                          handles,sizeof(handles),nullptr,nullptr) &&
            CreateProcessW(exe.c_str(),arg.data(),nullptr,nullptr,TRUE,EXTENDED_STARTUPINFO_PRESENT|CREATE_NO_WINDOW,
                           nullptr,dir.c_str(),&si.StartupInfo,&pi);
        DeleteProcThreadAttributeList(si.lpAttributeList);
        if(!ok)return false;
        CloseHandle(pi.hThread);
        process.h=pi.hProcess;
        DWORD count=DWORD(std::min<size_t>(task.previous.size(),3));
        if(!sendText(writer.h,task.draft) || !transfer(writer.h,&count,sizeof(count),true))return false;
        for(size_t i=task.previous.size()-count;i<task.previous.size();++i)
            if(!sendText(writer.h,task.previous[i]))return false;
        request=task.id;deadline=GetTickCount64()+25000;
        return true;
    }
    bool poll(sy::Session& state){
        if(!state.waiting || !request){discard();return true;}
        if(WaitForSingleObject(process.h,0)==WAIT_TIMEOUT && GetTickCount64()<deadline)return false;
        sy::Text answer;
        if(GetTickCount64()>=deadline)state.receive(request,{},"请求超时");
        else if(!readText(reader.h,answer)||answer.size()<2)state.receive(request,{},"未能读取译文");
        else if(answer[0]=='1')state.receive(request,answer.substr(1),{});
        else state.receive(request,{},answer.substr(1));
        discard();return true;
    }
};
}
