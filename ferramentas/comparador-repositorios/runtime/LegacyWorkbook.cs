// Bounded read-only CFB v3/v4 + BIFF8 projection. MS-CFB / MS-XLS public format specifications.
// No COM, execution or external links. Bounded token-derived display is supplementary; unsupported token sequences remain hex.
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class LegacyWorkbookField {
        public string Sheet {get; internal set;}
        public string Cell {get; internal set;}
        public string Property {get; internal set;}
        public string Value {get; internal set;}
    }
    public sealed class LegacyWorkbookObservation {
        public LegacyWorkbookField[] Fields {get; internal set;}
        public string StreamHash {get; internal set;}
    }
    public static class LegacyWorkbook {
        const uint End=0xfffffffe, Free=0xffffffff, Fat=0xfffffffd, Dif=0xfffffffc;
        static readonly byte[] Signature={0xd0,0xcf,0x11,0xe0,0xa1,0xb1,0x1a,0xe1};
        static void Need(bool ok,string message) {if(!ok)throw new InvalidDataException(message);}
        static void Range(byte[] b,int p,int n){Need(p>=0&&n>=0&&p<=b.Length-n,"Truncated CFB/BIFF field.");}
        static ushort U16(byte[] b,int p){Range(b,p,2);return (ushort)(b[p]|b[p+1]<<8);}
        static uint U32(byte[] b,int p){Range(b,p,4);return (uint)(b[p]|b[p+1]<<8|b[p+2]<<16|b[p+3]<<24);}
        static ulong U64(byte[] b,int p){return U32(b,p)|((ulong)U32(b,p+4)<<32);}
        public static bool HasSignature(byte[] b){if(b==null||b.Length<8)return false;for(int i=0;i<8;i++)if(b[i]!=Signature[i])return false;return true;}
        static string Hex(byte[] b,int p,int n){Range(b,p,n);return BitConverter.ToString(b,p,n).Replace("-","");}
        static string Num(double d){return d.ToString("R",CultureInfo.InvariantCulture);}
        // MS-XLS 2.5.198 (Ptg, CellParsedFormula, RgceLoc).
        // Only complete, small, standalone RPN sequences in this allowlist are
        // rendered. Parentheses make the token tree explicit, not original text.
        // Never evaluate, follow references, or interpret unknown/extra tokens.
        static string FormulaAddress(int row,int cflags){
            int col=cflags&0x3fff;
            if(col>255)return null;
            string letters="";
            for(int x=col+1;x>0;x=(x-1)/26)letters=(char)('A'+(x-1)%26)+letters;
            return ((cflags&0x4000)==0?"$":"")+letters+((cflags&0x8000)==0?"$":"")+(row+1).ToString(CultureInfo.InvariantCulture);
        }
        // MS-XLS Ftab: explicitly supported fixed and variable arities, not a general evaluator.
        static string FixedFunction(int id,out int count){
            count=1;
            switch(id){
                case 2:return "ISNA";case 3:return "ISERROR";
                case 20:return "SQRT";case 24:return "ABS";case 25:return "INT";case 26:return "SIGN";
                case 27:count=2;return "ROUND";case 32:return "LEN";case 38:return "NOT";
                default:return null;
            }
        }
        static string VariableFunction(int id,int count){
            if(count<1||count>30)return null;
            switch(id){case 0:return "COUNT";case 4:return "SUM";case 5:return "AVERAGE";case 6:return "MIN";case 7:return "MAX";default:return null;}
        }
        static string FormulaError(int code){
            switch(code){case 0:return "#NULL!";case 7:return "#DIV/0!";case 15:return "#VALUE!";case 23:return "#REF!";case 29:return "#NAME?";case 36:return "#NUM!";case 42:return "#N/A";default:return null;}
        }

        // MS-XLS RgceLocRel / RgceAreaRel: signed offsets, wrapped in the BIFF8 grid.
        static string SharedAddress(int row,int cflags,int originRow,int originCol){
            int col=cflags&0x3fff;
            if((cflags&0x4000)!=0){
                if((col&0x2000)!=0)col-=0x4000;
                if(col < -255 || col > 255)return null;
                col=(originCol+col+256)%256;
            }else if(col>255)return null;
            if((cflags&0x8000)!=0)row=(originRow+(short)row+65536)%65536;
            return FormulaAddress(row,(cflags&0xc000)|col);
        }
        public static string DescribeFormulaTokens(string hex,int tokenLength,int flags){
            if((flags&8)!=0)return null;
            return DescribeTokens(hex,tokenLength,-1,-1);
        }
        public static string DescribeSharedFormulaTokens(string hex,int tokenLength,int row,int col){
            if(row<0||row>65535||col<0||col>255)return null;
            return DescribeTokens(hex,tokenLength,row,col);
        }
        static string DescribeTokens(string hex,int tokenLength,int originRow,int originCol){
            if(String.IsNullOrEmpty(hex)||tokenLength<1||tokenLength>512||hex.Length!=2*tokenLength)return null;
            byte[] b=new byte[tokenLength];
            for(int i=0;i<b.Length;i++)if(!Byte.TryParse(hex.Substring(2*i,2),NumberStyles.AllowHexSpecifier,CultureInfo.InvariantCulture,out b[i]))return null;
            var stack=new Stack<string>();
            int p=0;
            string[] ops={"+","-","*","/","^","&","<","<=","=",">=",">","<>"};
            while(p<b.Length){
                int op=b[p++];
                if(op==0x1e){
                    if(p>b.Length-2)return null;
                    stack.Push(U16(b,p).ToString(CultureInfo.InvariantCulture));p+=2;
                }else if(op==0x1f){
                    if(p>b.Length-8)return null;
                    double value=BitConverter.Int64BitsToDouble(unchecked((long)U64(b,p)));p+=8;
                    if(Double.IsNaN(value)||Double.IsInfinity(value))return null;
                    string number=Num(value);
                    stack.Push(value<0?"("+number+")":number);
                }else if(op==0x1d){
                    if(p>=b.Length||b[p]>1)return null;
                    stack.Push(b[p++]==0?"FALSE":"TRUE");
                }else if(op==0x24||op==0x44||op==0x64){
                    if(p>b.Length-4)return null;
                    string address=FormulaAddress(U16(b,p),U16(b,p+2));p+=4;
                    if(address==null)return null;
                    stack.Push(address);
                }else if(op==0x25||op==0x45||op==0x65){
                    if(p>b.Length-8)return null;
                    string first=FormulaAddress(U16(b,p),U16(b,p+4));
                    string last=FormulaAddress(U16(b,p+2),U16(b,p+6));p+=8;
                    if(first==null||last==null)return null;
                    stack.Push(first+":"+last);
                }else if(op==0x2c||op==0x4c||op==0x6c){
                    if(originRow<0||p>b.Length-4)return null;
                    string address=SharedAddress(U16(b,p),U16(b,p+2),originRow,originCol);p+=4;
                    if(address==null)return null;
                    stack.Push(address);
                }else if(op==0x2d||op==0x4d||op==0x6d){
                    if(originRow<0||p>b.Length-8)return null;
                    string first=SharedAddress(U16(b,p),U16(b,p+4),originRow,originCol);
                    string last=SharedAddress(U16(b,p+2),U16(b,p+6),originRow,originCol);p+=8;
                    if(first==null||last==null)return null;
                    stack.Push(first+":"+last);
                }else if(op==0x17){
                    if(p>b.Length-2)return null;
                    int chars=b[p++],options=b[p++];
                    if(options>1)return null;
                    int bytes=chars*(options==1?2:1);
                    if(p>b.Length-bytes)return null;
                    string value;
                    if(options==1){
                        try{value=new UnicodeEncoding(false,false,true).GetString(b,p,bytes);}
                        catch(DecoderFallbackException){return null;}
                    }else{
                        char[] decoded=new char[chars];
                        for(int i=0;i<chars;i++)decoded[i]=(char)b[p+i];
                        value=new string(decoded);
                    }
                    p+=bytes;
                    foreach(char ch in value)if(Char.IsControl(ch))return null;
                    stack.Push("\""+value.Replace("\"","\"\"")+"\"");
                }else if(op==0x1c){
                    if(p>=b.Length)return null;
                    string error=FormulaError(b[p++]);
                    if(error==null)return null;
                    stack.Push(error);
                }else if(op==0x21||op==0x41||op==0x61||op==0x22||op==0x42||op==0x62){
                    bool variable=(op&0x1f)==2;
                    if(p>b.Length-(variable?3:2))return null;
                    int count=variable?b[p++]:0;
                    int id=U16(b,p);p+=2;
                    string name=variable?VariableFunction(id,count):FixedFunction(id,out count);
                    if(name==null||stack.Count<count)return null;
                    string[] args=new string[count];
                    for(int i=count-1;i>=0;i--)args[i]=stack.Pop();
                    stack.Push(name+"("+String.Join(",",args)+")");
                }else if(op>=0x03&&op<=0x0e){
                    if(stack.Count<2)return null;
                    string right=stack.Pop(),left=stack.Pop();
                    stack.Push("("+left+ops[op-3]+right+")");
                }else if(op>=0x12&&op<=0x15){
                    if(stack.Count<1)return null;
                    string value=stack.Pop();
                    stack.Push(op==0x12?"(+"+value+")":op==0x13?"(-"+value+")":op==0x14?"("+value+"%)":"("+value+")");
                }else return null;
                if(stack.Count>128||stack.Peek().Length>4096)return null;
            }
            return stack.Count==1?stack.Pop():null;
        }
        static string RK(uint v){
            double x=(v&2)!=0?(double)(((int)v)>>2):BitConverter.Int64BitsToDouble(unchecked((long)((ulong)(v&0xfffffffc)<<32)));
            return Num((v&1)!=0?x/100:x);
        }
        sealed class Compound {
            readonly byte[] b;readonly int sector,count,limit;readonly CancellationToken token;
            readonly uint[] fat;readonly HashSet<uint> reserved=new HashSet<uint>();
            int Pos(uint id){Need(id<(uint)count,"CFB sector outside file.");return checked(((int)id+1)*sector);}
            public Compound(byte[] bytes,int max,CancellationToken ct){
                b=bytes;limit=max;token=ct;
                Need(HasSignature(b)&&b.Length>=512,"CFB signature/header missing.");
                int major=U16(b,26),shift=U16(b,30);
                Need((major==3&&shift==9)||(major==4&&shift==12),"Unsupported CFB sector version.");
                Need(U16(b,28)==0xfffe&&U16(b,32)==6&&U32(b,56)==4096,"Unsupported CFB byte order or mini sector policy.");
                sector=1<<shift;Need(b.Length>=sector*3&&b.Length%sector==0,"Invalid CFB file length.");
                count=b.Length/sector-1;
                uint nf=U32(b,44),nd=U32(b,72);Need(nf>0&&nf<=count&&nd<=count,"Invalid CFB FAT counts.");
                var ids=new List<uint>();
                for(int i=0;i<109;i++){uint s=U32(b,76+i*4);if(s!=Free)ids.Add(s);}
                uint next=U32(b,68);
                for(uint j=0;j<nd;j++){
                    token.ThrowIfCancellationRequested();Need(reserved.Add(next),"Cyclic CFB DIFAT.");
                    int q=Pos(next);for(int k=0;k<sector/4-1;k++){uint s=U32(b,q+k*4);if(s!=Free)ids.Add(s);}
                    next=U32(b,q+sector-4);
                }
                Need(next==End||next==Free,"Invalid DIFAT termination.");
                var difatIds=new HashSet<uint>(reserved);
                Need(ids.Count==nf,"CFB FAT count mismatch.");
                fat=new uint[count];int at=0;
                foreach(uint s in ids){
                    token.ThrowIfCancellationRequested();Need(reserved.Add(s),"Duplicate FAT/DIFAT sector.");
                    int q=Pos(s);for(int k=0;k<sector/4&&at<count;k++)fat[at++]=U32(b,q+k*4);
                }
                Need(at==count,"Incomplete CFB FAT.");
                foreach(uint s in ids)Need(fat[(int)s]==Fat,"Invalid FAT marker.");
                foreach(uint s in difatIds)Need(fat[(int)s]==Dif,"Invalid DIFAT marker.");
            }
            byte[] Chain(uint start,int length,bool exact){
                Need(length>=0&&length<=limit,"CFB stream exceeds byte budget.");
                if(exact&&length==0){Need(start==End||start==Free,"Invalid empty chain.");return new byte[0];}
                var seen=new HashSet<uint>();using(var output=new MemoryStream()){
                    uint s=start;
                    while(s!=End){
                        token.ThrowIfCancellationRequested();int pos=Pos(s);
                        Need(!reserved.Contains(s)&&seen.Add(s),"CFB chain intersects reserved sector or cycles.");
                        int remaining=length-(int)output.Length;
                        Need(remaining>0&&(exact||remaining>=sector),"CFB chain exceeds expected length or byte budget.");
                        int take=Math.Min(sector,remaining);output.Write(b,pos,take);s=fat[(int)s];
                    }
                    Need(!exact||output.Length==length,"CFB chain shorter than declared stream.");
                    foreach(uint used in seen)reserved.Add(used);
                    return output.ToArray();
                }
            }
            static string Name(byte[] dir,int p){
                int n=U16(dir,p+64);Need(n>=2&&n<=64&&(n&1)==0&&U16(dir,p+n-2)==0,"Invalid CFB directory name.");
                return new UnicodeEncoding(false,false,true).GetString(dir,p,n-2);
            }
            public byte[] Workbook(){
                byte[] dir=Chain(U32(b,48),limit,false);
                Need(dir.Length>=128&&dir.Length%128==0&&dir[66]==5,"Invalid CFB root directory.");
                if(U16(b,26)==4)Need(U32(b,40)==(uint)(dir.Length/sector),"CFB directory sector count mismatch.");
                var pending=new Stack<uint>();var seen=new HashSet<uint>();pending.Push(U32(dir,76));
                int workbook=-1;
                while(pending.Count>0){
                    token.ThrowIfCancellationRequested();uint id=pending.Pop();if(id==Free)continue;
                    Need(id>0&&id<(uint)(dir.Length/128)&&seen.Add(id),"Invalid root directory tree.");
                    int p=(int)id*128;int type=dir[p+66];Need(type==1||type==2,"Invalid directory child type.");
                    pending.Push(U32(dir,p+68));pending.Push(U32(dir,p+72));
                    string name=Name(dir,p);
                    if(type==2&&(String.Equals(name,"Workbook",StringComparison.OrdinalIgnoreCase)||String.Equals(name,"Book",StringComparison.OrdinalIgnoreCase))){
                        Need(workbook<0,"Ambiguous workbook stream.");workbook=p;
                    }
                }
                Need(workbook>=0,"CFB workbook stream missing (possibly encrypted or unsupported).");
                ulong size=U64(dir,workbook+120);Need(size>0&&size<=(ulong)limit,"Workbook stream exceeds byte budget.");
                int n=(int)size;uint start=U32(dir,workbook+116);
                if(n>=4096)return Chain(start,n,true);
                ulong rootSize=U64(dir,120);Need(rootSize>0&&rootSize<=(ulong)limit,"Invalid mini stream size.");
                byte[] mini=Chain(U32(dir,116),(int)rootSize,true);
                uint miniCount=U32(b,64);Need(miniCount>0&&miniCount<=(uint)(limit/sector),"Invalid mini FAT size.");
                byte[] mf=Chain(U32(b,60),checked((int)miniCount*sector),true);
                byte[] result=new byte[n];int at=0;var visited=new HashSet<uint>();
                while(start!=End){
                    token.ThrowIfCancellationRequested();Need(start<(uint)(mf.Length/4)&&start<(uint)(mini.Length/64)&&visited.Add(start)&&at<n,"Invalid mini FAT chain.");
                    int take=Math.Min(64,n-at);Buffer.BlockCopy(mini,(int)start*64,result,at,take);at+=take;start=U32(mf,(int)start*4);
                }
                Need(at==n,"Truncated mini stream.");return result;
            }
        }
        sealed class Reader {
            readonly byte[] b;readonly int limit;readonly CancellationToken token;
            readonly List<LegacyWorkbookField> fields=new List<LegacyWorkbookField>();
            readonly HashSet<string> keys=new HashSet<string>(StringComparer.Ordinal);
            readonly List<string> sst=new List<string>();

            sealed class FormulaLink {public int row,col,anchorRow,anchorCol;public bool shared;}
            sealed class FormulaGroup {
                public int firstRow,lastRow,firstCol,lastCol,expected,length;
                public bool shared,valid;
                public string range,hex;
                public readonly List<FormulaLink> members=new List<FormulaLink>();
            }
            void LinkGroups(string sheet,List<FormulaLink> links,Dictionary<string,FormulaGroup> groups){
                foreach(FormulaLink link in links){
                    token.ThrowIfCancellationRequested();
                    FormulaGroup group;
                    if(groups.TryGetValue(Address(link.anchorRow,link.anchorCol),out group)){
                        group.members.Add(link);
                        if(link.shared!=group.shared||link.row<group.firstRow||link.row>group.lastRow||link.col<group.firstCol||link.col>group.lastCol)group.valid=false;
                    }
                }
                foreach(FormulaGroup group in groups.Values){
                    token.ThrowIfCancellationRequested();
                    if(group.shared&&group.members.Count!=group.expected)group.valid=false;
                }
                foreach(FormulaLink link in links){
                    token.ThrowIfCancellationRequested();
                    string cell=Address(link.row,link.col),anchor=Address(link.anchorRow,link.anchorCol);
                    FormulaGroup group;
                    if(!groups.TryGetValue(anchor,out group)||!group.valid){
                        Add(sheet,cell,"FormulaGroupStatus","AmbiguousOrIncomplete");
                        continue;
                    }
                    Add(sheet,cell,"FormulaGroupAnchor",anchor);
                    Add(sheet,cell,"FormulaGroupRange",group.range);
                    Add(sheet,cell,"FormulaGroupKind",group.shared?"shared":"array");
                    string derived=null;
                    if(group.shared)derived=DescribeSharedFormulaTokens(group.hex,group.length,link.row,link.col);
                    else if(cell==anchor)derived=DescribeFormulaTokens(group.hex,group.length,0);
                    if(derived!=null)Add(sheet,cell,"FormulaDerived",derived);
                    Add(sheet,cell,"FormulaGroupStatus",derived!=null?"DerivedGroupTokens":(!group.shared&&cell!=anchor?"ObservedArrayMember":"UnsupportedExpressionOrBounds"));
                }
            }
            sealed class Sheet {public string name;public int start;public byte state;}
            readonly List<Sheet> sheets=new List<Sheet>();
            public Reader(byte[] stream,int max,CancellationToken ct){b=stream;limit=max;token=ct;}
            void Add(string sheet,string cell,string prop,string value){
                Need(fields.Count<limit,"MaxPackageRows: XLS field budget exceeded.");
                Need(keys.Add(sheet+"\0"+cell+"\0"+prop),"Duplicate BIFF worksheet field.");
                fields.Add(new LegacyWorkbookField{Sheet=sheet,Cell=cell,Property=prop,Value=value});
            }
            int Record(ref int p,out int type,out int end){
                token.ThrowIfCancellationRequested();Range(b,p,4);type=U16(b,p);int n=U16(b,p+2);
                Need(n<=8224,"Invalid BIFF8 record size.");int start=p+4;Range(b,start,n);end=start+n;p=end;return start;
            }
            static string Address(int row,int col){
                Need(col>=0&&col<256&&row>=0&&row<=65535,"Invalid BIFF8 cell address.");
                string s="";for(int x=col+1;x>0;x=(x-1)/26)s=(char)('A'+(x-1)%26)+s;
                return s+(row+1).ToString(CultureInfo.InvariantCulture);
            }
            string Unicode(ref int p,int end,int chars,bool rich){
                Need(p<end,"Truncated BIFF string flags.");int f=b[p++];
                Need((f&~(rich?13:1))==0,"Unsupported BIFF string flags.");
                int runs=0;uint ext=0;
                if((f&8)!=0){Need(p<=end-2,"Truncated rich string.");runs=U16(b,p);p+=2;}
                if((f&4)!=0){Need(p<=end-4,"Truncated extended string.");ext=U32(b,p);p+=4;}
                int width=(f&1)!=0?2:1;int len=checked(chars*width);
                Need(p<=end-len,"SST continuation or truncated BIFF string not supported.");
                string value;
                if(width==2)value=new UnicodeEncoding(false,false,true).GetString(b,p,len);
                else{char[] c=new char[chars];for(int i=0;i<chars;i++)c[i]=(char)b[p+i];value=new string(c);}
                p+=len;long skip=4L*runs+ext;Need(skip<=end-p,"Truncated BIFF rich data.");p+=(int)skip;return value;
            }
            // SST record boundaries are not byte concatenation boundaries: a Continue
            // beginning in character data starts with a fresh compression flag.
            // Header/rich-run/extension data cross record boundaries without that flag.
            sealed class SstCursor {
                readonly Reader reader;
                public int Pos,End,Next;
                public SstCursor(Reader r,int pos,int end,int next){reader=r;Pos=pos;End=end;Next=next;}
                void Continue(){
                    int type,end;
                    Pos=reader.Record(ref Next,out type,out end);End=end;
                    Need(type==0x003c&&Pos<End,"Missing or empty SST Continue record.");
                }
                public byte Byte(){if(Pos==End)Continue();return reader.b[Pos++];}
                public ushort Word(){int a=Byte();return (ushort)(a|Byte()<<8);}
                public uint Dword(){uint a=Word();return a|((uint)Word()<<16);}
                public void Skip(long n){
                    while(n>0){reader.token.ThrowIfCancellationRequested();if(Pos==End)Continue();int take=(int)Math.Min(n,End-Pos);Pos+=take;n-=take;}
                }
                public string Text(int chars,int flags){
                    char[] value=new char[chars];int width=(flags&1)!=0?2:1;
                    for(int i=0;i<chars;i++){
                        if(Pos==End){Continue();int f=reader.b[Pos++];Need((f&~1)==0&&Pos<End,"Invalid SST continuation compression flag.");width=(f&1)!=0?2:1;}
                        Need(End-Pos>=width,"SST character split across record boundary.");
                        value[i]=width==1?(char)reader.b[Pos]:(char)U16(reader.b,Pos);Pos+=width;
                    }
                    string text=new string(value);
                    new UnicodeEncoding(false,false,true).GetByteCount(text);
                    return text;
                }
            }
            void ReadSst(int q,int end,ref int p){
                uint total=U32(b,q),count=U32(b,q+4);
                Need(count<=total&&count<=limit,"Invalid SST count or MaxPackageRows budget exceeded.");
                var cursor=new SstCursor(this,q+8,end,p);
                for(uint i=0;i<count;i++){
                    token.ThrowIfCancellationRequested();
                    int chars=cursor.Word(),flags=cursor.Byte();
                    Need((flags&~13)==0&&chars<=32767,"Invalid SST string flags or length.");
                    int runs=(flags&8)!=0?cursor.Word():0;
                    uint ext=(flags&4)!=0?cursor.Dword():0;
                    sst.Add(cursor.Text(chars,flags));
                    cursor.Skip(4L*runs+ext);
                }
                Need(cursor.Pos==cursor.End,"Unsupported SST trailing data.");
                p=cursor.Next;
                if(p<=b.Length-4)Need(U16(b,p)!=0x003c,"Unexpected SST Continue after final string.");
            }
            void Cell(string sheet,int row,int col,int xf,string type,string value,string formula){
                string address=Address(row,col);Add(sheet,address,"Cell","present");Add(sheet,address,"Type",type);
                Add(sheet,address,"StyleIndex",xf.ToString(CultureInfo.InvariantCulture));
                if(value!=null)Add(sheet,address,"Value",value);
                if(formula!=null)Add(sheet,address,"FormulaTokensHex",formula);
            }
            void Bof(int pos,int end,int sub){Need(end-pos>=4&&U16(b,pos)==0x0600&&U16(b,pos+2)==sub,"Unsupported BIFF8 BOF/substream.");}
            public LegacyWorkbookField[] Read(){
                int p=0,type,end;int q=Record(ref p,out type,out end);Need(type==0x0809,"Workbook BOF missing.");Bof(q,end,5);
                bool eof=false,hasSst=false;
                while(p<b.Length){
                    q=Record(ref p,out type,out end);int n=end-q;
                    if(type==0x000a){Need(n==0,"Invalid global EOF.");eof=true;break;}
                    if(type==0x002f)throw new InvalidDataException("Encrypted BIFF workbook not supported.");
                    if(type==0x0085){
                        Need(n>=8&&b[q+5]==0&&sheets.Count<limit,"Unsupported BIFF sheet kind or limit.");
                        uint pos=U32(b,q);Need(pos<(uint)b.Length,"Invalid BIFF sheet pointer.");
                        int t=q+7;string name=Unicode(ref t,end,b[q+6],false);
                        Need(name.Length>0&&t==end&&b[q+4]<=2,"Invalid BIFF sheet name/state.");
                        sheets.Add(new Sheet{name=name,start=(int)pos,state=b[q+4]});
                    }
                    if(type==0x00fc){
                        Need(!hasSst&&n>=8,"Invalid SST.");hasSst=true;
                        ReadSst(q,end,ref p);
                    }
                    if(type==0x00e0||type==0x041e||type==0x0031)Add("","",("GlobalRecord-"+type.ToString("X4",CultureInfo.InvariantCulture)+"-"+fields.Count.ToString(CultureInfo.InvariantCulture)),Hex(b,q,n));
                }
                Need(eof&&sheets.Count>0,"Incomplete BIFF globals.");
                var starts=new HashSet<int>();var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach(Sheet s in sheets)Need(s.start>=p&&starts.Add(s.start)&&names.Add(s.name),"Ambiguous BIFF sheet.");
                int ordinal=0;
                foreach(Sheet s in sheets){
                    token.ThrowIfCancellationRequested();ordinal++;
                    Add(s.name,"","Sheet",s.name);Add(s.name,"","Order",ordinal.ToString(CultureInfo.InvariantCulture));
                    Add(s.name,"","Visibility",s.state==0?"visible":s.state==1?"hidden":"veryHidden");
                    int t=s.start;int stop=b.Length;foreach(int other in starts)if(other>t&&other<stop)stop=other;
                    q=Record(ref t,out type,out end);Need(type==0x0809&&t<=stop,"Sheet BOF missing.");Bof(q,end,0x0010);

                    eof=false;string pendingString=null;
                    var links=new List<FormulaLink>();
                    var groups=new Dictionary<string,FormulaGroup>(StringComparer.Ordinal);
                    FormulaLink previousFormula=null;
                    while(t<stop){
                        FormulaLink preceding=previousFormula;previousFormula=null;
                        q=Record(ref t,out type,out end);Need(t<=stop,"BIFF sheet overlaps next substream.");int n=end-q;
                        if(type==0x000a){Need(n==0&&pendingString==null,"Invalid sheet EOF or missing formula string cache.");eof=true;break;}
                        if(pendingString!=null&&type!=0x0207&&type!=0x0221&&type!=0x04bc)throw new InvalidDataException("Missing BIFF formula string cache.");
                        if(type==0x0809||type==0x002f)throw new InvalidDataException("Nested or encrypted worksheet unsupported.");
                        if(type==0x0203||type==0x027e||type==0x00fd||type==0x0205||type==0x0201||type==0x0006){
                            Need(n>=6,"Truncated BIFF cell.");int row=U16(b,q),col=U16(b,q+2),xf=U16(b,q+4);
                            if(type==0x0203){Need(n==14,"Invalid NUMBER.");Cell(s.name,row,col,xf,"n",Num(BitConverter.Int64BitsToDouble(unchecked((long)U64(b,q+6)))),null);}
                            else if(type==0x027e){Need(n==10,"Invalid RK.");Cell(s.name,row,col,xf,"n",RK(U32(b,q+6)),null);}
                            else if(type==0x00fd){Need(n==10,"Invalid LabelSst.");uint idx=U32(b,q+6);Need(idx<sst.Count,"Invalid SST reference.");Cell(s.name,row,col,xf,"s",sst[(int)idx],null);}
                            else if(type==0x0205){Need(n==8&&b[q+7]<=1,"Invalid BoolErr.");Cell(s.name,row,col,xf,b[q+7]==0?"b":"e",b[q+6].ToString(CultureInfo.InvariantCulture),null);}
                            else if(type==0x0201){Need(n==6,"Invalid Blank.");Cell(s.name,row,col,xf,"blank",null,null);}
                            else{
                                Need(n>=22,"Invalid Formula.");int len=U16(b,q+20);Need(len<=n-22,"Invalid formula token size.");
                                bool special=U16(b,q+12)==0xffff;
                                string value=null,address=Address(row,col);
                                if(special){
                                    int kind=b[q+6];Need(kind<=3,"Invalid BIFF formula cache kind.");
                                    Add(s.name,address,"FormulaCacheRecordHex",Hex(b,q+6,8));
                                    if(kind==0){pendingString=address;Add(s.name,address,"FormulaCacheKind","string");}
                                    else if(kind==1){Need(b[q+8]<=1,"Invalid BIFF formula Boolean cache.");value=b[q+8]==0?"false":"true";Add(s.name,address,"FormulaCacheKind","boolean");}
                                    else if(kind==2){value=b[q+8].ToString(CultureInfo.InvariantCulture);Add(s.name,address,"FormulaCacheKind","error");}
                                    else{value="";Add(s.name,address,"FormulaCacheKind","empty");}
                                }else{
                                    value=Num(BitConverter.Int64BitsToDouble(unchecked((long)U64(b,q+6))));
                                    Add(s.name,address,"FormulaCacheKind","number");
                                }
                                Add(s.name,address,"FormulaTokenLength",len.ToString(CultureInfo.InvariantCulture));
                                Add(s.name,address,"FormulaFlags",U16(b,q+14).ToString(CultureInfo.InvariantCulture));
                                Cell(s.name,row,col,xf,"formula",value,Hex(b,q+22,n-22));
                                // PtgExp is a group pointer, not a standalone expression.
                                if(len==5&&n==27&&b[q+22]==1){
                                    int ar=U16(b,q+23),ac=U16(b,q+25);
                                    if(ac<256){
                                        previousFormula=new FormulaLink{row=row,col=col,anchorRow=ar,anchorCol=ac,shared=(U16(b,q+14)&8)!=0};
                                        links.Add(previousFormula);
                                    }else Add(s.name,address,"FormulaGroupStatus","AmbiguousOrIncomplete");
                                }
                            }
                        }else if(type==0x00bd||type==0x00be){
                            int stride=type==0x00bd?6:2;
                            Need(n>=6&&(n-6)%stride==0,"Invalid multiple-cell record.");
                            int row=U16(b,q),first=U16(b,q+2),last=U16(b,end-2),cells=(n-6)/stride;
                            Need(cells>0&&last-first+1==cells&&last<256,"Invalid multiple-cell range.");
                            for(int i=0;i<cells;i++){int z=q+4+i*stride;Cell(s.name,row,first+i,U16(b,z),stride==6?"n":"blank",stride==6?RK(U32(b,z+2)):null,null);}
                        }else if(type==0x00e5){
                            Need(n>=2&&n==2+8*U16(b,q),"Invalid merged-cell record.");
                            for(int z=q+2;z<end;z+=8){string range=Address(U16(b,z),U16(b,z+4))+":"+Address(U16(b,z+2),U16(b,z+6));Add(s.name,range,"Merge",range);}
                        }else if(type==0x0207){
                            Need(pendingString!=null&&n>=3,"Unexpected or truncated BIFF formula string.");
                            var cursor=new SstCursor(this,q,end,t);
                            int chars=cursor.Word(),flags=cursor.Byte();
                            Need(chars<=32767&&(flags&~1)==0,"Unsupported formula string encoding.");
                            string value=cursor.Text(chars,flags);
                            Need(cursor.Pos==cursor.End&&cursor.Next<=stop,"Invalid formula string continuation.");
                            t=cursor.Next;Add(s.name,pendingString,"Value",value);pendingString=null;
                        }else if(type==0x0221||type==0x04bc){
                            // Preserve raw group evidence even when the pointer/anchor is invalid.
                            int header=type==0x0221?14:10;
                            Need(n>=header,"Truncated BIFF formula group.");
                            int firstRow=U16(b,q),lastRow=U16(b,q+2),firstCol=b[q+4],lastCol=b[q+5];
                            Need(firstRow<=lastRow&&firstCol<=lastCol&&U16(b,q+header-2)<=n-header,"Invalid BIFF formula group range or tokens.");
                            string range=Address(firstRow,firstCol)+":"+Address(lastRow,lastCol);
                            Add(s.name,range,type==0x0221?"ArrayFormulaRecordHex":"SharedFormulaRecordHex",Hex(b,q,n));
                            bool shared=type==0x04bc;
                            int length=U16(b,q+header-2);
                            bool valid=preceding!=null&&preceding.row==preceding.anchorRow&&preceding.col==preceding.anchorCol&&
                                preceding.row>=firstRow&&preceding.row<=lastRow&&preceding.col>=firstCol&&preceding.col<=lastCol&&preceding.shared==shared&&
                                (shared?(b[q+6]==0&&b[q+7]>0):(preceding.row==firstRow&&preceding.col==firstCol));
                            Add(s.name,range,"FormulaGroupRecordStatus",valid?"ObservedAnchor":"AmbiguousOrIncomplete");
                            if(valid){
                                string anchor=Address(preceding.row,preceding.col);
                                FormulaGroup existing;
                                if(groups.TryGetValue(anchor,out existing))existing.valid=false;
                                else groups.Add(anchor,new FormulaGroup{firstRow=firstRow,lastRow=lastRow,firstCol=firstCol,lastCol=lastCol,
                                    shared=shared,valid=true,expected=shared?b[q+7]:0,range=range,length=length,hex=Hex(b,q+header,n-header)});
                            }
                        }else if(type==0x0204||type==0x00d6){
                            throw new InvalidDataException("Unsupported BIFF cell/string record: "+type.ToString("X4",CultureInfo.InvariantCulture));
                        }
                    }
                    Need(eof,"Worksheet EOF missing.");
                    LinkGroups(s.name,links,groups);
                }
                return fields.ToArray();
            }
        }
        public static LegacyWorkbookObservation Observe(byte[] bytes,int maxBytes,int maxFields,CancellationToken token){
            Need(bytes!=null&&bytes.Length<=maxBytes&&maxFields>0,"XLS capture or budget unavailable.");
            token.ThrowIfCancellationRequested();
            byte[] stream=new Compound(bytes,maxBytes,token).Workbook();
            return new LegacyWorkbookObservation{Fields=new Reader(stream,maxFields,token).Read(),StreamHash=ZipIntegrity.Sha256(stream)};
        }
    }
}
