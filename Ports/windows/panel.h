#pragma once
#include "platform.h"
#include <algorithm>
#include <functional>
#include <windowsx.h>

namespace win {
using namespace sy;
using C=Command;
struct Panel {
    HWND hwnd=nullptr;
    HMODULE module=nullptr;
    std::wstring name;
    HFONT font=nullptr,captionFont=nullptr;
    COLORREF teal=RGB(0,106,93),ink=RGB(21,47,45),mist=RGB(222,245,236),paper=RGB(250,252,251);
    const Session* state=nullptr;
    unsigned page=0;
    int scale=96;
    struct Region{RECT box;C op;int index;};
    std::vector<Region> elements;
    std::function<void(C,int)> invoke;
    std::function<void()> poll;
    int px(int x)const{return MulDiv(x,scale,96);}
    static LRESULT CALLBACK window(HWND h,UINT msg,WPARAM w,LPARAM l){
        auto p=reinterpret_cast<Panel*>(GetWindowLongPtrW(h,GWLP_USERDATA));
        if(!p)return DefWindowProcW(h,msg,w,l);
        switch(msg){
        case WM_MOUSEACTIVATE:return MA_NOACTIVATE;
        case WM_ERASEBKGND:return TRUE;
        case WM_PAINT:{
            PAINTSTRUCT ps{};auto dc=BeginPaint(h,&ps);
            try{p->paint(dc);}catch(...){}
            EndPaint(h,&ps);return 0;
        }
        case WM_TIMER:if(w==1 && p->poll)p->poll();return 0;
        case WM_LBUTTONUP:{
            POINT pt={GET_X_LPARAM(l),GET_Y_LPARAM(l)};
            for(auto region:p->elements)if(PtInRect(&region.box,pt)){
                if(p->invoke)p->invoke(region.op,region.index);
                return 0;
            }
            return 0;
        }}
        return DefWindowProcW(h,msg,w,l);
    }
    bool create(HINSTANCE h){
        module=h;name=L"SuiYiPanel_"+std::to_wstring(reinterpret_cast<uintptr_t>(this));
        WNDCLASSW wc={};wc.lpfnWndProc=window;wc.hInstance=h;
        wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.lpszClassName=name.c_str();
        if(!RegisterClassW(&wc))return false;
        hwnd=CreateWindowExW(WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW|WS_EX_TOPMOST,name.c_str(),L"随译",
                             WS_POPUP|WS_BORDER,0,0,0,0,nullptr,nullptr,h,nullptr);
        if(hwnd)SetWindowLongPtrW(hwnd,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(this));
        return hwnd!=nullptr;
    }
    void hide(){
        if(hwnd){KillTimer(hwnd,1);ShowWindow(hwnd,SW_HIDE);}
        elements.clear();
    }
    void close(){
        if(hwnd){hide();SetWindowLongPtrW(hwnd,GWLP_USERDATA,0);DestroyWindow(hwnd);hwnd=nullptr;}
        if(module && !name.empty()){UnregisterClassW(name.c_str(),module);module=nullptr;}
        if(font){DeleteObject(font);font=nullptr;}if(captionFont){DeleteObject(captionFont);captionFont=nullptr;}
    }
    ~Panel(){close();}
    void show(const Session& s,unsigned at,RECT caret){
        if(!hwnd)return;
        state=&s;page=at;
        if(!s.composing() && !s.translate){hide();return;}
        int dpi=GetDpiForWindow(GetFocus());
        if(!dpi)dpi=96;
        if(!font || scale!=dpi){
            scale=dpi;
            if(font)DeleteObject(font);
            if(captionFont)DeleteObject(captionFont);
            font=CreateFontW(-px(16),0,0,0,500,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
            captionFont=CreateFontW(-px(13),0,0,0,500,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        }
        int height=s.translate?(s.hasPreview()?178:(s.composing()?148:132)):73;
        int width=px(446),h=px(height);
        MONITORINFO m={};m.cbSize=sizeof(m);
        GetMonitorInfoW(MonitorFromRect(&caret,MONITOR_DEFAULTTONEAREST),&m);
        auto& r=m.rcWork;
        int x=std::max<int>(r.left,std::min<int>(caret.left-6,r.right-width));
        int y=caret.bottom+px(5);
        if(y+h>r.bottom)y=std::max<int>(r.top,caret.top-h-px(6));
        elements.clear();
        SetWindowPos(hwnd,HWND_TOPMOST,x,y,width,h,SWP_NOACTIVATE|SWP_SHOWWINDOW);
        if(s.waiting)SetTimer(hwnd,1,65,nullptr);else KillTimer(hwnd,1);
        InvalidateRect(hwnd,nullptr,FALSE);UpdateWindow(hwnd);
    }
    void paint(HDC dc){
        if(!state)return;
        const auto& s=*state;
        elements.clear();
        RECT client;GetClientRect(hwnd,&client);SetBkMode(dc,TRANSPARENT);
        auto fill=[&](RECT rect,COLORREF c){
            auto b=CreateSolidBrush(c);FillRect(dc,&rect,b);DeleteObject(b);
        };
        fill(client,paper);
        auto draw=[&](std::wstring label,int x,int y,int w,int h,COLORREF fg,bool tiny=false,bool wrap=false){
            RECT box={px(x),px(y),px(x+w),px(y+h)};
            SetTextColor(dc,fg);
            auto old=SelectObject(dc,tiny?captionFont:font);
            DrawTextW(dc,label.c_str(),int(label.size()),&box,DT_NOPREFIX|DT_END_ELLIPSIS|
                      (wrap?DT_WORDBREAK|DT_EDITCONTROL:DT_VCENTER|DT_SINGLELINE));
            SelectObject(dc,old);
        };
        auto button=[&](const std::wstring& label,int x,int y,int w,C op,int idx=0,bool active=false){
            RECT b={px(x),px(y),px(x+w),px(y+26)};
            fill(b,active?teal:mist);
            draw(label,x+7,y,w-10,26,active?RGB(255,255,255):teal,true);
            elements.push_back({b,op,idx});
        };
        int y=6;
        if(s.translate){
            draw(L"翻译  ·  Shift + 空格",10,y,215,26,teal,true);
            button(s.latin?L"英":L"拼",345,y,37,C::Language);
            button(L"退出",389,y,46,C::Translate);
            y+=29;
            auto draft=wide(s.draft);
            if(!s.composing())draft.insert(wide(s.draft.substr(0,s.draftCaret())).size(),L"│");
            if(draft.size()>74)draft=L"…"+draft.substr(draft.size()-73);
            draw(draft,10,y,425,45,ink,false,true);y+=50;
        }
        if(s.composing()){
            auto raw=s.raw;raw.insert(s.spellingCaret,"│");
            draw(wide(raw),10,y,372,25,teal);
            int left=8;
            for(unsigned i=0;i<5 && page*5+i<s.choices.size();i++){
                const auto& candidate=s.choices[page*5+i];
                auto label=std::to_wstring(i+1)+L" "+(candidate.repair?L"↺":L"")+wide(candidate.text);
                int width=std::min<int>(i?82:115,std::max<int>(45,int(label.size())*14+10));
                width=std::min(width,433-left-int(4-i)*47);
                button(label,left,y+27,width,C::Select,int(page*5+i),i==0);left+=width+4;
            }
            if(s.choices.size()>5)draw(L"− / + 翻页",354,y,84,24,teal,true);
        }else if(s.translate){
            if(s.hasPreview()){
                fill({px(8),px(78),px(436),px(139)},mist);
                draw(wide(s.preview()),14,80,413,56,ink,false,true);
                button(L"换个说法",9,143,77,C::Rewrite);
                button(L"‹",91,143,25,C::Previous);
                draw(std::to_wstring(s.version+1)+L"/"+std::to_wstring(s.versions.size()),120,143,37,25,teal,true);
                button(L"›",157,143,25,C::Next);
                button(L"填入译文",351,143,84,C::Insert,0,true);
                if(s.waiting||!s.notice.empty())draw(s.waiting?L"正在改写…":wide(s.notice),189,143,154,26,ink,true);
            }else{
                draw(s.waiting?L"正在翻译…":s.notice.empty()?L"按空格翻译整句 · Esc 取消":wide(s.notice),10,90,338,29,ink,true);
                button(L"翻译整句",348,91,86,C::Submit,0,true);
            }
        }
    }
};
}
