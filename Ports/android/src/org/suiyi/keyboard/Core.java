package org.suiyi.keyboard;

import android.content.res.AssetFileDescriptor;
import android.content.res.AssetManager;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import org.json.*;

final class Core {
    static final int PICK=0,SPACE=1,ENTER=2,BACK=3,ESC=4,LANGUAGE=5,TRANSLATE=6,PREV=7,NEXT=8,
            REWRITE=9,SUBMIT=10,CLEAR=11,LITERAL=12,LETTER=13,MOVE=14,INSERT=15,CONFIRM=20,
            RESPONSE=21,FAIL=22,SHOW=23;
    static {System.loadLibrary("suiyi");}
    private static native long open(ByteBuffer table,ByteBuffer segments);
    private static native void destroy(long handle);
    private static native byte[] run(long handle,int op,int arg,byte[] value,long id,boolean helium);
    // Native lookups borrow these mappings. Their lifetime includes every call.
    private final ByteBuffer table,segments;
    private long handle;
    private static ByteBuffer map(AssetManager assets,String name) throws IOException {
        try(AssetFileDescriptor asset=assets.openFd(name);FileInputStream in=asset.createInputStream()){
            return in.getChannel().map(FileChannel.MapMode.READ_ONLY,asset.getStartOffset(),asset.getLength());
        }
    }
    Core(AssetManager assets) throws IOException {
        table=map(assets,"Pinyin.bin");segments=map(assets,"PhoneSegments.bin");
        handle=open(table,segments);
        if(handle==0)throw new IOException("Dictionary");
    }
    void close(){if(handle!=0)destroy(handle);handle=0;}
    JSONObject step(int op,int arg,String value,long id,boolean helium) {
        byte[] raw=run(handle,op,arg,value.getBytes(StandardCharsets.UTF_8),id,helium);
        if(raw==null)throw new IllegalStateException("Input engine");
        try{return new JSONObject(new String(raw,StandardCharsets.UTF_8));}
        catch(JSONException error){throw new IllegalStateException("Invalid input state");}
    }
}
