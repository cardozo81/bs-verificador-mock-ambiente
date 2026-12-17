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
        private static bool CanStreamString(string value,bool supplementary,CancellationToken token){
            if(value==null)return true;
            for(int i=0;i<value.Length;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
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
            if(!CanStreamString(value,supplementary,token))return false;
            StringValue(w,value,token,supplementary);return true;
        }
        // Conservative host JSON bound: every UTF-16 unit may expand to a
        // six-character escape. No large string, reflection or serialization
        // is needed to decide whether a host batch is safe.
        private sealed class HostBatchBudget : TextWriter {
            private long remaining;
            public bool Exceeded {get;private set;}
            public HostBatchBudget(int maximum){remaining=maximum;}
            public override Encoding Encoding {get{return System.Text.Encoding.UTF8;}}
            public void Charge(long count){
                if(count>remaining){Exceeded=true;throw new InvalidOperationException("Host batch budget exceeded.");}
                remaining-=count;
            }
            public override void Write(char value){Charge(1);}
            public override void Write(string value){if(value!=null)Charge(value.Length);}
        }
        public static bool IsHostBatchShape(Array array){
            if(array==null||array.Rank!=1)return false;
            Type type=array.GetType().GetElementType();
            if(type==typeof(DiffRow)||type==typeof(XmlObservedDifference)||type==typeof(XmlInventoryRecord)||
               type==typeof(XmlObservedComment)||type==typeof(UuidOccurrence)||type==typeof(OrderedDictionary))return true;
            return type==typeof(object)&&array.Length>0&&array.GetValue(0) is OrderedDictionary;
        }
        public static bool CanSerializeHostBatch(Array array,int maximum,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(!IsHostBatchShape(array)||array.Length==0||array.Length>256||maximum<1||maximum>2097152)return false;
            using(var budget=new HostBatchBudget(maximum)){
                try{
                    var schema=new LiteralJsonWire(new Dictionary<char,string>());
                    schema.Value(budget,array,0,token,true);
                    return true;
                }catch(NotSupportedException){return false;}
                catch(InvalidOperationException){if(budget.Exceeded)return false;throw;}
            }
        }
        private void StringValue(TextWriter w,string value,CancellationToken token,bool supplementary=false){
            var budget=w as HostBatchBudget;
            if(budget!=null){token.ThrowIfCancellationRequested();budget.Charge(2L+6L*value.Length);return;}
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
        private void Field(TextWriter w,string name,object value,bool first,int depth,CancellationToken token,bool supplementary=false){
            if(!first)w.Write(',');
            StringValue(w,name,token,supplementary);w.Write(':');Value(w,value,depth+1,token,supplementary);
        }
        private void Value(TextWriter w,object value,int depth,CancellationToken token,bool supplementary=false){
            if(depth>16)throw new NotSupportedException("Literal wire depth.");
            if(value==null){w.Write("null");return;}
            var str=value as string;if(str!=null){StringValue(w,str,token,supplementary);return;}
            if(value is bool){w.Write((bool)value?"true":"false");return;}
            if(value is int||value is long){w.Write(Convert.ToString(value,CultureInfo.InvariantCulture));return;}
            var map=value as OrderedDictionary;
            if(map!=null){
                w.Write('{');bool first=true;
                foreach(DictionaryEntry item in map){
                    if(!(item.Key is string))throw new NotSupportedException("Non-string key.");
                    Field(w,(string)item.Key,item.Value,first,depth,token,supplementary);first=false;
                }
                w.Write('}');return;
            }
            var span=value as TextSpan;
            if(span!=null){
                w.Write('{');Field(w,"Start",span.Start,true,depth,token,supplementary);
                Field(w,"Length",span.Length,false,depth,token,supplementary);w.Write('}');return;
            }
            var row=value as DiffRow;
            if(row!=null){
                w.Write('{');Field(w,"ChangedSpans",row.ChangedSpans,true,depth,token,supplementary);
                Field(w,"AlignedLine",row.AlignedLine,false,depth,token,supplementary);
                Field(w,"InlineStatus",row.InlineStatus,false,depth,token,supplementary);
                Field(w,"EolOnly",row.EolOnly,false,depth,token,supplementary);
                Field(w,"Kind",row.Kind,false,depth,token,supplementary);
                Field(w,"LineA",row.LineA,false,depth,token,supplementary);
                Field(w,"LineB",row.LineB,false,depth,token,supplementary);
                Field(w,"Text",row.Text,false,depth,token,supplementary);w.Write('}');return;
            }
            var node=value as XmlObservedNode;
            if(node!=null){
                w.Write('{');Field(w,"nodeType",node.nodeType,true,depth,token,supplementary);
                Field(w,"name",node.name,false,depth,token,supplementary);
                Field(w,"namespaceUri",node.namespaceUri,false,depth,token,supplementary);
                Field(w,"value",node.value,false,depth,token,supplementary);w.Write('}');return;
            }
            var delta=value as XmlObservedDifference;
            if(delta!=null){
                w.Write('{');Field(w,"position",delta.position,true,depth,token,supplementary);
                Field(w,"condition",delta.condition,false,depth,token,supplementary);
                Field(w,"A",delta.A,false,depth,token,supplementary);
                Field(w,"B",delta.B,false,depth,token,supplementary);w.Write('}');return;
            }
            var inventory=value as XmlInventoryRecord;
            if(inventory!=null){
                w.Write('{');Field(w,"position",inventory.position,true,depth,token,supplementary);
                Field(w,"node",inventory.node,false,depth,token,supplementary);w.Write('}');return;
            }
            var comment=value as XmlObservedComment;
            if(comment!=null){
                w.Write('{');Field(w,"position",comment.position,true,depth,token,supplementary);
                Field(w,"value",comment.value,false,depth,token,supplementary);w.Write('}');return;
            }
            var uuid=value as UuidOccurrence;
            if(uuid!=null){
                w.Write('{');Field(w,"position",uuid.position,true,depth,token,supplementary);
                Field(w,"ownerPosition",uuid.ownerPosition,false,depth,token,supplementary);
                Field(w,"name",uuid.name,false,depth,token,supplementary);
                Field(w,"namespaceUri",uuid.namespaceUri,false,depth,token,supplementary);
                Field(w,"value",uuid.value,false,depth,token,supplementary);
                Field(w,"kind",uuid.kind,false,depth,token,supplementary);
                Field(w,"declarationCount",uuid.declarationCount,false,depth,token,supplementary);
                Field(w,"uniqueDeclarationPosition",uuid.uniqueDeclarationPosition,false,depth,token,supplementary);
                Field(w,"resolution",uuid.resolution,false,depth,token,supplementary);w.Write('}');return;
            }
            var arr=value as Array;
            if(arr!=null&&arr.Rank==1){
                w.Write('[');bool first=true;
                foreach(object item in arr){
                    if(!first)w.Write(',');first=false;Value(w,item,depth+1,token,supplementary);
                }
                w.Write(']');return;
            }
            throw new NotSupportedException("Unsupported literal wire shape.");
        }
        // Validate the complete candidate before its first byte is written.
        // Unsupported host shapes then take the existing recursive path.
        private static bool CanStream(object value,int depth,bool supplementary,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(depth>16)return false;
            if(value==null||value is bool||value is int||value is long)return true;
            var str=value as string;if(str!=null)return CanStreamString(str,supplementary,token);
            var map=value as OrderedDictionary;
            if(map!=null){
                foreach(DictionaryEntry item in map)
                    if(!(item.Key is string)||!CanStreamString((string)item.Key,supplementary,token)||!CanStream(item.Value,depth+1,supplementary,token))return false;
                return true;
            }
            if(value is TextSpan)return depth<16;
            var row=value as DiffRow;
            if(row!=null)return depth<16&&CanStream(row.ChangedSpans,depth+1,supplementary,token)&&
                CanStreamString(row.InlineStatus,supplementary,token)&&CanStreamString(row.Kind,supplementary,token)&&CanStreamString(row.Text,supplementary,token);
            var node=value as XmlObservedNode;
            if(node!=null)return depth<16&&CanStreamString(node.nodeType,supplementary,token)&&CanStreamString(node.name,supplementary,token)&&
                CanStreamString(node.namespaceUri,supplementary,token)&&CanStreamString(node.value,supplementary,token);
            var delta=value as XmlObservedDifference;
            if(delta!=null)return depth<16&&CanStreamString(delta.position,supplementary,token)&&CanStreamString(delta.condition,supplementary,token)&&
                CanStream(delta.A,depth+1,supplementary,token)&&CanStream(delta.B,depth+1,supplementary,token);
            var inventory=value as XmlInventoryRecord;
            if(inventory!=null)return depth<16&&CanStreamString(inventory.position,supplementary,token)&&CanStream(inventory.node,depth+1,supplementary,token);
            var comment=value as XmlObservedComment;
            if(comment!=null)return depth<16&&CanStreamString(comment.position,supplementary,token)&&CanStreamString(comment.value,supplementary,token);
            var uuid=value as UuidOccurrence;
            if(uuid!=null)return depth<16&&CanStreamString(uuid.position,supplementary,token)&&CanStreamString(uuid.ownerPosition,supplementary,token)&&
                CanStreamString(uuid.name,supplementary,token)&&CanStreamString(uuid.namespaceUri,supplementary,token)&&CanStreamString(uuid.value,supplementary,token)&&
                CanStreamString(uuid.kind,supplementary,token)&&CanStreamString(uuid.uniqueDeclarationPosition,supplementary,token)&&CanStreamString(uuid.resolution,supplementary,token);
            var array=value as Array;
            if(array!=null&&array.Rank==1){
                foreach(object item in array)if(!CanStream(item,depth+1,supplementary,token))return false;
                return true;
            }
            return false;
        }
        // A chunk is a comma-separated sequence, with the surrounding array
        // written by the caller. Validate before writing any bytes.
        public bool TryWriteStreamingArrayElements(TextWriter writer,Array array,bool supplementary,CancellationToken token){
            if(writer==null||array==null||array.Rank!=1)throw new ArgumentException("Array required.");
            if(!CanStream(array,0,supplementary,token))return false;
            bool first=true;
            foreach(object item in array){
                token.ThrowIfCancellationRequested();
                if(!first)writer.Write(',');first=false;Value(writer,item,1,token,supplementary);
            }
            return true;
        }
        public bool TryWriteStreamingValue(TextWriter writer,object value,bool supplementary,CancellationToken token){
            if(writer==null)throw new ArgumentNullException("writer");
            if(!CanStream(value,0,supplementary,token))return false;
            Value(writer,value,0,token,supplementary);token.ThrowIfCancellationRequested();return true;
        }
        public bool TryWrite(BoundedJsonTextWriter writer,object value,CancellationToken token){
            if(writer==null)throw new ArgumentNullException("writer");
            try{Value(writer,value,0,token);token.ThrowIfCancellationRequested();return true;}
            catch(NotSupportedException){return false;}
        }
    }
}
