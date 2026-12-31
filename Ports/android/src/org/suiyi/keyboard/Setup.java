package org.suiyi.keyboard;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.os.*;
import android.provider.Settings;
import android.text.*;
import android.view.*;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;

public final class Setup extends Activity {
    private LinearLayout content;
    private Vault vault;
    private EditText secret;
    private TextView status;
    private RadioGroup providers;
    private static final int JADE=0xff006e60, INK=0xff132f2d, MUTED=0xff4d6865;
    private int dp(int n){return Math.round(getResources().getDisplayMetrics().density*n);}
    private TextView label(String value,int size,int color,boolean strong){
        TextView t=new TextView(this);
        t.setText(value);t.setTextSize(size);t.setTextColor(color);
        if(strong)t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0,dp(size>17?18:6),0,dp(6));t.setLineSpacing(dp(3),1);
        content.addView(t);return t;
    }
    private void action(String name,boolean primary,View.OnClickListener callback){
        Button b=new Button(this);b.setText(name);b.setAllCaps(false);b.setTextSize(15);
        b.setTextColor(primary?Color.WHITE:JADE);
        b.setBackgroundTintList(android.content.res.ColorStateList.valueOf(primary?JADE:0xffdff3ed));
        b.setOnClickListener(callback);
        content.addView(b,new LinearLayout.LayoutParams(-1,dp(55)));
    }
    private boolean google(){return providers.getCheckedRadioButtonId()==2;}
    private void update(){
        secret.setText("");secret.setHint(vault.has(google())?"已保存，留空可直接切换":"输入自己的 API 密钥");
        status.setText(vault.has(vault.helium())?"当前使用 "+(vault.helium()?"Google Helium":"DeepSeek Flash"):"尚未配置。离线全拼可以直接使用。");
    }
    @Override protected void onCreate(Bundle b){
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        vault=new Vault(this);
        ScrollView root=new ScrollView(this);root.setFillViewport(true);
        root.setBackgroundColor(0xfff6faf9);
        content=new LinearLayout(this);content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(23),dp(20),dp(23),dp(40));root.addView(content);
        root.setOnApplyWindowInsetsListener((v,in)->{v.setPadding(0,in.getSystemWindowInsetTop(),0,in.getSystemWindowInsetBottom());return in;});
        setContentView(root);
        label("随译  /  SuiYi",26,INK,true);
        label("中文全拼  ·  中译英  ·  Android 开发预览",14,MUTED,false);
        label("1   开启系统键盘",19,INK,true);
        label("输入法能接收通过它键入的内容。请先核对来源，只启用你信任的键盘。",14,MUTED,false);
        action("打开键盘设置",true,v->startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)));
        action("选择随译社区版",false,v->((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).showInputMethodPicker());
        label("2   试打一句",19,INK,true);
        EditText test=new EditText(this);test.setHint("输入 nihao，空格选出「你好」");
        test.setTextSize(17);test.setMinLines(2);test.setGravity(Gravity.TOP);
        test.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        test.setSaveEnabled(false);test.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        content.addView(test);
        label("3   联网翻译（可选）",19,INK,true);
        label("点击翻译后在键盘内编辑草稿。点击「翻译整句」才发送给所选模型。改写还会提交本句最近的译法，可能收费。确认填入不会替你发送消息。",14,MUTED,false);
        providers=new RadioGroup(this);providers.setOrientation(LinearLayout.HORIZONTAL);
        for(int i=1;i<=2;i++){
            RadioButton r=new RadioButton(this);r.setId(i);
            r.setText(i==1?"DeepSeek Flash":"Google Helium");r.setTextSize(14);r.setTextColor(INK);
            providers.addView(r,new LinearLayout.LayoutParams(0,dp(50),1));
        }
        providers.check(vault.helium()?2:1);content.addView(providers);
        secret=new EditText(this);secret.setSingleLine(true);secret.setSaveEnabled(false);
        secret.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        secret.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        content.addView(secret);
        status=label("",14,JADE,false);
        providers.setOnCheckedChangeListener((group,id)->update());
        action("保存并使用",true,v->{
            try{vault.save(google(),secret.getText().toString().trim());update();}
            catch(IllegalArgumentException ex){status.setText("请检查密钥和服务商是否匹配。");}
            catch(Exception ex){status.setText("无法安全保存，请检查设备锁定状态。");}
        });
        action("移除所选服务的密钥",false,v->new AlertDialog.Builder(this).setMessage("仅移除本机已保存的这把密钥？")
            .setNegativeButton("取消",null).setPositiveButton("移除",(d,i)->{vault.remove(google());update();}).show());
        update();
        label("密钥由 Android Keystore 保护。不会自动读取剪贴板，不包含共享账号或 API 额度。",13,MUTED,false);
        label("本地词表及纠错索引衍生自万象拼音数据（CC BY 4.0）。开发版不包含 Apple 翻译或订阅客户端。",13,MUTED,false);
        action("查看许可与数据来源",false,v->{
            try(java.io.InputStream in=getAssets().open("NOTICE.txt");java.util.Scanner scan=new java.util.Scanner(in,"UTF-8")){
                String notice=scan.useDelimiter("\\A").next();
                new AlertDialog.Builder(this).setTitle("开源许可与数据来源").setMessage(notice).setPositiveButton("完成",null).show();
            }catch(Exception ex){status.setText("请查看开源仓库的 THIRD_PARTY.md。");}
        });
    }
    @Override protected void onStop(){super.onStop();if(secret!=null)secret.setText("");}
}
