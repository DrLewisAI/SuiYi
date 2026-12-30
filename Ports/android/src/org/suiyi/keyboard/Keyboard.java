package org.suiyi.keyboard;

import android.content.Intent;
import android.graphics.*;
import android.graphics.drawable.*;
import android.inputmethodservice.InputMethodService;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;
import static org.suiyi.keyboard.Core.*;

public final class Keyboard extends InputMethodService {
    private static final int TEAL=0xff006e61, LIGHT=0xffdcf3eb, INK=0xff142d2a, BASE=0xffe4eae9;
    private final Handler main=new Handler(Looper.getMainLooper());
    private final ExecutorService tasks=Executors.newSingleThreadExecutor();
    private Core engine;
    private Vault vault;
    private Provider pending;
    private JSONObject state=new JSONObject();
    private long focus;
    private boolean restricted, symbols, shifted, writing;
    private LinearLayout panel, strip, letters, actions, bar;
    private HorizontalScrollView scroll;
    private TextView draft, preview, spaceKey, deleting;
    private long activeRequest;
    private boolean deletingSpelling;
    private int selectionStart=-1,selectionEnd=-1;
    private boolean latin(){return state.optBoolean("latin");}
    private boolean translating(){return state.optBoolean("translate");}
    private boolean spelling(){return !state.optString("raw").isEmpty();}
    private boolean ready(){return state.optInt("count")>0;}
    private boolean waiting(){return state.optBoolean("waiting");}
    private int px(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private int keyHeight(){return getResources().getConfiguration().orientation==2?39:53;}
    private static boolean privateField(EditorInfo info){
        if(info==null)return true;
        int type=info.inputType&InputType.TYPE_MASK_CLASS;
        int v=info.inputType&InputType.TYPE_MASK_VARIATION;
        return type!=InputType.TYPE_CLASS_TEXT || v==InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            v==InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD || v==InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            (info.imeOptions&EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING)!=0;
    }
    @Override public void onCreate(){
        super.onCreate();vault=new Vault(this);
        try{engine=new Core(getAssets());}catch(Exception|LinkageError e){engine=null;}
    }
    @Override public boolean onEvaluateFullscreenMode(){return false;}
    @Override public void onStartInput(EditorInfo attribute,boolean restarting){
        super.onStartInput(attribute,restarting);
        restricted=privateField(attribute);
        selectionStart=attribute==null?-1:attribute.initialSelStart;
        selectionEnd=attribute==null?-1:attribute.initialSelEnd;
        reset();
    }
    private void cancel(){
        final Provider p=pending;pending=null;
        if(p!=null)p.cancel();
    }
    private void reset(){
        focus++;cancel();stopDelete();shifted=false;
        EditorInfo info=getCurrentInputEditorInfo();
        symbols=info!=null && (info.inputType&InputType.TYPE_MASK_CLASS)!=InputType.TYPE_CLASS_TEXT;
        if(engine!=null){
            state=engine.step(CLEAR,0,"",0,false);
            if(restricted)state=engine.step(LANGUAGE,0,"",0,false);
            if(letters!=null){makeKeys();render();}
        }
    }
    @Override public void onFinishInput(){reset();super.onFinishInput();}
    @Override public void onFinishInputView(boolean finishingInput){reset();super.onFinishInputView(finishingInput);}
    @Override public void onDestroy(){
        focus++;cancel();stopDelete();tasks.shutdownNow();if(engine!=null)engine.close();engine=null;super.onDestroy();
    }
    @Override public void onUpdateSelection(int os,int oe,int ns,int ne,int a,int b){
        super.onUpdateSelection(os,oe,ns,ne,a,b);
        if(!writing && (ns!=selectionStart||ne!=selectionEnd) && (translating() || spelling()))reset();
        selectionStart=ns;selectionEnd=ne;
    }
    private LinearLayout row(LinearLayout parent,int height){
        LinearLayout r=new LinearLayout(this);r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        parent.addView(r,new LinearLayout.LayoutParams(-1,px(height)));
        return r;
    }
    private TextView label(String text,int size,int color){
        TextView v=new TextView(this);v.setText(text);v.setTextColor(color);v.setTextSize(size);
        v.setGravity(Gravity.CENTER);v.setIncludeFontPadding(false);v.setSingleLine(true);
        return v;
    }
    private Drawable cap(int color,int margin){
        GradientDrawable bg=new GradientDrawable();bg.setCornerRadius(px(7));bg.setColor(color);
        return new InsetDrawable(bg,px(margin),px(3),px(margin),px(3));
    }
    // Each touch target spans the entire cell, including the visible inter-key gaps.
    private TextView key(LinearLayout parent,String title,float weight,int size,int bg,Runnable op){
        TextView t=label(title,size,bg==TEAL?Color.WHITE:INK);
        t.setContentDescription(title);t.setFocusable(false);
        t.setBackground(new RippleDrawable(android.content.res.ColorStateList.valueOf(0x33007766),cap(bg,2),cap(Color.WHITE,2)));
        t.setOnClickListener(v->op.run());
        t.setPadding(px(1),0,px(1),0);
        parent.addView(t,new LinearLayout.LayoutParams(0,-1,weight));
        return t;
    }
    private TextView field(int color,int size){
        TextView t=label("",size,INK);t.setSingleLine(false);t.setMaxLines(3);
        t.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        t.setMovementMethod(android.text.method.ScrollingMovementMethod.getInstance());
        t.setBackground(cap(color,2));t.setPadding(px(11),px(7),px(11),px(7));t.setMinHeight(px(40));
        panel.addView(t,new LinearLayout.LayoutParams(-1,-2));
        return t;
    }
    @Override public View onCreateInputView(){
        panel=new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);panel.setBackgroundColor(BASE);panel.setPadding(px(3),px(1),px(3),px(5));
        panel.setLayoutParams(new ViewGroup.LayoutParams(-1,-2));
        // On Android 15 the keyboard can extend underneath the gesture or
        // three-button navigation bar. Protect the complete hit rectangles.
        if(Build.VERSION.SDK_INT>=30){
            panel.setOnApplyWindowInsetsListener((view,window)->{
                WindowInsets top=view.getRootWindowInsets();
                android.graphics.Insets nav=(top==null?window:top).getInsets(WindowInsets.Type.navigationBars());
                view.setPadding(px(3)+nav.left,px(1),px(3)+nav.right,px(5)+nav.bottom);
                return window;
            });
            panel.post(()->panel.requestApplyInsets());
        }
        if(engine==null){
            TextView retry=label("词库未能载入，点此切换输入法",16,TEAL);
            retry.setOnClickListener(v->picker());panel.addView(retry,-1,px(90));return panel;
        }
        bar=row(panel,42);
        draft=field(Color.WHITE,16);
        scroll=new HorizontalScrollView(this);scroll.setHorizontalScrollBarEnabled(false);
        strip=new LinearLayout(this);strip.setOrientation(LinearLayout.HORIZONTAL);
        scroll.addView(strip,-2,-1);panel.addView(scroll,-1,px(44));
        preview=field(LIGHT,15);
        actions=row(panel,42);
        letters=new LinearLayout(this);letters.setOrientation(LinearLayout.VERTICAL);panel.addView(letters,-1,-2);
        makeKeys();render();return panel;
    }
    private void picker(){((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).showInputMethodPicker();}
    private void settings(){startActivity(new Intent(this,Setup.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));}
    private void action(int op){keyAction(op,0,"");}
    private void keyAction(int op,int arg,String value){
        if(engine==null || (restricted&&(op==TRANSLATE||op==SUBMIT||op==REWRITE)))return;
        boolean wasLatin=latin(), wasTranslating=translating();
        boolean helium=vault.helium();
        state=engine.step(op,arg,value,0,helium);
        if(!waiting())cancel();
        String result=state.optString("output");
        InputConnection input=getCurrentInputConnection();
        if(!result.isEmpty()){
            boolean ok=false;
            writing=true;
            try{
                if(input!=null && (!wasTranslating || (selectionStart>=0&&selectionStart==selectionEnd))){
                    int origin=Math.min(selectionStart,selectionEnd);
                    ok=input.commitText(result,1);
                    if(ok && origin>=0)selectionStart=selectionEnd=origin+result.length();
                }
            }finally{writing=false;}
            if(wasTranslating)state=engine.step(CONFIRM,ok?1:0,"",0,helium);
        }else if(!state.optBoolean("handled") && input!=null){
            if(op==BACK){
                if(selectionStart>=0 && selectionEnd>selectionStart)input.commitText("",1);
                else if(!input.deleteSurroundingTextInCodePoints(1,0))sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
            }else if(op==SPACE)input.commitText(" ",1);
            else if(op==ENTER)sendDefaultEditorActionOrNewLine(input);
        }
        if(state.optLong("id")!=0)request(state.optLong("id"),state.optString("body"),helium);
        if(wasLatin!=latin()||wasTranslating!=translating()||op==LANGUAGE){
            shifted=false;makeKeys();
        }
        render();
    }
    private void sendDefaultEditorActionOrNewLine(InputConnection input){
        if(!sendDefaultEditorAction(true))input.commitText("\n",1);
    }
    private void request(long id,String body,boolean helium){
        if(!vault.has(helium)){
            state=engine.step(FAIL,0,"点「设置」配置你自己的翻译密钥",id,helium);return;
        }
        final Provider job=new Provider();pending=job;activeRequest=id;
        long ticket=focus;
        tasks.execute(()->{
            try{
                String response=job.send(vault,helium,body);
                main.post(()->finish(job,ticket,id,helium,RESPONSE,response));
            }catch(SecurityException e){main.post(()->finish(job,ticket,id,helium,FAIL,"密钥无效或没有模型权限"));}
            catch(Exception e){main.post(()->finish(job,ticket,id,helium,FAIL,"翻译失败，请检查密钥或网络后重试"));}
        });
        main.postDelayed(()->{
            if(pending==job){
                finish(job,ticket,id,helium,FAIL,"请求超时，请重试");job.cancel();
            }
        },22000);
    }
    private void finish(Provider sender,long ticket,long id,boolean helium,int op,String value){
        if(engine==null || pending!=sender || ticket!=focus || restricted)return;
        pending=null;state=engine.step(op,0,value,id,helium);render();
    }
    private void render(){
        if(engine==null || bar==null)return;
        bar.removeAllViews();strip.removeAllViews();actions.removeAllViews();
        String msg=state.optString("message");
        if(!restricted){
            key(bar,translating()?"返回中文":"翻译",1.55f,14,translating()?LIGHT:TEAL,()->action(TRANSLATE));
            if(spelling()||translating()){
                key(bar,"‹",0.8f,22,Color.WHITE,()->keyAction(MOVE,-1,""));
                key(bar,"›",0.8f,22,Color.WHITE,()->keyAction(MOVE,1,""));
            }
        }
        TextView info=label(restricted?"仅本地输入":spelling()?state.optString("spelling"):
            translating()?(vault.helium()?"Helium":"DeepSeek Flash"):"随译  ·  全拼",14,TEAL);
        info.setEllipsize(TextUtils.TruncateAt.START);
        bar.addView(info,new LinearLayout.LayoutParams(0,-1,3.5f));
        if(!restricted && (translating()||spelling()))key(bar,"取消",1.2f,14,Color.WHITE,()->action(ESC));
        else key(bar,"设置",1.2f,14,Color.WHITE,this::settings);
        if(translating())draft.setText(state.optString("draft"));
        draft.setVisibility(translating()?View.VISIBLE:View.GONE);
        JSONArray opts=state.optJSONArray("options");
        if(spelling() && opts!=null)for(int i=0;i<opts.length();i++){
            final int index=i;
            TextView t=label(opts.optString(i),18,i==0?TEAL:INK);
            t.setBackground(cap(i==0?LIGHT:Color.WHITE,2));t.setPadding(px(13),0,px(13),0);t.setMinWidth(px(47));
            t.setOnClickListener(v->keyAction(PICK,index,""));strip.addView(t,-2,-1);
        }
        scroll.setVisibility(spelling()?View.VISIBLE:View.GONE);
        if(spelling())scroll.scrollTo(0,0);
        preview.setVisibility(translating()&&!spelling()?View.VISIBLE:View.GONE);
        actions.setVisibility(translating()&&!spelling()?View.VISIBLE:View.GONE);
        if(spaceKey!=null){
            String caption=spelling()?"选词":translating()&&!latin()?(ready()?"填入":"翻译"):"空格";
            spaceKey.setText(caption);spaceKey.setContentDescription(caption);
        }
        if(!translating())return;
        preview.setText(waiting()?"正在翻译…":!msg.isEmpty()?msg:ready()?state.optString("text"):"输入中文，选好词后点「翻译整句」");
        preview.setTextColor(!msg.isEmpty()?0xff9c4219:ready()?INK:TEAL);
        if(!msg.isEmpty() && ready())preview.append("\n"+state.optString("text"));
        if(waiting())key(actions,"取消本次翻译",1,14,Color.WHITE,()->{cancel();state=engine.step(FAIL,0,"已取消",activeRequest,false);render();});
        else if(ready()){
            key(actions,"换个说法",1.6f,14,Color.WHITE,()->action(REWRITE));
            key(actions,"‹",0.75f,21,Color.WHITE,()->action(PREV));
            key(actions,(state.optInt("index")+1)+"/"+state.optInt("count"),0.75f,13,BASE,()->{});
            key(actions,"›",0.75f,21,Color.WHITE,()->action(NEXT));
            key(actions,"填入译文",1.65f,14,TEAL,()->action(INSERT));
        }else{
            key(actions,"设置",1,14,Color.WHITE,this::settings);
            key(actions,"翻译整句",3,15,TEAL,()->action(SUBMIT));
        }
    }
    private final Runnable repeat=new Runnable(){@Override public void run(){
        if(deleting==null || !deleting.isPressed() || !deleting.isAttachedToWindow()
            || (deletingSpelling&&!spelling())){stopDelete();return;}
        action(BACK);main.postDelayed(this,86);
    }};
    private void stopDelete(){main.removeCallbacks(repeat);deleting=null;}
    private void makeKeys(){
        if(engine==null || letters==null)return;
        stopDelete();letters.removeAllViews();
        String[] layout=symbols?new String[]{"1234567890","@#$%&-+()","!?/:;_."}:
                                new String[]{"qwertyuiop","asdfghjkl","zxcvbnm"};
        for(int j=0;j<3;j++){
            LinearLayout r=row(letters,keyHeight());
            if(j==1)r.setPadding(px(16),0,px(16),0);
            if(j==2)key(r,symbols?"ABC":"⇧",1.5f,20,shifted?TEAL:0xffc8d8d5,
                ()->{if(symbols)symbols=false;else shifted=!shifted;makeKeys();});
            for(char c:layout[j].toCharArray()){
                final String literal=shifted?String.valueOf(Character.toUpperCase(c)):String.valueOf(c);
                final boolean special=symbols||shifted;
                key(r,literal,1,21,Color.WHITE,()->{
                    keyAction(special?LITERAL:LETTER,0,literal);
                    if(shifted){shifted=false;makeKeys();}
                });
            }
            if(j==2){
                TextView del=key(r,"⌫",1.5f,20,0xffc8d8d5,()->action(BACK));
                del.setContentDescription("删除");
                del.setOnLongClickListener(v->{
                    deleting=del;deletingSpelling=spelling();action(BACK);main.postDelayed(repeat,86);return true;
                });
                del.setOnTouchListener((v,e)->{
                    if(e.getActionMasked()==MotionEvent.ACTION_UP||e.getActionMasked()==MotionEvent.ACTION_CANCEL) stopDelete();
                    return false;
                });
            }
        }
        LinearLayout bottom=row(letters,keyHeight());
        key(bottom,symbols?"ABC":"123",1.35f,16,0xffc8d8d5,()->{symbols=!symbols;shifted=false;makeKeys();});
        key(bottom,"🌐",1,17,0xffc8d8d5,this::picker).setContentDescription("切换输入法");
        if(!restricted)key(bottom,latin()?"英":"中",1,17,LIGHT,()->action(LANGUAGE));
        String comma=latin()||symbols?",":"，", period=latin()||symbols?".":"。";
        key(bottom,comma,0.8f,19,Color.WHITE,()->keyAction(LITERAL,0,comma));
        spaceKey=key(bottom,spelling()?"选词":translating()&&!latin()?(ready()?"填入":"翻译"):"空格",3.1f,16,Color.WHITE,()->action(SPACE));
        key(bottom,period,0.8f,19,Color.WHITE,()->keyAction(LITERAL,0,period));
        key(bottom,translating()?"确认":"换行",1.5f,15,TEAL,()->action(ENTER));
    }
}
