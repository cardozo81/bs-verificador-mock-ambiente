// No JSON library reference. Host serializer writes through a bounded TextWriter.
using System;
using System.IO;
using System.Collections;
using System.Collections.Specialized;
using System.Collections.Generic;
using System.Text;
using System.Globalization;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class BoundedJsonTextWriter : TextWriter {
        private readonly StringBuilder text=new StringBuilder();
        private readonly int maximum;
        private readonly CancellationToken token;
        public bool LimitExceeded {get;private set;}
        public BoundedJsonTextWriter(int maximum,CancellationToken token) : base(CultureInfo.InvariantCulture){
            if(maximum<0||maximum>16777216)throw new ArgumentOutOfRangeException("maximum");
            this.maximum=maximum;this.token=token;
        }
        public override Encoding Encoding {get{return System.Text.Encoding.UTF8;}}
        private void Reserve(int count){
            token.ThrowIfCancellationRequested();
            if(count>maximum-text.Length){LimitExceeded=true;throw new InvalidOperationException("Native JSON fragment character budget exceeded.");}
        }
        public override void Write(char value){Reserve(1);text.Append(value);}
        public override void Write(string value){if(value!=null){Reserve(value.Length);text.Append(value);}}
        public override void Write(char[] buffer,int index,int count){
            if(buffer==null||index<0||count<0||index>buffer.Length-count)throw new ArgumentException("Invalid character range.");
            Reserve(count);text.Append(buffer,index,count);
        }
        public void WriteSlice(string value,int start,int count){
            Reserve(count);text.Append(value,start,count);
        }
        public override string ToString(){token.ThrowIfCancellationRequested();return text.ToString();}
    }

    // Host-qualified literal wire for the comparator's explicit ordered history
    // maps and native diff rows only. No reflection or third-party dependency.
    // Unknown values (including surrogate code units) use the reference path.
    public sealed class LiteralJsonWire {
        private readonly Dictionary<char,string> escapes;
        private LiteralJsonWire(Dictionary<char,string> escapes){this.escapes=escapes;}
        public static string Probe(){
            var b=new StringBuilder(63488);
            for(int i=0;i<=65535;i++)if(i<0xd800||i>0xdfff)b.Append((char)i);
            return b.ToString();
        }
        public static LiteralJsonWire Qualify(string reference){
            string probe=Probe();
            if(String.IsNullOrEmpty(reference)||reference.Length<2||reference[0]!='"'||reference[reference.Length-1]!='"')return null;
            var table=new Dictionary<char,string>();
            int p=1;
            foreach(char expected in probe){
                if(p>=reference.Length-1)return null;
                int start=p;char actual=reference[p++];
                if(actual=='\\'){
                    if(p>=reference.Length-1)return null;
                    char e=reference[p++];
                    switch(e){
                        case '"':actual='"';break;
                        case '\\':actual='\\';break;
                        case '/':actual='/';break;
                        case 'b':actual='\b';break;
                        case 'f':actual='\f';break;
                        case 'n':actual='\n';break;
                        case 'r':actual='\r';break;
                        case 't':actual='\t';break;
                        case 'u':
                            int code;
                            if(p+4>reference.Length-1||!Int32.TryParse(reference.Substring(p,4),NumberStyles.AllowHexSpecifier,CultureInfo.InvariantCulture,out code))return null;
                            actual=(char)code;p+=4;break;
                        default:return null;
                    }
                    table[expected]=reference.Substring(start,p-start);
                }else if(actual<32||actual=='"')return null;
                if(actual!=expected)return null;
            }
            return p==reference.Length-1?new LiteralJsonWire(table):null;
        }
        private static void Slice(TextWriter w,string value,int start,int count){
            var bounded=w as BoundedJsonTextWriter;
            if(bounded!=null){bounded.WriteSlice(value,start,count);return;}
            while(count>0){int n=Math.Min(8192,count);w.Write(value.Substring(start,n));start+=n;count-=n;}
        }
        private static bool CanStreamString(string value,bool supplementary){
            if(value==null)return true;
            for(int i=0;i<value.Length;i++){
                char c=value[i];
                if(!Char.IsSurrogate(c))continue;
                if(!supplementary||!Char.IsHighSurrogate(c)||i+1>=value.Length||!Char.IsLowSurrogate(value[i+1]))return false;
                i++;
            }
            return true;
        }
        public bool TryWriteStreamingString(TextWriter w,string value,bool supplementary,CancellationToken token){
            if(w==null||value==null)throw new ArgumentNullException();
            token.ThrowIfCancellationRequested();
            if(!CanStreamString(value,supplementary))return false;
            StringValue(w,value,token,supplementary);return true;
        }
        private void StringValue(TextWriter w,string value,CancellationToken token,bool supplementary=false){
            w.Write('"');int start=0;
            for(int i=0;i<value.Length;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                char c=value[i];
                if(Char.IsSurrogate(c)&&!supplementary)throw new NotSupportedException("Supplementary literal uses reference wire.");
                string escape;
                if(!escapes.TryGetValue(c,out escape))continue;
                if(i>start)Slice(w,value,start,i-start);
                w.Write(escape);start=i+1;
            }
            if(start<value.Length)Slice(w,value,start,value.Length-start);
            w.Write('"');
        }
        private void Field(BoundedJsonTextWriter w,string name,object value,bool first,int depth,CancellationToken token){
            if(!first)w.Write(',');
            StringValue(w,name,token);w.Write(':');Value(w,value,depth+1,token);
        }
        private void Value(BoundedJsonTextWriter w,object value,int depth,CancellationToken token){
            if(depth>16)throw new NotSupportedException("Literal wire depth.");
            if(value==null){w.Write("null");return;}
            var str=value as string;if(str!=null){StringValue(w,str,token);return;}
            if(value is bool){w.Write((bool)value?"true":"false");return;}
            if(value is int||value is long){w.Write(Convert.ToString(value,CultureInfo.InvariantCulture));return;}
            var map=value as OrderedDictionary;
            if(map!=null){
                w.Write('{');bool first=true;
                foreach(DictionaryEntry item in map){
                    if(!(item.Key is string))throw new NotSupportedException("Non-string key.");
                    Field(w,(string)item.Key,item.Value,first,depth,token);first=false;
                }
                w.Write('}');return;
            }
            var span=value as TextSpan;
            if(span!=null){
                w.Write('{');Field(w,"Start",span.Start,true,depth,token);
                Field(w,"Length",span.Length,false,depth,token);w.Write('}');return;
            }
            var row=value as DiffRow;
            if(row!=null){
                w.Write('{');Field(w,"ChangedSpans",row.ChangedSpans,true,depth,token);
                Field(w,"AlignedLine",row.AlignedLine,false,depth,token);
                Field(w,"InlineStatus",row.InlineStatus,false,depth,token);
                Field(w,"EolOnly",row.EolOnly,false,depth,token);
                Field(w,"Kind",row.Kind,false,depth,token);
                Field(w,"LineA",row.LineA,false,depth,token);
                Field(w,"LineB",row.LineB,false,depth,token);
                Field(w,"Text",row.Text,false,depth,token);w.Write('}');return;
            }
            var arr=value as Array;
            if(arr!=null&&arr.Rank==1){
                w.Write('[');bool first=true;
                foreach(object item in arr){
                    if(!first)w.Write(',');first=false;Value(w,item,depth+1,token);
                }
                w.Write(']');return;
            }
            throw new NotSupportedException("Unsupported literal wire shape.");
        }
        public bool TryWrite(BoundedJsonTextWriter writer,object value,CancellationToken token){
            if(writer==null)throw new ArgumentNullException("writer");
            try{Value(writer,value,0,token);token.ThrowIfCancellationRequested();return true;}
            catch(NotSupportedException){return false;}
        }
    }
}
