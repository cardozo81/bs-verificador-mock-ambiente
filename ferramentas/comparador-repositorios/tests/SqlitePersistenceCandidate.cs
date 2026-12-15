// Engineering experiment only: Windows system SQLite, not a product dependency.
// Fresh synthetic database, fixed statements, no source paths or runtime imports.
// ASCII fixture search is comparable; full Unicode ordinal semantics not certified.
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
namespace CentralBC.Benchmark {
    public sealed class SqliteRow {
        public int Id {get;internal set;}
        public string Path {get;internal set;}
    }
    public sealed class SqlitePersistenceCandidate : IDisposable {
        const string Lib="winsqlite3.dll";
        static readonly IntPtr Transient=new IntPtr(-1);
        static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern IntPtr sqlite3_libversion();
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] name,out IntPtr db,int flags,IntPtr vfs);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_prepare_v2(IntPtr db,byte[] sql,int length,out IntPtr statement,IntPtr tail);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_finalize(IntPtr statement);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_step(IntPtr statement);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_reset(IntPtr statement);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_bind_int(IntPtr statement,int index,int value);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_bind_text(IntPtr statement,int index,byte[] value,int length,IntPtr destructor);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_bind_blob(IntPtr statement,int index,byte[] value,int length,IntPtr destructor);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_column_int(IntPtr statement,int column);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern IntPtr sqlite3_column_blob(IntPtr statement,int column);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_column_bytes(IntPtr statement,int column);
        [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern IntPtr sqlite3_column_text(IntPtr statement,int column);
        IntPtr db,insert;
        bool sealedStore,disposed;
        int count;
        long payloadBytes;
        readonly int maxRecords;
        readonly long maxBytes;
        public static string Version {get{return Marshal.PtrToStringAnsi(sqlite3_libversion());}}
        public long PayloadBytes {get{return payloadBytes;}}
        static byte[] Z(string value){return Utf8.GetBytes(value+"\0");}
        static void Ok(int rc){if(rc!=0)throw new IOException("SQLite error "+rc);}
        static void Done(IntPtr s){int rc=sqlite3_step(s);if(rc!=101)throw new IOException("SQLite expected DONE: "+rc);}
        IntPtr Prepare(string sql){
            IntPtr s;int rc=sqlite3_prepare_v2(db,Z(sql),-1,out s,IntPtr.Zero);
            if(rc!=0){if(s!=IntPtr.Zero)sqlite3_finalize(s);Ok(rc);}
            return s;
        }
        void Exec(string sql){
            IntPtr s=Prepare(sql);
            try{int rc;while((rc=sqlite3_step(s))==100){}if(rc!=101)throw new IOException("SQLite statement failed: "+rc);}
            finally{sqlite3_finalize(s);}
        }
        static void Text(IntPtr s,int index,string value){
            byte[] b=Z(value);Ok(sqlite3_bind_text(s,index,b,b.Length-1,Transient));
        }
        static void Blob(IntPtr s,int index,byte[] value){Ok(sqlite3_bind_blob(s,index,value,value.Length,Transient));}
        static byte[] Column(IntPtr s,int index,bool text){
            IntPtr p=text?sqlite3_column_text(s,index):sqlite3_column_blob(s,index);
            int n=sqlite3_column_bytes(s,index);
            byte[] value=new byte[n];if(n>0)Marshal.Copy(p,value,0,n);return value;
        }
        static byte[] Hash(byte[] b){using(var sha=SHA256.Create())return sha.ComputeHash(b);}
        public SqlitePersistenceCandidate(string path,long maxBytes,int maxRecords){
            this.maxBytes=maxBytes;this.maxRecords=maxRecords;
            // Caller owns a new isolated fixture directory. No existing database.
            if(File.Exists(path))throw new IOException("Fresh fixture database required.");
            try{
                Ok(sqlite3_open_v2(Z(path),out db,6,IntPtr.Zero));
                Exec("PRAGMA journal_mode=DELETE");Exec("PRAGMA synchronous=FULL");
                Exec("PRAGMA temp_store=MEMORY");
                Exec("CREATE TABLE evidence(id INTEGER PRIMARY KEY,path TEXT NOT NULL,category TEXT NOT NULL,payload BLOB NOT NULL,hash BLOB NOT NULL)");
                Exec("CREATE INDEX ix_category ON evidence(category,id)");
                Exec("BEGIN IMMEDIATE");
                insert=Prepare("INSERT INTO evidence(id,path,category,payload,hash) VALUES(?,?,?,?,?)");
            }catch{Dispose();throw;}
        }
        public void Append(string path,string category,string json){
            if(disposed||sealedStore)throw new InvalidOperationException();
            byte[] bytes=Utf8.GetBytes(json);
            if(count>=maxRecords||bytes.Length>maxBytes-payloadBytes)throw new IOException("Fixture limit exceeded.");
            Ok(sqlite3_bind_int(insert,1,count+1));Text(insert,2,path);Text(insert,3,category);
            Blob(insert,4,bytes);Blob(insert,5,Hash(bytes));Done(insert);Ok(sqlite3_reset(insert));
            count++;payloadBytes+=bytes.Length;
        }
        public void Seal(int expected){
            if(disposed||sealedStore||count!=expected)throw new InvalidOperationException();
            IntPtr s=insert;insert=IntPtr.Zero;Ok(sqlite3_finalize(s));Exec("COMMIT");sealedStore=true;
        }
        public SqliteRow[] Page(string category,string query,int offset,int limit){
            if(disposed||!sealedStore||offset<0||limit<1||limit>500)throw new InvalidOperationException();
            IntPtr s=Prepare("SELECT id,path FROM evidence WHERE category=? AND instr(lower(path),lower(?))>0 ORDER BY id LIMIT ? OFFSET ?");
            var rows=new List<SqliteRow>();
            try{
                Text(s,1,category);Text(s,2,query);Ok(sqlite3_bind_int(s,3,limit));Ok(sqlite3_bind_int(s,4,offset));
                int rc;while((rc=sqlite3_step(s))==100)rows.Add(new SqliteRow{Id=sqlite3_column_int(s,0),Path=Utf8.GetString(Column(s,1,true))});
                if(rc!=101)throw new IOException("SQLite page error "+rc);
                return rows.ToArray();
            }finally{sqlite3_finalize(s);}
        }
        public string Read(int id){
            if(disposed||!sealedStore)throw new InvalidOperationException();
            IntPtr s=Prepare("SELECT payload,hash FROM evidence WHERE id=?");
            try{
                Ok(sqlite3_bind_int(s,1,id));if(sqlite3_step(s)!=100)throw new IOException("Missing record.");
                byte[] payload=Column(s,0,false),expected=Column(s,1,false),actual=Hash(payload);
                if(expected.Length!=actual.Length)throw new IOException("Hash length mismatch.");
                int diff=0;for(int i=0;i<actual.Length;i++)diff|=expected[i]^actual[i];
                if(diff!=0)throw new IOException("Hash mismatch.");
                return Utf8.GetString(payload);
            }finally{sqlite3_finalize(s);}
        }
        public void Dispose(){
            if(disposed)return;disposed=true;
            if(insert!=IntPtr.Zero){sqlite3_finalize(insert);insert=IntPtr.Zero;}
            if(db!=IntPtr.Zero){IntPtr d=db;db=IntPtr.Zero;Ok(sqlite3_close(d));}
        }
    }
}
