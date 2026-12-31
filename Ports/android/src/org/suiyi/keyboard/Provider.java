package org.suiyi.keyboard;

import java.io.*;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import javax.net.ssl.HttpsURLConnection;

final class Provider {
    private volatile HttpsURLConnection connection;
    private volatile boolean cancelled;
    void cancel(){
        cancelled=true;
        HttpsURLConnection active=connection;
        if(active!=null)active.disconnect();
    }
    String send(Vault vault, boolean helium, String body) throws Exception {
        String secret=vault.load(helium);
        if(cancelled)throw new InterruptedIOException();
        URL endpoint=new URL(helium?
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-helium:generateContent":
            "https://api.deepseek.com/chat/completions");
        HttpsURLConnection c=(HttpsURLConnection)endpoint.openConnection();
        connection=c;
        try{
            c.setConnectTimeout(6500);c.setReadTimeout(13000);
            c.setRequestMethod("POST");c.setUseCaches(false);c.setDoOutput(true);
            c.setInstanceFollowRedirects(false);
            c.setRequestProperty("Content-Type","application/json; charset=utf-8");
            if(helium)c.setRequestProperty("x-goog-api-key",secret);
            else c.setRequestProperty("Authorization","Bearer "+secret);
            byte[] encoded=body.getBytes(StandardCharsets.UTF_8);
            c.setFixedLengthStreamingMode(encoded.length);
            if(cancelled)throw new InterruptedIOException();
            try(OutputStream out=c.getOutputStream()){out.write(encoded);}
            int code=c.getResponseCode();
            if(code==401||code==403)throw new SecurityException();
            if(code!=200)throw new IOException();
            try(InputStream input=c.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()){
                byte[] buffer=new byte[4096];
                for(int n;(n=input.read(buffer))!=-1;){
                    if(cancelled||n+out.size()>131072)throw new IOException();
                    out.write(buffer,0,n);
                }
                return out.toString("UTF-8");
            }
        }finally{connection=null;c.disconnect();}
    }
}
