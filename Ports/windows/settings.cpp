#include "platform.h"
#include <wincred.h>
#include <winhttp.h>
#include <algorithm>
#include <memory>
#include <stdexcept>

namespace {
using namespace win;
using namespace sy;
constexpr auto deep=L"SuiYi.Community.DeepSeek";
constexpr auto google=L"SuiYi.Community.Helium";
constexpr auto pref=L"Software\\SuiYiCommunity\\Input";
bool helium(){
    DWORD v=0,n=sizeof(v);
    return RegGetValueW(HKEY_CURRENT_USER,pref,L"Helium",RRF_RT_REG_DWORD,nullptr,&v,&n)==ERROR_SUCCESS && v==1;
}
bool choose(bool h){
    DWORD v=h?1:0;
    return RegSetKeyValueW(HKEY_CURRENT_USER,pref,L"Helium",REG_DWORD,&v,sizeof(v))==ERROR_SUCCESS;
}
struct Secret{
    PCREDENTIALW entry=nullptr;
    explicit Secret(bool h){CredReadW(h?google:deep,CRED_TYPE_GENERIC,0,&entry);}
    ~Secret(){
        if(entry){SecureZeroMemory(entry->CredentialBlob,entry->CredentialBlobSize);CredFree(entry);}
    }
    bool valid()const{return entry && entry->CredentialBlobSize>=16 && entry->CredentialBlobSize<=512;}
};
struct Web {
    HINTERNET h;
    explicit Web(HINTERNET value):h(value){if(!h)throw std::runtime_error("request");}
    ~Web(){WinHttpCloseHandle(h);}
};
bool allowed(const Text& value){
    return value.size()>=16 && value.size()<=512 &&
        value.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")==Text::npos;
}
Text translate(const Request& r){
    bool h=helium();
    Secret secret(h);
    if(!secret.valid())return "0打开「随译设置」配置自己的密钥";
    auto provider=h?Service::Helium:Service::DeepSeek;
    Text payload=body(provider,r);
    Web session(WinHttpOpen(L"SuiYi-Community/0.1",WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                             WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0));
    WinHttpSetTimeouts(session.h,4000,6000,6000,13000);
    Web server(WinHttpConnect(session.h,h?L"generativelanguage.googleapis.com":L"api.deepseek.com",
                              INTERNET_DEFAULT_HTTPS_PORT,0));
    auto path=h?L"/v1beta/models/gemini-helium:generateContent":L"/chat/completions";
    Web request(WinHttpOpenRequest(server.h,L"POST",path,nullptr,WINHTTP_NO_REFERER,
                                    WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE));
    DWORD mode=WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if(!WinHttpSetOption(request.h,WINHTTP_OPTION_REDIRECT_POLICY,&mode,sizeof(mode)))return "0请求已停止";
    Text raw(reinterpret_cast<const char*>(secret.entry->CredentialBlob),secret.entry->CredentialBlobSize);
    if(!allowed(raw))return "0请检查密钥";
    std::wstring headers=L"Content-Type: application/json; charset=utf-8\r\n";
    headers+=h?L"x-goog-api-key: ":L"Authorization: Bearer ";
    headers.append(raw.begin(),raw.end());
    SecureZeroMemory(raw.data(),raw.size());
    BOOL sent=WinHttpSendRequest(request.h,headers.c_str(),DWORD(headers.size()),payload.data(),
                                  DWORD(payload.size()),DWORD(payload.size()),0);
    SecureZeroMemory(headers.data(),headers.size()*sizeof(wchar_t));
    if(!sent||!WinHttpReceiveResponse(request.h,nullptr))return "0网络不可用，请重试";
    DWORD status=0,n=sizeof(status);
    if(!WinHttpQueryHeaders(request.h,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX,&status,&n,WINHTTP_NO_HEADER_INDEX)||status!=200)
        return status==401||status==403?"0请检查服务商和密钥":"0服务暂不可用，请稍后重试";
    Text response;char buffer[4096];
    for(;;){
        DWORD got=0;
        if(!WinHttpReadData(request.h,buffer,sizeof(buffer),&got)||response.size()+got>131072)
            return "0无法读取译文";
        if(!got)break;
        response.append(buffer,got);
    }
    auto output=decodeReply(provider,response);
    if(output.empty()||output.size()>8100)return "0译文格式异常，请重试";
    if(!preservesDetails(r.draft,output))return "0数字、链接或编号变化，已保留原文";
    return "1"+output;
}
// No keys, messages or responses in arguments, logs, or temporary files.
int work(){
    HANDLE in=GetStdHandle(STD_INPUT_HANDLE),out=GetStdHandle(STD_OUTPUT_HANDLE);
    if(GetFileType(in)!=FILE_TYPE_PIPE || GetFileType(out)!=FILE_TYPE_PIPE)return 4;
    Request r; DWORD count=0;
    if(!readText(in,r.draft,4096)||!transfer(in,&count,sizeof(count),false)||count>3)return 5;
    r.previous.resize(count);
    for(auto& item:r.previous)if(!readText(in,item))return 5;
    try{return sendText(out,translate(r))?0:6;}
    catch(...){sendText(out,"0无法完成翻译");return 7;}
}

HWND box,choice,statusText;HFONT normal,title;
bool selected(){return SendMessageW(choice,CB_GETCURSEL,0,0)==1;}
void showState(){
    SetWindowTextW(box,L"");
    bool h=selected();
    SetWindowTextW(statusText,Secret(h).valid()?
        (h==helium()?L"当前服务已配置。留空可继续使用。":L"已保存。留空后点击「保存并使用」切换。"):
        L"未设置。离线中文输入不需要密钥。");
}
void save(){
    wchar_t value[514]={};
    GetWindowTextW(box,value,514);
    Text raw=utf8(value);SecureZeroMemory(value,sizeof(value));
    bool h=selected();
    if(raw.empty()){
        if(!Secret(h).valid()){SetWindowTextW(statusText,L"请先填写密钥。");return;}
    }else{
        if(!allowed(raw)||h==(raw.rfind("sk-",0)==0)){
            SetWindowTextW(statusText,L"请核对密钥格式和服务商。");return;
        }
        CREDENTIALW c={};
        c.Type=CRED_TYPE_GENERIC;c.Persist=CRED_PERSIST_LOCAL_MACHINE;
        c.TargetName=const_cast<wchar_t*>(h?google:deep);
        c.CredentialBlobSize=DWORD(raw.size());
        c.CredentialBlob=reinterpret_cast<LPBYTE>(raw.data());
        BOOL ok=CredWriteW(&c,0);SecureZeroMemory(raw.data(),raw.size());
        if(!ok){SetWindowTextW(statusText,L"系统凭据管理器保存失败。");return;}
    }
    if(!choose(h)){SetWindowTextW(statusText,L"服务选择保存失败。");return;}
    showState();
}
LRESULT CALLBACK ui(HWND window,UINT msg,WPARAM w,LPARAM l){
    if(msg==WM_CREATE){
        const int dpi=int(GetDpiForWindow(window));
        auto px=[dpi](int n){return MulDiv(n,dpi,96);};
        auto font=[&](int h,int weight){return CreateFontW(-px(h),0,0,0,weight,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");};
        normal=font(15,400);title=font(23,600);
        auto add=[&](const wchar_t* kind,const wchar_t* label,int x,int y,int width,int height,int id,DWORD style=0){
            auto ctrl=CreateWindowExW(0,kind,label,WS_CHILD|WS_VISIBLE|style,px(x),px(y),px(width),px(height),
                                  window,reinterpret_cast<HMENU>(INT_PTR(id)),nullptr,nullptr);
            SendMessageW(ctrl,WM_SETFONT,reinterpret_cast<WPARAM>(id==1?title:normal),TRUE);return ctrl;
        };
        add(L"static",L"随译  /  Windows 开发预览",24,16,450,40,1);
        add(L"static",L"Win + 空格选随译，轻按 Shift 切中英文。\r\nShift + 空格进出翻译，空格选词、翻译、确认填入。\r\nTab 换个说法，左右键查看历史，Esc 取消。",24,65,460,80,0);
        add(L"static",L"翻译服务",24,156,120,29,0);
        choice=add(L"combobox",L"",150,151,310,155,2,CBS_DROPDOWNLIST|WS_TABSTOP);
        SendMessageW(choice,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(L"DeepSeek Flash"));
        SendMessageW(choice,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(L"Google Helium"));
        SendMessageW(choice,CB_SETCURSEL,helium()?1:0,0);
        add(L"static",L"个人 API 密钥",24,204,120,26,0);
        box=add(L"edit",L"",150,199,310,29,3,WS_TABSTOP|ES_PASSWORD|ES_AUTOHSCROLL|WS_BORDER);
        SendMessageW(box,EM_SETLIMITTEXT,512,0);
        statusText=add(L"static",L"",25,246,450,25,4);
        add(L"button",L"保存并使用",24,288,210,41,5,BS_DEFPUSHBUTTON|WS_TABSTOP);
        add(L"button",L"移除所选密钥",252,288,207,41,6,WS_TABSTOP);
        add(L"static",L"密钥保存在当前用户的 Windows 凭据管理器中。仅在确认翻译或改写时提交本句，改写会附上先前译文，可能产生费用。",24,351,445,68,0);
        add(L"button",L"为当前用户启用随译",24,415,213,38,7,WS_TABSTOP);
        add(L"button",L"从当前用户移除键盘",250,415,210,38,8,WS_TABSTOP);
        showState();return 0;
    }
    if(msg==WM_COMMAND){
        if(LOWORD(w)==2 && HIWORD(w)==CBN_SELCHANGE)showState();
        if(LOWORD(w)==5)save();
        if(LOWORD(w)==7 || LOWORD(w)==8){
            bool enable=LOWORD(w)==7;
            auto tip=enable?L"只为当前用户添加随译键盘。输入法可接收通过它键入的内容，确认启用？":L"从当前用户的输入列表移除随译，保留服务密钥和设置？";
            if(MessageBoxW(window,tip,L"随译",MB_YESNO|MB_ICONQUESTION)==IDYES){
                bool applied=setProfile(enable);
                SetWindowTextW(statusText,applied?L"请求已提交，请用 Win + 空格核对。":L"系统未确认，请检查简体中文键盘设置。");
            }
        }
        if(LOWORD(w)==6 && MessageBoxW(window,L"从此用户的凭据管理器删除所选密钥？",L"随译",MB_YESNO|MB_ICONQUESTION)==IDYES){
            if(CredDeleteW(selected()?google:deep,CRED_TYPE_GENERIC,0) || GetLastError()==ERROR_NOT_FOUND)showState();
            else SetWindowTextW(statusText,L"无法移除此凭据。");
        }
        return 0;
    }
    if(msg==WM_DESTROY){DeleteObject(normal);DeleteObject(title);PostQuitMessage(0);return 0;}
    return DefWindowProcW(window,msg,w,l);
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR params,int){
    if(std::wstring(params)==L"--translation")return work();
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    WNDCLASSW wc={};wc.lpfnWndProc=ui;wc.hInstance=instance;wc.lpszClassName=L"SuiYi.Community.Settings";
    wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=GetSysColorBrush(COLOR_BTNFACE);
    if(!RegisterClassW(&wc))return 2;
    DWORD style=WS_CAPTION|WS_MINIMIZEBOX|WS_SYSMENU;
    UINT dpi=GetDpiForSystem();
    RECT size={0,0,MulDiv(487,dpi,96),MulDiv(480,dpi,96)};
    AdjustWindowRectExForDpi(&size,style,FALSE,0,dpi);
    auto main=CreateWindowW(wc.lpszClassName,L"随译设置",style,CW_USEDEFAULT,CW_USEDEFAULT,size.right-size.left,size.bottom-size.top,nullptr,nullptr,instance,nullptr);
    if(!main)return 2;
    ShowWindow(main,SW_SHOW);
    MSG msg={};while(GetMessageW(&msg,nullptr,0,0)>0)if(!IsDialogMessageW(main,&msg)){TranslateMessage(&msg);DispatchMessageW(&msg);}
    return 0;
}
