// Text evidence candidate v1. No filesystem access or external dependencies.
using System;
using System.Collections.Generic;
using System.Text;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class TextEvidence {
        public string EncodingName { get; internal set; }
        public bool HasBom { get; internal set; }
        public string Text { get; internal set; }
    }
    public sealed class TextSpan {
        // UTF-16 offsets into the original row, never split surrogate pairs.
        public int Start { get; internal set; }
        public int Length { get; internal set; }
    }
    public sealed class DiffRow {
        public TextSpan[] ChangedSpans { get; internal set; }
        public int? AlignedLine { get; internal set; }
        public string InlineStatus { get; internal set; }
        public bool EolOnly { get; internal set; }
        public string Kind { get; internal set; }
        public int? LineA { get; internal set; }
        public int? LineB { get; internal set; }
        public string Text { get; internal set; }
    }
    public sealed class DiffResult {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public DiffRow[] Rows { get; internal set; }
        public string InlineStatus { get; internal set; }
        public string InlineDiagnostic { get; internal set; }
    }
    // Presentation-only index; no changes to rows, alignment or captured text.
    public sealed class DiffContextEntry {
        public string kind {get;internal set;}
        public int start {get;internal set;}
        public int count {get;internal set;}
    }
    public static class DiffContextProjection {
        public static DiffContextEntry[] Build(string[] kinds,int context) {
            if(kinds==null||context<0||context>100)throw new ArgumentException("Invalid context projection.");
            var rows=new List<DiffContextEntry>();
            int i=0;
            while(i<kinds.Length){
                if(kinds[i]!="Equal"){
                    rows.Add(new DiffContextEntry{kind="Row",start=i,count=1});i++;continue;
                }
                int start=i;
                while(i<kinds.Length&&kinds[i]=="Equal")i++;
                int end=i;
                int leading=start>0?Math.Min(context,end-start):0;
                int trailing=end<kinds.Length?Math.Min(context,end-start-leading):0;
                for(int j=start;j<start+leading;j++)rows.Add(new DiffContextEntry{kind="Row",start=j,count=1});
                int hidden=end-start-leading-trailing;
                if(hidden>0)rows.Add(new DiffContextEntry{kind="Context",start=start+leading,count=hidden});
                for(int j=end-trailing;j<end;j++)rows.Add(new DiffContextEntry{kind="Row",start=j,count=1});
            }
            return rows.ToArray();
        }
    }
    // Presentation-only compact layout: coordinates and flags, not text.
    public sealed class DiffLayoutIndex {
        private readonly int[] starts;
        private readonly byte[] flags;
        public int OriginalTotal {get;private set;}
        public int Count {get{return starts.Length;}}
        internal DiffLayoutIndex(int[] s,byte[] f,int total){starts=s;flags=f;OriginalTotal=total;}
        public DiffContextEntry Get(int i){
            if(i<0||i>=Count)throw new ArgumentOutOfRangeException("i");
            int end=i+1<Count?starts[i+1]:OriginalTotal;
            return new DiffContextEntry{kind=flags[i]==1?"Context":flags[i]==3?"Aligned":"Row",start=starts[i],count=end-starts[i]};
        }
        public int Find(int original){
            if(original<0||original>=OriginalTotal)return -1;
            int i=Array.BinarySearch(starts,original);
            return i>=0?i:(~i)-1;
        }
        public int NextChanged(int original,bool previous,CancellationToken token){
            int current=Find(original);
            for(int i=previous?current-1:current+1;i>=0&&i<Count;i+=previous?-1:1){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                if(flags[i]>=2)return starts[i];
            }
            return -1;
        }
    }
    public sealed class DiffLayoutBuilder {
        private readonly bool fold,split;
        private readonly int context,expected;
        private readonly List<int> starts=new List<int>();
        private readonly List<byte> flags=new List<byte>();
        private int total,equalStart=-1,pending=-1,pendingA,pendingB,pendingAligned;
        private string pendingKind;
        private bool pendingComplete,finished;
        public DiffLayoutBuilder(int expected,bool fold,bool split,int context){
            if(expected<0||context<0||context>100)throw new ArgumentOutOfRangeException();
            this.expected=expected;this.fold=fold;this.split=split;this.context=context;
        }
        private void Emit(int index,byte flag){
            if(starts.Count>0&&index<=starts[starts.Count-1])throw new InvalidOperationException("Diff projection order.");
            starts.Add(index);flags.Add(flag);
        }
        private void FlushPending(){
            if(pending>=0){Emit(pending,2);pending=-1;pendingKind=null;}
        }
        private void FlushEqual(int end,bool hasNext){
            if(equalStart<0)return;
            int start=equalStart,leading=start>0?Math.Min(context,end-start):0;
            int trailing=hasNext?Math.Min(context,end-start-leading):0;
            for(int i=start;i<start+leading;i++)Emit(i,0);
            if(end-start-leading-trailing>0)Emit(start+leading,1);
            for(int i=end-trailing;i<end;i++)Emit(i,0);
            equalStart=-1;
        }
        internal static bool AdjacentPair(string first,int firstA,int firstB,int firstAligned,bool firstComplete,
            string next,int nextA,int nextB,int nextAligned,bool nextComplete){
            return firstComplete&&nextComplete&&firstAligned>0&&nextAligned>0&&
                ((first=="Remove"&&next=="Add"&&firstAligned==nextB&&nextAligned==firstA)||
                 (first=="Add"&&next=="Remove"&&firstAligned==nextA&&nextAligned==firstB));
        }
        public void Add(string kind,int lineA,int lineB,int aligned,bool complete){
            if(finished||total>=expected)throw new InvalidOperationException("Diff projection cardinality.");
            int index=total++;
            if(kind=="Equal"){
                FlushPending();
                if(fold){if(equalStart<0)equalStart=index;}else Emit(index,0);
                return;
            }
            FlushEqual(index,true);
            if(!split){Emit(index,2);return;}
            if(pending>=0){
                bool pair=AdjacentPair(pendingKind,pendingA,pendingB,pendingAligned,pendingComplete,kind,lineA,lineB,aligned,complete);
                if(pair){Emit(pending,3);pending=-1;pendingKind=null;return;}
                FlushPending();
            }
            pending=index;pendingKind=kind;pendingA=lineA;pendingB=lineB;pendingAligned=aligned;pendingComplete=complete;
        }
        public DiffLayoutIndex Finish(){
            if(finished||total!=expected)throw new InvalidOperationException("Diff projection cardinality.");
            FlushPending();FlushEqual(total,false);finished=true;
            if(total>0&&(starts.Count==0||starts[0]!=0))throw new InvalidOperationException("Diff projection coverage.");
            return new DiffLayoutIndex(starts.ToArray(),flags.ToArray(),total);
        }
    }
    // Navigation-only metadata, one byte per canonical row; no literal content.
    // Unsupported row shapes fall back to the authenticated page reader.
    public sealed class DiffNavigationBuilder {
        private readonly byte[] flags;
        private int index,a,b;
        private DiffRow previous;
        private bool valid=true,finished;
        public DiffNavigationBuilder(int count){
            if(count<1||count>2000000)throw new ArgumentOutOfRangeException("count");
            flags=new byte[count];
        }
        public void AddPage(DiffRow[] rows,CancellationToken token){
            if(finished||rows==null||rows.Length>flags.Length-index)throw new InvalidOperationException("Diff navigation cardinality.");
            foreach(var row in rows){
                if((index&1023)==0)token.ThrowIfCancellationRequested();
                if(!valid){index++;continue;}
                if(row==null){valid=false;index++;continue;}
                byte kind=row.Kind=="Equal"?(byte)0:row.Kind=="Remove"?(byte)1:row.Kind=="Add"?(byte)2:(byte)255;
                int la=kind==2?0:++a,lb=kind==1?0:++b;
                if(kind==255||row.LineA.GetValueOrDefault()!=la||row.LineB.GetValueOrDefault()!=lb){
                    valid=false;index++;continue;
                }
                flags[index]=kind;
                if(kind!=0&&previous!=null&&DiffLayoutBuilder.AdjacentPair(previous.Kind,
                    previous.LineA.GetValueOrDefault(),previous.LineB.GetValueOrDefault(),previous.AlignedLine.GetValueOrDefault(),previous.InlineStatus=="Complete",
                    row.Kind,la,lb,row.AlignedLine.GetValueOrDefault(),row.InlineStatus=="Complete")){
                    flags[index-1]|=4;flags[index]|=8;previous=null;
                }else previous=kind==0?null:row;
                index++;
            }
        }
        public byte[] Finish(){
            if(finished||index!=flags.Length)throw new InvalidOperationException("Diff navigation cardinality.");
            finished=true;previous=null;return valid?flags:null;
        }
        internal static void Validate(byte[] data,int count,CancellationToken token){
            if(data==null)return;
            if(data.Length!=count||count<1||count>2000000)throw new InvalidOperationException("Diff navigation length.");
            for(int i=0;i<count;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                byte x=data[i];int kind=x&3,mark=x&12;
                if(kind>2||(x&240)!=0||mark==12||(kind==0&&mark!=0))throw new InvalidOperationException("Diff navigation flag.");
                if((mark==4&&(i+1>=count||(data[i+1]&12)!=8||(data[i+1]&3)!=3-kind))||
                   (mark==8&&(i==0||(data[i-1]&12)!=4||(data[i-1]&3)!=3-kind)))
                    throw new InvalidOperationException("Diff navigation pair.");
            }
        }
        internal static DiffLayoutIndex Build(byte[] data,bool fold,bool split,int context,CancellationToken token){
            Validate(data,data.Length,token);
            var builder=new DiffLayoutBuilder(data.Length,fold,split,context);
            int a=0,b=0;
            for(int i=0;i<data.Length;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                int kind=data[i]&3,mark=data[i]&12;
                int la=kind==2?0:++a,lb=kind==1?0:++b;
                int aligned=mark==0?0:kind==1?b+(mark==4?1:0):a+(mark==4?1:0);
                builder.Add(kind==0?"Equal":kind==1?"Remove":"Add",la,lb,aligned,mark!=0);
            }
            return builder.Finish();
        }
    }
    // Compact alignment candidate: original strings plus line-end offsets
    // and coordinate runs. No per-line string/row graph for equal regions.
    // This is an alignment proof, not yet a certified inline diff or wire.
    public sealed class CompactDiffRun {
        public string Kind {get;internal set;}
        public int StartA {get;internal set;}
        public int StartB {get;internal set;}
        public int Count {get;internal set;}
        internal long Offset;
    }
    public sealed class CompactTextAlignment {
        private readonly string a,b;
        private readonly int[] endsA,endsB;
        private readonly CompactDiffRun[] runs;
        public string Status {get;internal set;}
        public string Diagnostic {get;internal set;}
        public int LinesA {get;internal set;}
        public int LinesB {get;internal set;}
        public long RowCount {get;internal set;}
        public long ChangedRows {get;internal set;}
        public int RunCount {get{return runs==null?0:runs.Length;}}
        public bool EvidenceReady {get;internal set;}
        public int ContextOverflowRows {get;internal set;}
        public string InlineStatus {get;internal set;}
        public string InlineDiagnostic {get;internal set;}
        public int Count {get{return checked((int)RowCount);}}
        internal DiffRow[] EvidenceMiddle;
        internal bool TerminalFailure;
        internal long EvidenceMiddleOffset;
        public long IndexBytes {get;internal set;}
        internal CompactTextAlignment(){}
        internal CompactTextAlignment(string a,string b,int[] ea,int[] eb,CompactDiffRun[] r){
            this.a=a;this.b=b;endsA=ea;endsB=eb;runs=r;
        }
        internal static int Start(int[] ends,int i){return i==0?0:ends[i-1];}
        internal static string Line(string text,int[] ends,int i){
            int start=Start(ends,i);return text.Substring(start,ends[i]-start);
        }
        public DiffRow[] ReadPage(long offset,int limit,CancellationToken token){
            if(Status!="Aligned")throw new InvalidOperationException("Compact alignment not established.");
            if(offset<0||offset>RowCount||limit<1||limit>500)throw new ArgumentOutOfRangeException();
            int length=(int)Math.Min(limit,RowCount-offset);
            var result=new DiffRow[length];
            int lo=0,hi=runs.Length;
            while(lo<hi){
                int mid=lo+(hi-lo)/2;
                if(runs[mid].Offset+runs[mid].Count<=offset)lo=mid+1;else hi=mid;
            }
            int index=lo;
            for(int i=0;i<length;i++){
                token.ThrowIfCancellationRequested();
                long pos=offset+i;
                while(pos>=runs[index].Offset+runs[index].Count)index++;
                CompactDiffRun r=runs[index];int k=(int)(pos-r.Offset);
                int? la=r.Kind=="Add"?(int?)null:r.StartA+k+1;
                int? lb=r.Kind=="Remove"?(int?)null:r.StartB+k+1;
                DiffRow source=null;
                if(EvidenceReady && EvidenceMiddle!=null && pos>=EvidenceMiddleOffset &&
                   pos-EvidenceMiddleOffset<EvidenceMiddle.Length)
                    source=EvidenceMiddle[(int)(pos-EvidenceMiddleOffset)];
                if(source!=null){
                    TextSpan[] spans=null;
                    if(source.ChangedSpans!=null){
                        spans=new TextSpan[source.ChangedSpans.Length];
                        for(int j=0;j<spans.Length;j++)spans[j]=new TextSpan{Start=source.ChangedSpans[j].Start,Length=source.ChangedSpans[j].Length};
                    }
                    result[i]=new DiffRow{Kind=source.Kind,LineA=source.LineA,LineB=source.LineB,
                        Text=source.Text,AlignedLine=source.AlignedLine,EolOnly=source.EolOnly,
                        ChangedSpans=spans,InlineStatus=source.InlineStatus};
                    continue;
                }
                string text=la.HasValue?Line(a,endsA,la.Value-1):Line(b,endsB,lb.Value-1);
                result[i]=new DiffRow{Kind=r.Kind,LineA=la,LineB=lb,Text=text,
                    ChangedSpans=EvidenceReady?null:new TextSpan[0],
                    InlineStatus=EvidenceReady?(r.Kind=="Equal"?null:"WholeLine"):"NotEstablished"};
            }
            return result;
        }
    }
    public static class ExactText {
        // BOM-free input uses the explicit strict UTF-8 policy, not encoding inference.
        public static TextEvidence Decode(byte[] bytes, int maxBytes) {
            return Decode(bytes,maxBytes,CancellationToken.None);
        }
        public static TextEvidence Decode(byte[] bytes, int maxBytes,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if (bytes == null) throw new ArgumentNullException("bytes");
            if (maxBytes < 1 || bytes.Length > maxBytes)
                throw new InvalidOperationException("Text byte limit exceeded.");
            Encoding enc = new UTF8Encoding(false, true);
            string name = "UTF-8";
            int offset = 0;
            if (Starts(bytes, 0x00, 0x00, 0xFE, 0xFF)) {
                enc = new UTF32Encoding(true, false, true); name = "UTF-32BE"; offset = 4;
            } else if (Starts(bytes, 0xFF, 0xFE, 0x00, 0x00)) {
                enc = new UTF32Encoding(false, false, true); name = "UTF-32LE"; offset = 4;
            } else if (Starts(bytes, 0xEF, 0xBB, 0xBF)) {
                offset = 3;
            } else if (Starts(bytes, 0xFE, 0xFF)) {
                enc = new UnicodeEncoding(true, false, true); name = "UTF-16BE"; offset = 2;
            } else if (Starts(bytes, 0xFF, 0xFE)) {
                enc = new UnicodeEncoding(false, false, true); name = "UTF-16LE"; offset = 2;
            }
            string value = enc.GetString(bytes, offset, bytes.Length - offset);
            // Preserve the original strict round-trip proof without allocating
            // another full-size encoded document. Bound temporary bytes and
            // never split a UTF-16 surrogate pair at a chunk boundary.
            const int chunk=16384;
            byte[] roundtrip=new byte[enc.GetMaxByteCount(Math.Min(chunk,value.Length))];
            int pos=offset;
            for(int i=0;i<value.Length;) {
                token.ThrowIfCancellationRequested();
                int count=Math.Min(chunk,value.Length-i);
                if(i+count<value.Length && Char.IsHighSurrogate(value[i+count-1]))count--;
                for(int j=i;j<i+count;j++){
                    char c=value[j];
                    if(char.IsControl(c)&&c!='\r'&&c!='\n'&&c!='\t')
                        throw new InvalidOperationException("Unsupported control character; textual interpretation inconclusive.");
                }
                int written=enc.GetBytes(value,i,count,roundtrip,0);
                if(written>bytes.Length-pos)throw new InvalidOperationException("Encoding round-trip mismatch.");
                for(int j=0;j<written;j++)
                    if(roundtrip[j]!=bytes[pos+j])throw new InvalidOperationException("Encoding round-trip mismatch.");
                pos+=written;i+=count;
            }
            if(pos!=bytes.Length)throw new InvalidOperationException("Encoding round-trip mismatch.");
            return new TextEvidence { EncodingName = name, HasBom = offset != 0, Text = value };
        }
        private static bool Starts(byte[] bytes, params byte[] prefix) {
            if (bytes.Length < prefix.Length) return false;
            for (int i = 0; i < prefix.Length; i++) if (bytes[i] != prefix[i]) return false;
            return true;
        }
        public static string[] Lines(string text, int maxLines) {
            return Lines(text,maxLines,CancellationToken.None);
        }
        public static string[] Lines(string text, int maxLines,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if (text == null) throw new ArgumentNullException("text");
            if (maxLines < 1) throw new ArgumentOutOfRangeException("maxLines");
            List<string> lines = new List<string>();
            int start = 0;
            for (int i = 0; i < text.Length; i++) {
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                if (text[i] != '\r' && text[i] != '\n') continue;
                if (text[i] == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                if (lines.Count == maxLines) throw new InvalidOperationException("Line limit exceeded. Observed at least="+((long)maxLines+1)+"; Limit="+maxLines+".");
                lines.Add(text.Substring(start, i + 1 - start));
                start = i + 1;
            }
            if (start < text.Length) {
                if (lines.Count == maxLines) throw new InvalidOperationException("Line limit exceeded. Observed at least="+((long)maxLines+1)+"; Limit="+maxLines+".");
                lines.Add(text.Substring(start));
            }
            return lines.ToArray();
        }
        // The cardinality preflight makes an exactly sized array possible.
        // Reuse short repeated literal units within this pair only. Bounded
        // dictionary; no global interning or source retention across tasks.
        private static string[] LinesKnownCount(string text,int count,Dictionary<string,string> pool,CancellationToken token){
            var result=new string[count];int at=0,start=0;
            for(int i=0;i<text.Length;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                if(text[i]!='\r'&&text[i]!='\n')continue;
                if(text[i]=='\r'&&i+1<text.Length&&text[i+1]=='\n')i++;
                result[at++]=PoolLine(text.Substring(start,i+1-start),pool);start=i+1;
            }
            if(start<text.Length)result[at++]=PoolLine(text.Substring(start),pool);
            if(at!=count)throw new InvalidOperationException("Line preflight cardinality invariant failed.");
            return result;
        }
        private static string PoolLine(string value,Dictionary<string,string> pool){
            if(pool==null||value.Length>128)return value;
            string known;if(pool.TryGetValue(value,out known))return known;
            if(pool.Count<8192)pool.Add(value,value);
            return value;
        }
        // Count the identical literal line units without allocating substrings.
        public static int CountLines(string text,int maxLines,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(text==null)throw new ArgumentNullException("text");
            if(maxLines<1)throw new ArgumentOutOfRangeException("maxLines");
            int count=0,start=0;
            for(int i=0;i<text.Length;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                if(text[i]!='\r'&&text[i]!='\n')continue;
                if(text[i]=='\r'&&i+1<text.Length&&text[i+1]=='\n')i++;
                if(count==maxLines)throw new InvalidOperationException("Line limit exceeded. Observed at least="+((long)maxLines+1)+"; Limit="+maxLines+".");
                count++;start=i+1;
            }
            if(start<text.Length){
                if(count==maxLines)throw new InvalidOperationException("Line limit exceeded. Observed at least="+((long)maxLines+1)+"; Limit="+maxLines+".");
                count++;
            }
            return count;
        }
        // Independent original side, never an edit or alignment.
        public static DiffRow[] ProjectLiteral(string text,string side,int maxLines) {
            if(side!="A"&&side!="B")throw new ArgumentException("Literal side required.");
            string[] lines=Lines(text,maxLines);
            var rows=new DiffRow[lines.Length];
            var empty=new TextSpan[0];
            for(int i=0;i<lines.Length;i++)
                rows[i]=new DiffRow{Kind="Literal"+side,LineA=side=="A"?(int?)(i+1):null,LineB=side=="B"?(int?)(i+1):null,
                    Text=lines[i],ChangedSpans=empty,InlineStatus="NotApplicable"};
            return rows;
        }
        // Unilateral preview is a projection, not a pairwise alignment.
        public static DiffRow[] ProjectExclusive(string text,string side,int maxLines) {
            if(side!="A" && side!="B") throw new ArgumentException("Exclusive side required.");
            string[] lines=Lines(text,maxLines);
            var rows=new DiffRow[lines.Length];
            for(int i=0;i<lines.Length;i++) {
                rows[i]=side=="A"?Del(lines,i):Add(lines,i);
                rows[i].InlineStatus="WholeLine";
            }
            return rows;
        }
        private static bool Eq(string a, string b) { return String.Equals(a,b,StringComparison.Ordinal); }
        private static DiffRow Same(string[] a,int i,int j) {
            return new DiffRow { Kind="Equal", LineA=i+1, LineB=j+1, Text=a[i] };
        }
        private static DiffRow Del(string[] a,int i) {
            return new DiffRow { Kind="Remove", LineA=i+1, Text=a[i] };
        }
        private static DiffRow Add(string[] b,int j) {
            return new DiffRow { Kind="Add", LineB=j+1, Text=b[j] };
        }
        private static DiffResult Partial(string reason) {
            return new DiffResult { Status="Inconclusive", Diagnostic=reason, Rows=new DiffRow[0] };
        }
        // Compact Myers trace: only the reachable parity diagonals are retained.
        // Budget includes trace slots and attempted snake comparisons. An exhausted
        // budget yields no partial script. The caller verifies both reconstructions.
        private static int At(int[] layer,int d,int k) {
            if(k < -d || k > d || ((k+d)&1)!=0) return -1;
            return layer[(k+d)/2];
        }
        private static bool Myers(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token) {
            var trace=new List<int[]>();
            long used=0;
            int end=-1;
            for(int d=0;d<=(long)n+m;d++) {
                token.ThrowIfCancellationRequested();
                if((long)d+1>budget-used) return false;
                used+=(long)d+1;
                int[] layer=new int[d+1];
                int[] prev=d==0?null:trace[d-1];
                for(int k=-d;k<=d;k+=2) {
                    if(((k+d)&255)==0)token.ThrowIfCancellationRequested();
                    int x;
                    if(d==0) x=0;
                    else if(k==-d || (k!=d && At(prev,d-1,k-1)<At(prev,d-1,k+1)))
                        x=At(prev,d-1,k+1);
                    else x=At(prev,d-1,k-1)+1;
                    int y=x-k;
                    while(x>=0 && y>=0 && x<n && y<m) {
                        if(++used>budget) return false;
                        if((used&4095)==0)token.ThrowIfCancellationRequested();
                        if(!Eq(a[start+x],b[start+y])) break;
                        x++; y++;
                    }
                    layer[(k+d)/2]=x;
                    if(x==n && y==m) { end=d; break; }
                }
                trace.Add(layer);
                if(end>=0) break;
            }
            if(end<0) return false;
            var reverse=new List<DiffRow>();
            int ix=n,iy=m;
            for(int d=end;d>0;d--) {
                token.ThrowIfCancellationRequested();
                int k=ix-iy;
                int[] prev=trace[d-1];
                int pk=(k==-d || (k!=d && At(prev,d-1,k-1)<At(prev,d-1,k+1)))?k+1:k-1;
                int px=At(prev,d-1,pk),py=px-pk;
                if(px<0 || py<0 || px>ix || py>iy) return false;
                while(ix>px && iy>py) { ix--; iy--; reverse.Add(Same(a,start+ix,start+iy)); }
                if(ix==px && iy==py+1) { iy--; reverse.Add(Add(b,start+iy)); }
                else if(iy==py && ix==px+1) { ix--; reverse.Add(Del(a,start+ix)); }
                else return false;
            }
            while(ix>0 && iy>0) { ix--; iy--; reverse.Add(Same(a,start+ix,start+iy)); }
            if(ix!=0 || iy!=0) return false;
            reverse.Reverse(); rows.AddRange(reverse); return true;
        }
        // Exact fast path only when no ordinal line matches exist in the middle.
        private static bool Disjoint(string[] a,string[] b,int start,int n,int m,long budget,CancellationToken token) {
            if((long)n+m>budget)return false;
            var values=new HashSet<string>(StringComparer.Ordinal);
            string[] small=n<=m?a:b,large=n<=m?b:a;
            int ns=Math.Min(n,m),nl=Math.Max(n,m);
            for(int i=0;i<ns;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();values.Add(small[start+i]);}
            for(int j=0;j<nl;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();if(values.Contains(large[start+j]))return false;}
            return true;
        }
        // A full subsequence of the shorter middle proves the maximum possible
        // LCS cardinality. First prove it without allocating any rows; only
        // then emit a deterministic, literal reconstruction.
        private static bool Subsequence(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token) {
            if(n==m || 2L*(n+m)>budget)return false;
            bool aShort=n<m;
            string[] shorter=aShort?a:b,longer=aShort?b:a;
            int ns=aShort?n:m,nl=aShort?m:n;
            int i=0;
            for(int j=0;j<nl && i<ns;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                if(Eq(shorter[start+i],longer[start+j]))i++;
            }
            if(i!=ns)return false;
            i=0;
            for(int j=0;j<nl;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                if(i<ns && Eq(shorter[start+i],longer[start+j])){
                    rows.Add(aShort?Same(a,start+i,start+j):Same(a,start+j,start+i));i++;
                }else rows.Add(aShort?Add(b,start+j):Del(a,start+j));
            }
            return true;
        }
        // Exact linear fast path: when all possible matches can be achieved in
        // ordinal order, the multiset intersection is a proven LCS upper bound.
        // Never publish a heuristic or incomplete alignment.
        private static bool OrderedIntersection(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token) {
            var matches=new List<int>();
            if(!OrderedIntersectionMatches(a,b,start,n,m,budget,matches,token))return false;
            EmitMatches(a,b,start,n,m,matches,null,rows,token);
            return true;
        }
        // Shared proof for materialized and compact evidence. Retain only
        // coordinates until the multiset upper bound has been attained.
        private static bool OrderedIntersectionMatches(string[] a,string[] b,int start,int n,int m,long budget,List<int> matches,CancellationToken token){
            if(5L*((long)n+m)>budget)return false;
            var counts=new Dictionary<string,int>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();int k;counts.TryGetValue(a[start+i],out k);counts[a[start+i]]=k+1;}
            var common=new HashSet<string>(StringComparer.Ordinal);int upper=0;
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                int k;if(counts.TryGetValue(b[start+j],out k)&&k>0){upper++;common.Add(b[start+j]);counts[b[start+j]]=k-1;}
            }
            int x=0,y=0,matched=0;
            while(x<n&&y<m){
                if(((x+y)&1023)==0)token.ThrowIfCancellationRequested();
                if(Eq(a[start+x],b[start+y])){
                    matches.Add(start+x++);matches.Add(start+y++);matched++;
                }else if(!common.Contains(a[start+x]))x++;
                else if(!common.Contains(b[start+y]))y++;
                else{matches.Clear();return false;}
            }
            if(matched!=upper){matches.Clear();return false;}
            return true;
        }
        // Exact sparse-match LCS: descending positions for each A item reduce
        // all ordinal matches to an increasing subsequence in B. Abort before
        // publishing any rows if the work/trace budget is exhausted.
        struct MatchNode {public int X,Y,Previous;}
        private static bool SparseLcs(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token){
            if((long)n+m>budget)return false;
            long used=(long)n+m;
            var positions=new Dictionary<string,List<int>>(StringComparer.Ordinal);
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                List<int> list;if(!positions.TryGetValue(b[start+j],out list)){list=new List<int>();positions.Add(b[start+j],list);}list.Add(j);
            }
            var tails=new List<int>();var tailNodes=new List<int>();var trace=new List<MatchNode>();
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                List<int> list;if(!positions.TryGetValue(a[start+i],out list))continue;
                for(int k=list.Count-1;k>=0;k--){
                    if(++used>budget)return false;if((used&1023)==0)token.ThrowIfCancellationRequested();
                    int y=list[k],lo=0,hi=tails.Count;
                    while(lo<hi){if(++used>budget)return false;int mid=lo+(hi-lo)/2;if(tails[mid]<y)lo=mid+1;else hi=mid;}
                    if(lo<tails.Count&&tails[lo]==y)continue;
                    int prev=lo==0?-1:tailNodes[lo-1];
                    if(trace.Count>=Math.Min(budget,1000000L))return false;
                    int node=trace.Count;trace.Add(new MatchNode{X=i,Y=y,Previous=prev});
                    if(lo==tails.Count){tails.Add(y);tailNodes.Add(node);}else{tails[lo]=y;tailNodes[lo]=node;}
                }
            }
            var matches=new List<MatchNode>();
            for(int k=tailNodes.Count==0?-1:tailNodes[tailNodes.Count-1];k>=0;k=trace[k].Previous){token.ThrowIfCancellationRequested();matches.Add(trace[k]);}
            matches.Reverse();int x=0,z=0;
            foreach(var match in matches){
                token.ThrowIfCancellationRequested();
                while(x<match.X){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,start+x++));}
                while(z<match.Y){if((z&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,start+z++));}
                rows.Add(Same(a,start+x++,start+z++));
            }
            while(x<n){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,start+x++));}
            while(z<m){if((z&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,start+z++));}
            return true;
        }
        // Last exact fallback for dense repetition of a single common unit.
        // If there is only one shared value, min(countA,countB) is the
        // optimal LCS length, regardless of the surrounding unmatched units.
        // Prove uniqueness before emitting; existing successful paths retain
        // their tie-breaking and wire output.
        private static bool SingleSharedValue(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token){
            if(3L*(n+m)>budget)return false;
            var values=new HashSet<string>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();values.Add(a[start+i]);}
            string shared=null;
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                string value=b[start+j];
                if(!values.Contains(value))continue;
                if(shared==null)shared=value;
                else if(!Eq(shared,value))return false;
            }
            if(shared==null)return false;
            int x=0,y=0;
            while(x<n&&y<m){
                token.ThrowIfCancellationRequested();
                if(!Eq(a[start+x],shared)){rows.Add(Del(a,start+x++));continue;}
                if(!Eq(b[start+y],shared)){rows.Add(Add(b,start+y++));continue;}
                rows.Add(Same(a,start+x++,start+y++));
            }
            while(x<n){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,start+x++));}
            while(y<m){if((y&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,start+y++));}
            return true;
        }
        // Multiple repeated common values: prove that a monotone script
        // reaches the multiset upper bound. A surplus unit can be skipped;
        // if neither side can be skipped or the bound is not reached, decline.
        // Two passes prevent publication of a speculative script.
        private static bool SurplusIntersection(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token,bool preferB=false){
            if(5L*(n+m)>budget)return false;
            var ca=new Dictionary<string,int>(StringComparer.Ordinal);
            var cb=new Dictionary<string,int>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();int k;ca.TryGetValue(a[start+i],out k);ca[a[start+i]]=k+1;}
            for(int j=0;j<m;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();int k;cb.TryGetValue(b[start+j],out k);cb[b[start+j]]=k+1;}
            int upper=0;
            foreach(var kv in ca){token.ThrowIfCancellationRequested();int k;if(cb.TryGetValue(kv.Key,out k))upper+=Math.Min(kv.Value,k);}
            if(upper==0)return false;
            var matches=new List<int>();
            int x=0,y=0;
            while(x<n&&y<m){
                if(((x+y)&1023)==0)token.ThrowIfCancellationRequested();
                string av=a[start+x],bv=b[start+y];
                if(Eq(av,bv)){
                    matches.Add(x);matches.Add(y);
                    ca[av]--;cb[bv]--;x++;y++;
                }else{
                    int otherA,otherB;cb.TryGetValue(av,out otherA);ca.TryGetValue(bv,out otherB);
                    if(preferB&&cb[bv]>otherB){cb[bv]--;y++;}
                    else if(ca[av]>otherA){ca[av]--;x++;}
                    else if(cb[bv]>otherB){cb[bv]--;y++;}
                    else return false;
                }
            }
            if(matches.Count/2!=upper)return false;
            x=0;y=0;
            for(int k=0;k<matches.Count;k+=2){
                token.ThrowIfCancellationRequested();
                while(x<matches[k]){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,start+x++));}
                while(y<matches[k+1]){if((y&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,start+y++));}
                rows.Add(Same(a,start+x++,start+y++));
            }
            while(x<n){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,start+x++));}
            while(y<m){if((y&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,start+y++));}
            return true;
        }
        // Exact weighted increasing subsequence for a special dense case:
        // each shared literal occurs in exactly one contiguous run per side.
        // Any LCS selects shared runs in monotone order, and a selected run
        // contributes at most min(countA,countB). Every such optimum is attainable.
        // Repeated noncontiguous shared values decline this path, never guess.
        private sealed class LiteralRun {
            public int Start,Count,Ordinal;
            public bool Repeated;
        }
        private static bool WeightedRunLcs(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token){
            long used=0;
            var left=new Dictionary<string,LiteralRun>(StringComparer.Ordinal);
            var right=new Dictionary<string,LiteralRun>(StringComparer.Ordinal);
            var ordered=new List<LiteralRun>();
            var rightMatches=new List<LiteralRun>();
            int ordinal=0;
            for(int side=0;side<2;side++){
                string[] input=side==0?a:b;int length=side==0?n:m;
                var map=side==0?left:right;
                for(int i=0;i<length;){
                    token.ThrowIfCancellationRequested();
                    int begin=i;string key=input[start+i++];
                    if(++used>budget)return false;
                    while(i<length){
                        if(++used>budget)return false;
                        if((i&1023)==0)token.ThrowIfCancellationRequested();
                        if(!Eq(input[start+i],key))break;
                        i++;
                    }
                    if(side==1&&!left.ContainsKey(key))continue;
                    LiteralRun previous;
                    if(map.TryGetValue(key,out previous)){previous.Repeated=true;continue;}
                    if(map.Count>=131072)return false;
                    var run=new LiteralRun{Start=start+begin,Count=i-begin,Ordinal=side==0?0:++ordinal};
                    map.Add(key,run);
                    if(side==0)ordered.Add(run);
                }
            }
            var shared=new List<LiteralRun>();
            foreach(var l in ordered){
                token.ThrowIfCancellationRequested();
                if(++used>budget)return false;
                LiteralRun rr;
                if(!right.TryGetValue(a[l.Start],out rr))continue;
                if(l.Repeated||rr.Repeated)return false;
                shared.Add(l);rightMatches.Add(rr);
            }
            if(shared.Count==0)return false;
            int k=shared.Count;
            var weights=new int[k];var predecessors=new int[k];
            // Fenwick prefix maximum stores the best ending run (one-based).
            var best=new int[ordinal+1];
            int winner=0;
            for(int i=0;i<k;i++){
                token.ThrowIfCancellationRequested();
                int pos=rightMatches[i].Ordinal,prior=0;
                for(int j=pos-1;j>0;j-=j&-j){
                    if(++used>budget)return false;
                    int v=best[j];if(v!=0&&(prior==0||weights[v-1]>weights[prior-1]))prior=v;
                }
                predecessors[i]=prior;
                weights[i]=Math.Min(shared[i].Count,rightMatches[i].Count)+(prior==0?0:weights[prior-1]);
                for(int j=pos;j<=ordinal;j+=j&-j){
                    if(++used>budget)return false;
                    if(best[j]==0||weights[i]>weights[best[j]-1])best[j]=i+1;
                }
                if(winner==0||weights[i]>weights[winner-1])winner=i+1;
            }
            if((long)n+m>budget-used)return false;
            var selected=new List<int>();
            for(int i=winner;i!=0;i=predecessors[i-1]){token.ThrowIfCancellationRequested();selected.Add(i-1);}
            selected.Reverse();
            int x=start,y=start;
            foreach(int i in selected){
                var l=shared[i];var rr=rightMatches[i];int count=Math.Min(l.Count,rr.Count);
                while(x<l.Start){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,x++));}
                while(y<rr.Start){if((y&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,y++));}
                for(int j=0;j<count;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Same(a,x++,y++));}
            }
            while(x<start+n){if((x&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,x++));}
            while(y<start+m){if((y&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,y++));}
            return true;
        }
        // Exact bit-parallel LCS: sparse chains store only nonzero mask
        // words. The state recurrence and its carry/borrow still visit every
        // word; a missing mask word is exactly zero.
        private sealed class BitWork {
            public long Remaining,Required;
            public string Stop;
            public int MaskEntries,BlockA,BlockB;
            public BitWork(long budget){Remaining=budget;}
            public bool Spend(long units,string stage){
                if(units<0||units>Remaining){Stop=stage;Required=units;return false;}
                Remaining-=units;return true;
            }
            public string Describe(){
                return (Stop??"Unknown")+"; WorkRemaining="+Remaining+"; RequiredWork="+Required+
                    "; MaskEntries="+MaskEntries+"; BlockA="+BlockA+"; BlockB="+BlockB;
            }
        }
        // Score-only Hunt-Szymanski: the minimum ending B position for each
        // subsequence length is sufficient to recover ALL prefix scores.
        // Descending positions for one A row prevent reusing that row.
        private static int[] SparseScores(string[] a,int ai,int n,string[] b,int bi,int m,bool reverse,
            Dictionary<string,int> frequencies,BitWork work,CancellationToken token){
            if(!work.Spend((long)m+n+1,"SparseScorePreparationBudget"))return null;
            var positions=new Dictionary<string,List<int>>(StringComparer.Ordinal);
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                string key=b[reverse?bi+m-1-j:bi+j];
                if(!frequencies.ContainsKey(key))continue;
                List<int> list;
                if(!positions.TryGetValue(key,out list)){list=new List<int>();positions.Add(key,list);}
                list.Add(j);
            }
            int[] tails=new int[Math.Min(n,m)];int length=0;
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                List<int> list;
                if(!positions.TryGetValue(a[reverse?ai+n-1-i:ai+i],out list))continue;
                for(int k=list.Count-1;k>=0;k--){
                    if((k&1023)==0)token.ThrowIfCancellationRequested();
                    if(!work.Spend(1,"SparseScoreMatchBudget"))return null;
                    int value=list[k],lo=0,hi=length;
                    while(lo<hi){
                        if(!work.Spend(1,"SparseScoreSearchBudget"))return null;
                        int mid=lo+(hi-lo)/2;if(tails[mid]<value)lo=mid+1;else hi=mid;
                    }
                    tails[lo]=value;if(lo==length)length++;
                }
            }
            if(!work.Spend(m+1L,"SparseScoreOutputBudget"))return null;
            int[] scores=new int[m+1];int pos=0;
            for(int j=0;j<m;j++){
                if((j&4095)==0)token.ThrowIfCancellationRequested();
                if(pos<length&&tails[pos]==j)pos++;
                scores[j+1]=pos;
            }
            return scores;
        }
        private struct MaskWord {public int Word,Next;public ulong Bits;}
        private struct MaskChain {public int Head,Tail;}
        // One sparse literal mask builder for both exact score engines. A
        // non-null work object retains the original Hirschberg accounting;
        // the checkpoint caller has a separately bounded dimension/work gate.
        private static MaskWord[] BuildMasks(string[] b,int bi,int m,bool reverse,Dictionary<string,int> relevant,BitWork work,CancellationToken token,out Dictionary<string,MaskChain> masks){
            masks=new Dictionary<string,MaskChain>(StringComparer.Ordinal);
            var entries=new List<MaskWord>(Math.Min(m,65536));
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                string key=b[reverse?bi+m-1-j:bi+j];
                if(relevant!=null&&!relevant.ContainsKey(key))continue;
                MaskChain chain;bool exists=masks.TryGetValue(key,out chain);
                int word=j>>6;ulong bit=1UL<<(j&63);
                if(exists&&entries[chain.Tail].Word==word){
                    MaskWord last=entries[chain.Tail];last.Bits|=bit;entries[chain.Tail]=last;continue;
                }
                if(entries.Count>=1048576){
                    if(work!=null){work.Stop="SparseMaskEntryLimit";work.MaskEntries=entries.Count;}
                    return null;
                }
                if(work!=null&&!work.Spend(1,"MaskConstructionBudget")){work.MaskEntries=entries.Count;return null;}
                int index=entries.Count;
                entries.Add(new MaskWord{Word=word,Bits=bit,Next=-1});
                if(exists){
                    MaskWord last=entries[chain.Tail];last.Next=index;entries[chain.Tail]=last;chain.Tail=index;
                }else chain=new MaskChain{Head=index,Tail=index};
                masks[key]=chain;
            }
            if(work!=null)work.MaskEntries=entries.Count;
            return entries.ToArray();
        }
        private static int[] BitScores(string[] a,int ai,int n,string[] b,int bi,int m,bool reverse,BitWork work,CancellationToken token){
            int words=(m+63)/64;
            work.BlockA=n;work.BlockB=m;work.MaskEntries=0;
            if(!work.Spend(2L*n+2L*m+words+1,"ScorePreparationBudget"))return null;
            var relevant=new Dictionary<string,int>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                int count;string key=a[ai+i];relevant.TryGetValue(key,out count);relevant[key]=count+1;
            }
            // Count possible matches before allocating any masks. This scan
            // is charged separately; avoid it when the bit vector is short.
            if(words>=16&&work.Remaining>=m+1L){
                if(!work.Spend(m+1L,"ScoreProfileBudget"))return null;
                long pairs=0;var shared=new HashSet<string>(StringComparer.Ordinal);
                for(int j=0;j<m;j++){
                    if((j&1023)==0)token.ThrowIfCancellationRequested();
                    string key=b[bi+j];int count;
                    if(relevant.TryGetValue(key,out count)){pairs+=count;shared.Add(key);}
                }
                long matchable=0;
                foreach(string key in shared){token.ThrowIfCancellationRequested();matchable+=relevant[key];}
                if(pairs==0)return new int[m+1];
                int search=1;for(int k=Math.Min(n,m);k>0;k>>=1)search++;
                long sparseUpper=pairs*(search+1L)+n+2L*m+2;
                long bitLower=matchable*words;
                if(sparseUpper<bitLower&&sparseUpper<=work.Remaining)
                    return SparseScores(a,ai,n,b,bi,m,reverse,relevant,work,token);
            }
            Dictionary<string,MaskChain> masks;
            MaskWord[] entries=BuildMasks(b,bi,m,reverse,relevant,work,token,out masks);
            if(entries==null)return null;
            relevant=null;
            var state=new ulong[words];
            for(int i=0;i<n;i++){
                token.ThrowIfCancellationRequested();
                MaskChain chain;
                if(!masks.TryGetValue(a[reverse?ai+n-1-i:ai+i],out chain))continue;
                if(!work.Spend(words,"ScoreWordBudget"))return null;
                AdvanceBitScore(state,chain.Head,entries,words,token);
            }
            int[] scores=new int[m+1];
            for(int j=0;j<m;j++){
                if((j&4095)==0)token.ThrowIfCancellationRequested();
                scores[j+1]=scores[j]+(int)((state[j>>6]>>(j&63))&1UL);
            }
            return scores;
        }
        // Hirschberg reconstruction using the exact prefix score vectors.
        // No partial script escapes: accumulate only coordinates until success.
        private static bool BitMatches(string[] a,int ai,int n,string[] b,int bi,int m,BitWork work,List<int> matches,CancellationToken token){
            token.ThrowIfCancellationRequested();
            // Matching ends may be fixed in an optimal LCS. Apply this at
            // each split so equal local runs do not consume dense score work.
            int prefix=0,suffix=0;
            while(prefix<n&&prefix<m&&Eq(a[ai+prefix],b[bi+prefix])){
                if((prefix&1023)==0)token.ThrowIfCancellationRequested();
                if(!work.Spend(1,"EqualBoundaryBudget"))return false;
                matches.Add(ai+prefix);matches.Add(bi+prefix);prefix++;
            }
            while(suffix<n-prefix&&suffix<m-prefix&&Eq(a[ai+n-1-suffix],b[bi+m-1-suffix])){
                if((suffix&1023)==0)token.ThrowIfCancellationRequested();
                if(!work.Spend(1,"EqualBoundaryBudget"))return false;
                suffix++;
            }
            if(!BitMatchesMiddle(a,ai+prefix,n-prefix-suffix,b,bi+prefix,m-prefix-suffix,work,matches,token))return false;
            for(int i=suffix;i>0;i--){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                matches.Add(ai+n-i);matches.Add(bi+m-i);
            }
            return true;
        }
        private static bool BitMatchesMiddle(string[] a,int ai,int n,string[] b,int bi,int m,BitWork work,List<int> matches,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(n==0||m==0)return true;
            if(n==1){
                if(!work.Spend(m,"SingleRowBudget"))return false;
                for(int j=0;j<m;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();if(Eq(a[ai],b[bi+j])){matches.Add(ai);matches.Add(bi+j);break;}}
                return true;
            }
            if(m==1){
                if(!work.Spend(n,"SingleColumnBudget"))return false;
                for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();if(Eq(a[ai+i],b[bi])){matches.Add(ai+i);matches.Add(bi);break;}}
                return true;
            }
            int left=n/2;
            int[] forward=BitScores(a,ai,left,b,bi,m,false,work,token);
            if(forward==null)return false;
            int[] backward=BitScores(a,ai+left,n-left,b,bi,m,true,work,token);
            if(backward==null||!work.Spend(m+1L,"SplitSelectionBudget"))return false;
            int split=0,best=-1;
            for(int j=0;j<=m;j++){
                if((j&4095)==0)token.ThrowIfCancellationRequested();
                int score=forward[j]+backward[m-j];if(score>best){best=score;split=j;}
            }
            forward=null;backward=null;
            if(best==0)return true;
            int before=matches.Count;
            if(!BitMatches(a,ai,left,b,bi,split,work,matches,token)||
               !BitMatches(a,ai+left,n-left,b,bi+split,m-split,work,matches,token))return false;
            if((matches.Count-before)/2!=best)throw new InvalidOperationException("Bit-parallel LCS reconstruction invariant failed.");
            return true;
        }
        private static bool BitParallelLcs(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token,out string reason){
            var work=new BitWork(budget);reason=null;
            if(!work.Spend((long)n+m,"PreparationBudget")){reason=work.Describe();return false;}
            var matches=new List<int>();
            if(!BitMatches(a,start,n,b,start,m,work,matches,token)){reason=work.Describe();return false;}
            EmitMatches(a,b,start,n,m,matches,null,rows,token);
            return true;
        }
        // Exact fallback: remove only units that cannot match anywhere in
        // the opposite middle. A partition is permitted only if every possible
        // match on its left precedes every possible match on its right in B.
        // Thus no optimal script can gain a match by crossing a boundary.
        private sealed class MatchRange {public int First,Last,Count;}
        private sealed class SharedProjection {
            public string[] A,B;
            public List<int> MapA,MapB;
            public Dictionary<string,MatchRange> Ranges;
        }
        // One ordinal projection for all exact reduced engines. Missing
        // literals cannot match; maps keep original coordinates.
        private static SharedProjection ProjectShared(string[] a,string[] b,int start,int n,int m,CancellationToken token){
            var inA=new HashSet<string>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();inA.Add(a[start+i]);}
            var ranges=new Dictionary<string,MatchRange>(StringComparer.Ordinal);
            var bb=new List<string>();var mapB=new List<int>();
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                string value=b[start+j];if(!inA.Contains(value))continue;
                MatchRange r;
                if(!ranges.TryGetValue(value,out r)){r=new MatchRange{First=bb.Count};ranges.Add(value,r);}
                r.Last=bb.Count;r.Count++;bb.Add(value);mapB.Add(start+j);
            }
            inA=null;
            var aa=new List<string>();var mapA=new List<int>();
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                string value=a[start+i];if(!ranges.ContainsKey(value))continue;
                aa.Add(value);mapA.Add(start+i);
            }
            return new SharedProjection{A=aa.ToArray(),B=bb.ToArray(),MapA=mapA,MapB=mapB,Ranges=ranges};
        }
        // Emit the same deterministic literal reconstruction for direct and
        // projected match coordinates. Validate order and equality once here.
        // One coordinate walker for materialized rows and compact runs.
        // Every emitted match is checked against the original literal units.
        private static void VisitMatchRuns(string[] a,string[] b,int start,int n,int m,List<int> matches,SharedProjection projection,Action<string,int,int,int> emit,CancellationToken token){
            int ia=start,ib=start,k=0;
            if((matches.Count&1)!=0)throw new InvalidOperationException("Exact match cardinality invariant failed.");
            while(k<matches.Count){
                token.ThrowIfCancellationRequested();
                int ma=projection==null?matches[k]:projection.MapA[matches[k]];
                int mb=projection==null?matches[k+1]:projection.MapB[matches[k+1]];
                if(ma<ia||mb<ib||ma>=start+n||mb>=start+m)
                    throw new InvalidOperationException("Exact match coordinate invariant failed.");
                if(ma>ia){emit("Remove",ia,ib,ma-ia);ia=ma;}
                if(mb>ib){emit("Add",ia,ib,mb-ib);ib=mb;}
                int run=0;
                while(k<matches.Count){
                    if((run&1023)==0)token.ThrowIfCancellationRequested();
                    ma=projection==null?matches[k]:projection.MapA[matches[k]];
                    mb=projection==null?matches[k+1]:projection.MapB[matches[k+1]];
                    if(ma!=ia+run||mb!=ib+run)break;
                    if(ma>=start+n||mb>=start+m||!Eq(a[ma],b[mb]))
                        throw new InvalidOperationException("Exact match literal invariant failed.");
                    k+=2;run++;
                }
                if(run<1)throw new InvalidOperationException("Empty exact match run.");
                emit("Equal",ia,ib,run);ia+=run;ib+=run;
            }
            if(ia<start+n){emit("Remove",ia,ib,start+n-ia);ia=start+n;}
            if(ib<start+m){emit("Add",ia,ib,start+m-ib);ib=start+m;}
        }
        private static void EmitMatches(string[] a,string[] b,int start,int n,int m,List<int> matches,SharedProjection projection,List<DiffRow> rows,CancellationToken token){
            VisitMatchRuns(a,b,start,n,m,matches,projection,(kind,ia,ib,count)=>{
                for(int i=0;i<count;i++){
                    if((i&1023)==0)token.ThrowIfCancellationRequested();
                    rows.Add(kind=="Equal"?Same(a,ia+i,ib+i):kind=="Remove"?Del(a,ia+i):Add(b,ib+i));
                }
            },token);
        }
        private static bool PartitionedLcs(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token,out string reason){
            var work=new BitWork(budget);reason="PreparationBudget";
            if(!work.Spend(6L*(n+m),"PreparationBudget")){reason=work.Describe();return false;}
            SharedProjection projection=ProjectShared(a,b,start,n,m,token);
            string[] x=projection.A,y=projection.B;
            var ranges=projection.Ranges;
            int na=x.Length,nb=y.Length;
            if(na==n&&nb==m&&ranges.Count==1){reason="NoReduction";return false;}
            int[] suffixMin=new int[na+1];suffixMin[na]=nb;
            for(int i=na-1;i>=0;i--){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                suffixMin[i]=Math.Min(suffixMin[i+1],ranges[x[i]].First);
            }
            int leftA=0,leftB=0,maxB=-1,blocks=0;
            var matches=new List<int>();
            for(int i=0;i<na;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                maxB=Math.Max(maxB,ranges[x[i]].Last);
                if(maxB>=suffixMin[i+1])continue;
                int endB=maxB+1;
                blocks++;
                if(!BitMatches(x,leftA,i+1-leftA,y,leftB,endB-leftB,work,matches,token)){
                    reason=work.Describe()+"; CompactA="+na+"; CompactB="+nb+"; BlocksAttempted="+blocks;return false;
                }
                leftA=i+1;leftB=endB;
            }
            if(leftA!=na||leftB!=nb)throw new InvalidOperationException("Exact partition coverage invariant failed.");
            EmitMatches(a,b,start,n,m,matches,projection,rows,token);
            reason=null;return true;
        }

        // Exact checkpoint reconstruction: the bit vector encodes successive
        // differences of the LCS prefix scores. At a mismatch, a zero bit
        // permits moving left; a one bit proves that moving up preserves score.
        // Matching literals may always take the diagonal. Checkpoints + one
        // replay block replace the quadratic decision graph and repeated
        // Hirschberg scoring. No approximate anchor is accepted.
        private static bool CheckpointLcs(string[] a,string[] b,int start,int n,int m,long wordLimit,List<DiffRow> rows,CancellationToken token,out string reason){
            var matches=new List<int>();
            if(!CheckpointMatches(a,b,start,n,m,wordLimit,matches,token,out reason))return false;
            EmitMatches(a,b,start,n,m,matches,null,rows,token);
            return true;
        }
        // Retain match coordinates only. The exact common emitter restores
        // the gaps once, including unmatched literals on the original sides.
        private static bool CheckpointMatches(string[] a,string[] b,int start,int n,int m,long wordLimit,List<int> matches,CancellationToken token,out string reason){
            reason="CheckpointAdmission";
            if(n<1||m<1||(long)n+m>1000000)return false;
            int words=(m+63)/64, block=Math.Max(1,(int)Math.Sqrt(n));
            int checkpoints=(n-1)/block+1;
            long stateBytes=8L*words*(checkpoints+block+2L);
            if(stateBytes>134217728L){reason="CheckpointMemoryLimit; CheckpointRequiredBytes="+stateBytes;return false;}
            // Forward scoring must fit. Replay consumes only reachable words;
            // charge each block before computing it, never admit by optimism.
            long consumed=(long)n*words;
            if(consumed>wordLimit){reason="CheckpointWordLimit; CheckpointRequiredWork="+consumed+"; CheckpointWorkConsumed=0";return false;}
            token.ThrowIfCancellationRequested();
            Dictionary<string,MaskChain> masks;
            MaskWord[] maskWords=BuildMasks(b,start,m,false,null,null,token,out masks);
            if(maskWords==null){reason="CheckpointMaskLimit";return false;}
            int[] heads=new int[n];
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                MaskChain chain;heads[i]=masks.TryGetValue(a[start+i],out chain)?chain.Head:-1;
            }
            masks=null;
            var saved=new ulong[checkpoints][];
            var state=new ulong[words];
            for(int i=0;i<n;i++){
                token.ThrowIfCancellationRequested();
                if(i%block==0)saved[i/block]=(ulong[])state.Clone();
                AdvanceBitScore(state,heads[i],maskWords,words,token);
            }
            int optimum=0;
            foreach(ulong word in state){ulong v=word;while(v!=0){v&=v-1;optimum++;}}
            var replay=new ulong[block][];
            for(int k=0;k<block;k++)replay[k]=new ulong[words];
            int x=n,y=m,matched=0;
            while(x>0&&y>0){
                token.ThrowIfCancellationRequested();
                int first=((x-1)/block)*block;
                // Prefix LCS scores are independent of columns to their right.
                // Backtracking never increases y: replay only the still reachable
                // prefix of B, preserving all predecessor choices at block edges.
                int activeWords=(y+63)/64;
                long charge=(long)(x-first)*activeWords;
                if(charge>wordLimit-consumed){
                    reason="CheckpointWordLimit; CheckpointRequiredWork="+(consumed+charge)+"; CheckpointWorkConsumed="+consumed;
                    matches.Clear();return false;
                }
                consumed+=charge;
                Array.Copy(saved[first/block],state,activeWords);
                for(int k=first;k<x;k++){
                    AdvanceBitScore(state,heads[k],maskWords,activeWords,token);
                    Array.Copy(state,replay[k-first],activeWords);
                }
                while(x>first&&y>0){
                    if(((x+y)&1023)==0)token.ThrowIfCancellationRequested();
                    if(Eq(a[start+x-1],b[start+y-1])){
                        // Append B then A; reversing the flattened list
                        // restores ascending (A,B) coordinate pairs.
                        matches.Add(start+--y);matches.Add(start+--x);matched++;
                    }else if((replay[x-first-1][(y-1)>>6]&(1UL<<((y-1)&63)))==0){
                        y--;
                    }else x--;
                }
            }
            if(matched!=optimum)throw new InvalidOperationException("Checkpoint LCS optimality invariant failed.");
            matches.Reverse();reason=null;return true;
        }
        private static void AdvanceBitScore(ulong[] state,int next,MaskWord[] entries,int words,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(next<0)return;
            ulong carry=1,borrow=0;
            for(int w=0;w<words;w++){
                if((w&4095)==0)token.ThrowIfCancellationRequested();
                ulong mask=0;
                if(next>=0&&entries[next].Word==w){MaskWord entry=entries[next];mask=entry.Bits;next=entry.Next;}
                ulong old=state[w],xx=old|mask,yy=(old<<1)|carry;
                carry=old>>63;
                ulong delta=unchecked(xx-yy-borrow);
                borrow=(xx<yy||(borrow!=0&&xx==yy))?1UL:0UL;
                state[w]=xx&~delta;
            }
        }

        // Delete only literal units absent everywhere on the opposite side.
        // They cannot participate in ANY common subsequence. Solve the reduced
        // global problem and restore their original coordinates and order.
        private static bool ReducedCheckpointLcs(string[] a,string[] b,int start,int n,int m,long budget,List<DiffRow> rows,CancellationToken token,out string reason){
            reason="CheckpointAdmission";
            if(n<1||m<1||(long)n+m>1000000)return false;
            SharedProjection projection=ProjectShared(a,b,start,n,m,token);
            int na=projection.A.Length,nb=projection.B.Length;
            if(na==n&&nb==m)
                return CheckpointLcs(a,b,start,n,m,budget,rows,token,out reason);
            var matches=new List<int>();
            if(na>0&&nb>0&&!CheckpointMatches(projection.A,projection.B,0,na,nb,budget,matches,token,out reason)){
                reason+="; CheckpointCompactA="+na+"; CheckpointCompactB="+nb;return false;
            }
            EmitMatches(a,b,start,n,m,matches,projection,rows,token);
            reason=null;return true;
        }
        // Numeric-only profile of a failed exact alignment. No content,
        // hashes of literals or proprietary identifiers enter diagnostics.
        private static string ExplainDiffLimit(string[] a,string[] b,int start,int n,int m,int suffix,long budget,string bitReason,string partitionReason,CancellationToken token){
            var counts=new Dictionary<string,int>(StringComparer.Ordinal);
            for(int j=0;j<m;j++){
                if((j&1023)==0)token.ThrowIfCancellationRequested();
                int count;counts.TryGetValue(b[start+j],out count);counts[b[start+j]]=count+1;
            }
            long pairs=0,matchedA=0;
            var shared=new HashSet<string>(StringComparer.Ordinal);
            for(int i=0;i<n;i++){
                if((i&1023)==0)token.ThrowIfCancellationRequested();
                int count;if(counts.TryGetValue(a[start+i],out count)){pairs+=count;matchedA++;shared.Add(a[start+i]);}
            }
            long matchedB=0;foreach(string key in shared){token.ThrowIfCancellationRequested();matchedB+=counts[key];}
            return "Diff work/trace limit exceeded (exact engines exhausted). Limit="+budget+
                "; LinesA="+a.Length+"; LinesB="+b.Length+"; Prefix="+start+"; Suffix="+suffix+
                "; MiddleA="+n+"; MiddleB="+m+"; MatrixCells="+((long)n+1)*((long)m+1)+
                "; BudgetScope=MemberAlignment; MatchingPairs="+pairs+"; SharedValues="+shared.Count+"; MatchableA="+matchedA+"; MatchableB="+matchedB+
                "; DenseMaskWordsUpper="+((long)shared.Count*((m+63L)/64))+
                "; BitFallback="+bitReason.Replace("; ","; Bit")+"; LastFallback="+partitionReason+".";
        }
        // Exact LCS with common prefix/suffix reduction. Bounded matrix; baseline candidate,
        // with bounded Myers for large divergent regions. No partial scripts are returned.
        public static DiffResult Compare(string textA,string textB,int maxLines,long maxCells) {
            return Compare(textA,textB,maxLines,maxCells,CancellationToken.None);
        }
        public static DiffResult Compare(string textA,string textB,int maxLines,long maxCells,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if (maxCells < 1 || maxCells > 32000000) throw new ArgumentOutOfRangeException("maxCells");
            try {
                // Count first when a line overflow is possible. Do not
                // allocate up to a million substrings only to discard them.
                if(maxLines<1)throw new ArgumentOutOfRangeException("maxLines");
                if(textA==null||textB==null)throw new ArgumentNullException("text");
                int countA=-1,countB=-1;
                if(textA.Length>maxLines||textB.Length>maxLines||(long)textA.Length+textB.Length>=1048576){
                    countA=CountLines(textA,Int32.MaxValue,token);countB=CountLines(textB,Int32.MaxValue,token);
                    if(countA>maxLines||countB>maxLines)
                        return Partial("Line limit exceeded. Observed="+Math.Max(countA,countB)+"; Limit="+maxLines+
                            "; LinesA="+countA+"; LinesB="+countB+"; BlockingSide="+
                            (countA>maxLines?(countB>maxLines?"A/B":"A"):"B")+".");
                }
                var pool=countA>=0&&((long)countA+countB)>=16384?new Dictionary<string,string>(StringComparer.Ordinal):null;
                string[] a=countA>=0?LinesKnownCount(textA,countA,pool,token):Lines(textA,maxLines,token);
                string[] b=countB>=0?LinesKnownCount(textB,countB,pool,token):Lines(textB,maxLines,token);
                pool=null;
                DiffResult result=CompareUnits(a,b,maxCells,token);
                if(result.Status=="Complete") { AlignEolBlocks(result,token); AddInline(result,maxCells,token); }
                token.ThrowIfCancellationRequested();
                return result;
            } catch(InvalidOperationException ex) { return Partial(ex.Message); }
        }
        private static int[] LineEnds(string text,int count,CancellationToken token){
            var ends=new int[count];int at=0,start=0;
            for(int i=0;i<text.Length;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                if(text[i]!='\r'&&text[i]!='\n')continue;
                if(text[i]=='\r'&&i+1<text.Length&&text[i+1]=='\n')i++;
                ends[at++]=i+1;start=i+1;
            }
            if(start<text.Length)ends[at++]=text.Length;
            if(at!=count)throw new InvalidOperationException("Compact line cardinality invariant failed.");
            return ends;
        }
        private static bool EqualAt(string a,int[] ea,int i,string b,int[] eb,int j){
            int sa=CompactTextAlignment.Start(ea,i),sb=CompactTextAlignment.Start(eb,j),n=ea[i]-sa;
            return n==eb[j]-sb&&String.CompareOrdinal(a,sa,b,sb,n)==0;
        }
        private static void AddRun(List<CompactDiffRun> runs,string kind,int a,int b,int count,ref long rows,ref long changes){
            if(count<=0)return;
            if(runs.Count!=0){
                var r=runs[runs.Count-1];
                if(r.Kind==kind&&r.StartA+(kind=="Add"?0:r.Count)==a&&r.StartB+(kind=="Remove"?0:r.Count)==b){
                    r.Count=checked(r.Count+count);rows+=count;if(kind!="Equal")changes+=count;return;
                }
            }
            runs.Add(new CompactDiffRun{Kind=kind,StartA=a,StartB=b,Count=count,Offset=rows});
            rows+=count;if(kind!="Equal")changes+=count;
        }
        public static CompactTextAlignment PlanCompactAlignment(string a,string b,int maxMiddleLines,long maxCells,long maxIndexBytes,CancellationToken token){
            return PlanCompactCore(a,b,maxMiddleLines,maxCells,maxIndexBytes,0,0,0,false,token);
        }
        // Disk-backed package evidence only. An explicit independent context
        // reserve can absorb only proved equal ends, never divergent rows.
        public static CompactTextAlignment PlanCompactEvidence(string a,string b,int maxLines,long maxCells,int maxLogicalRows,CancellationToken token){
            return PlanCompactEvidence(a,b,maxLines,maxCells,maxLogicalRows,0,token);
        }
        public static CompactTextAlignment PlanCompactEvidence(string a,string b,int maxLines,long maxCells,int maxLogicalRows,int maxContextOverflowRows,CancellationToken token){
            if(maxLines<1||maxLines>1000000||maxLogicalRows<0||maxLogicalRows>1000000||
               maxContextOverflowRows<0||maxContextOverflowRows>1000000||
               (maxContextOverflowRows>0&&maxLines!=1000000)||maxLogicalRows+maxContextOverflowRows<1)
                throw new ArgumentOutOfRangeException();
            return PlanCompactCore(a,b,Math.Min(maxLines,65536),maxCells,32L*1024*1024,maxLines,maxLogicalRows,maxContextOverflowRows,true,token);
        }
        public static CompactTextAlignment PlanCompactPackageEvidence(string a,string b,long maxCells,int regularRows,int contextRows,CancellationToken token){
            if(regularRows<0||regularRows>1000000||contextRows<0||contextRows>1000000)throw new ArgumentOutOfRangeException();
            return PlanCompactCore(a,b,maxCells==32000000L?500000:65536,maxCells,32L*1024*1024,1000000,regularRows,contextRows,true,token,true);
        }
        private static string PackageRowLimit(long rows,int regular,int context,bool lowerBound){
            return "MaxPackageRows: aggregate package result row budget exceeded. Observed"+(lowerBound?" at least":"")+"="+rows+
                "; Limit="+((long)regular+context)+"; RequiredRows="+rows+"; RemainingRows="+regular+"; RemainingContextRows="+context+"; BudgetScope=PackageTree.";
        }
        // Same accounting for a compact plan and a materialized exact diff.
        // Only proven Equal rows may use the independent context reserve.
        internal static bool AdmitPackageRows(long rows,long changed,int regular,int context,out int contextUsed,out string diagnostic){
            if(rows<0||changed<0||changed>rows||regular<0||context<0)throw new ArgumentOutOfRangeException();
            contextUsed=(int)Math.Min(rows-changed,(long)context);
            diagnostic=null;
            if(rows-contextUsed<=regular)return true;
            diagnostic=PackageRowLimit(rows,regular,context,false)+" ChangedRows="+changed+"; EqualRows="+(rows-changed)+".";
            return false;
        }
        // A proved global ordered intersection can span more than the
        // ordinary middle graph limit. Retain only material rows plus one
        // equal separator per run for the existing inline annotation pass.
        private static DiffResult LargeOrderedMiddle(string[] x,string[] y,long maxCells,CancellationToken token,out DiffRow[] retained,out int[] lengths){
            retained=null;lengths=null;
            var matches=new List<int>();
            if(!OrderedIntersectionMatches(x,y,0,x.Length,y.Length,maxCells,matches,token))return null;
            long changes=(long)x.Length+y.Length-matches.Count;
            if(changes>100000L)return null; // independent material graph guard
            var items=new List<DiffRow>();var counts=new List<int>();
            VisitMatchRuns(x,y,0,x.Length,y.Length,matches,null,(kind,ia,ib,count)=>{
                if(kind=="Equal"){items.Add(Same(x,ia,ib));counts.Add(count);return;}
                for(int i=0;i<count;i++){
                    if((i&1023)==0)token.ThrowIfCancellationRequested();
                    items.Add(kind=="Remove"?Del(x,ia+i):Add(y,ib+i));counts.Add(1);
                }
            },token);
            retained=new DiffRow[checked(x.Length+y.Length-matches.Count/2)];
            lengths=counts.ToArray();
            return new DiffResult{Status="Complete",Rows=items.ToArray()};
        }
        private static CompactTextAlignment PlanCompactCore(string a,string b,int maxMiddleLines,long maxCells,long maxIndexBytes,int maxLines,int maxLogicalRows,int maxContextOverflowRows,bool evidence,CancellationToken token,bool contextFirst=false){
            if(a==null||b==null||maxMiddleLines<1||maxMiddleLines>1000000||maxCells<1||maxCells>32000000||maxIndexBytes<1||maxIndexBytes>67108864)
                throw new ArgumentException("Invalid compact alignment limits.");
            token.ThrowIfCancellationRequested();
            int na=CountLines(a,Int32.MaxValue,token),nb=CountLines(b,Int32.MaxValue,token);
            long indexBytes=4L*((long)na+nb);
            var failure=new CompactTextAlignment{Status="Inconclusive",LinesA=na,LinesB=nb,IndexBytes=indexBytes};
            if(indexBytes>maxIndexBytes){failure.Diagnostic="Compact line index byte budget exceeded.";return failure;}
            if(evidence&&(na>(long)maxLines+maxContextOverflowRows||nb>(long)maxLines+maxContextOverflowRows||
               Math.Max(na,nb)>(long)maxLogicalRows+maxContextOverflowRows)){
                if(contextFirst&&Math.Max(na,nb)<=(long)maxLines+maxContextOverflowRows){
                    failure.Diagnostic=PackageRowLimit(Math.Max(na,nb),maxLogicalRows,maxContextOverflowRows,true);failure.TerminalFailure=true;
                }else failure.Diagnostic="Compact production logical row/line budget exceeded.";
                return failure;
            }
            int[] ea=LineEnds(a,na,token),eb=LineEnds(b,nb,token);
            int prefix=0,suffix=0;
            while(prefix<na&&prefix<nb&&EqualAt(a,ea,prefix,b,eb,prefix)){
                if((prefix&1023)==0)token.ThrowIfCancellationRequested();prefix++;
            }
            while(suffix<na-prefix&&suffix<nb-prefix&&EqualAt(a,ea,na-1-suffix,b,eb,nb-1-suffix)){
                if((suffix&1023)==0)token.ThrowIfCancellationRequested();suffix++;
            }
            int n=na-prefix-suffix,m=nb-prefix-suffix;
            if(evidence&&!contextFirst&&(prefix+suffix<16384||prefix+suffix<Math.Max(n,m))){
                failure.Diagnostic="Compact production common-region admission not met.";return failure;
            }
            DiffResult annotated=null;
            DiffRow[] retainedMiddle=null;
            var runs=new List<CompactDiffRun>();long rows=0,changes=0;
            AddRun(runs,"Equal",0,0,prefix,ref rows,ref changes);
            if(n==0||m==0){
                AddRun(runs,"Remove",prefix,prefix,n,ref rows,ref changes);
                AddRun(runs,"Add",prefix+n,prefix,m,ref rows,ref changes);
            }else{
                // Bound the only region that still requires a legacy row graph.
                // Common ends are proved ordinally, never inferred from hashes.
                bool largeMiddle=n>maxMiddleLines||m>maxMiddleLines;
                if(largeMiddle&&(!contextFirst||maxCells!=32000000L||5L*((long)n+m)>maxCells)){
                    failure.Diagnostic="Compact divergent middle exceeds materialization budget. MiddleA="+n+"; MiddleB="+m+"; Limit="+maxMiddleLines+".";
                    return failure;
                }
                var x=new string[n];var y=new string[m];
                var pool=contextFirst?new Dictionary<string,string>(StringComparer.Ordinal):null;
                for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();x[i]=PoolLine(CompactTextAlignment.Line(a,ea,prefix+i),pool);}
                for(int i=0;i<m;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();y[i]=PoolLine(CompactTextAlignment.Line(b,eb,prefix+i),pool);}
                pool=null;
                int[] lengths=null;
                DiffResult middle=largeMiddle?LargeOrderedMiddle(x,y,maxCells,token,out retainedMiddle,out lengths):CompareUnits(x,y,maxCells,token);
                if(middle==null){
                    failure.Diagnostic="Compact divergent middle exceeds materialization budget; exact sparse material proof not established. MiddleA="+n+"; MiddleB="+m+"; Limit="+maxMiddleLines+".";
                    return failure;
                }
                if(middle.Status!="Complete"){
                    failure.Diagnostic=middle.Diagnostic;
                    if(contextFirst)failure.Diagnostic+=" OriginalLinesA="+na+"; OriginalLinesB="+nb+
                        "; CompactPrefix="+prefix+"; CompactSuffix="+suffix+".";
                    failure.TerminalFailure=contextFirst;return failure;
                }
                // Annotate before projecting runs, since EOL pairing may reorder
                // removals and additions without changing either source order.
                if(evidence){AlignEolBlocks(middle,token);AddInline(middle,maxCells,token);}
                int ia=prefix,ib=prefix;
                int logicalMiddle=0;
                for(int k=0;k<middle.Rows.Length;k++){
                    token.ThrowIfCancellationRequested();
                    DiffRow r=middle.Rows[k];
                    int length=lengths==null?1:lengths[k];
                    if(length<1||(length>1&&r.Kind!="Equal"))throw new InvalidOperationException("Compact run cardinality invariant failed.");
                    AddRun(runs,r.Kind,ia,ib,length,ref rows,ref changes);
                    if(r.Kind!="Add")ia+=length;
                    if(r.Kind!="Remove")ib+=length;
                    if(retainedMiddle!=null&&r.Kind!="Equal")retainedMiddle[logicalMiddle]=r;
                    logicalMiddle+=length;
                }
                if(retainedMiddle!=null&&logicalMiddle!=retainedMiddle.Length)throw new InvalidOperationException("Large compact evidence cardinality invariant failed.");
                if(ia!=na-suffix||ib!=nb-suffix)throw new InvalidOperationException("Compact middle reconstruction invariant failed.");
                if(evidence){
                    for(int k=0;k<middle.Rows.Length;k++){
                        token.ThrowIfCancellationRequested();
                        DiffRow row=middle.Rows[k];
                        if(contextFirst&&row.Kind=="Equal"){middle.Rows[k]=null;continue;}
                        if(row.LineA.HasValue)row.LineA+=prefix;
                        if(row.LineB.HasValue)row.LineB+=prefix;
                        if(row.AlignedLine.HasValue)row.AlignedLine+=prefix;
                    }
                    annotated=middle;
                }
            }
            AddRun(runs,"Equal",na-suffix,nb-suffix,suffix,ref rows,ref changes);
            token.ThrowIfCancellationRequested();
            long overflow=evidence?Math.Max(0L,rows-maxLogicalRows):0L;
            if(contextFirst){
                int contextUsed;string diagnostic;
                if(!AdmitPackageRows(rows,changes,maxLogicalRows,maxContextOverflowRows,out contextUsed,out diagnostic)){
                    failure.Diagnostic=diagnostic;failure.TerminalFailure=true;return failure;
                }
                overflow=contextUsed;
            }
            if(evidence&&!contextFirst&&(overflow>maxContextOverflowRows||overflow>(long)prefix+suffix)){
                failure.Diagnostic="Compact production logical row budget exceeded.";return failure;
            }
            return new CompactTextAlignment(a,b,ea,eb,runs.ToArray()){Status="Aligned",LinesA=na,LinesB=nb,IndexBytes=indexBytes,RowCount=rows,ChangedRows=changes,ContextOverflowRows=(int)overflow,
                EvidenceReady=evidence,EvidenceMiddle=retainedMiddle??(annotated==null?null:annotated.Rows),EvidenceMiddleOffset=prefix,
                InlineStatus=evidence?(annotated==null?"Complete":annotated.InlineStatus):null,
                InlineDiagnostic=annotated==null?null:annotated.InlineDiagnostic};
        }
        private static DiffResult CompareUnits(string[] a,string[] b,long maxCells,CancellationToken token) {
            {
                int prefix=0,suffix=0;
                while(prefix<a.Length && prefix<b.Length && Eq(a[prefix],b[prefix])) { if((prefix&1023)==0)token.ThrowIfCancellationRequested(); prefix++; }
                while(suffix<a.Length-prefix && suffix<b.Length-prefix &&
                      Eq(a[a.Length-1-suffix],b[b.Length-1-suffix])) { if((suffix&1023)==0)token.ThrowIfCancellationRequested(); suffix++; }
                int n=a.Length-prefix-suffix,m=b.Length-prefix-suffix;
                List<DiffRow> rows=new List<DiffRow>();
                for(int i=0;i<prefix;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Same(a,i,i));}
                if(n==0 || m==0) {
                    for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,prefix+i));}
                    for(int j=0;j<m;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,prefix+j));}
                } else if(((long)n+1)*((long)m+1)>maxCells) {
                    if(Disjoint(a,b,prefix,n,m,maxCells,token)) {
                        for(int i=0;i<n;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Del(a,prefix+i));}
                        for(int j=0;j<m;j++){if((j&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Add(b,prefix+j));}
                    } else{
                    string bitReason;
                    if(!Subsequence(a,b,prefix,n,m,maxCells,rows,token) && !OrderedIntersection(a,b,prefix,n,m,maxCells,rows,token) && !Myers(a,b,prefix,n,m,maxCells,rows,token) && !SparseLcs(a,b,prefix,n,m,maxCells,rows,token) && !SingleSharedValue(a,b,prefix,n,m,maxCells,rows,token) && !SurplusIntersection(a,b,prefix,n,m,maxCells,rows,token) && !SurplusIntersection(a,b,prefix,n,m,maxCells,rows,token,true) && !BitParallelLcs(a,b,prefix,n,m,maxCells,rows,token,out bitReason)){
                        string partitionReason;
                        if(!PartitionedLcs(a,b,prefix,n,m,maxCells,rows,token,out partitionReason) &&
                           !WeightedRunLcs(a,b,prefix,n,m,maxCells,rows,token)){
                            // At the legacy maximum only, allow a separate bounded
                            // linear-memory score-work reserve. Never enlarge the
                            // quadratic matrix, Myers trace or inline work limits.
                            string extendedReason="NotAdmitted",checkpointReason="NotAdmitted";
                            if((maxCells!=32000000L || (long)n+m>1000000L ||
                               !BitParallelLcs(a,b,prefix,n,m,128000000L,rows,token,out extendedReason)) &&
                               (maxCells!=32000000L || !ReducedCheckpointLcs(a,b,prefix,n,m,6000000000L,rows,token,out checkpointReason))){
                                string message=ExplainDiffLimit(a,b,prefix,n,m,suffix,maxCells,bitReason,partitionReason,token);
                                if(maxCells==32000000L)message+=" ExtendedScoreWorkLimit=128000000; ExtendedFallback="+extendedReason+"; CheckpointFallback="+checkpointReason+".";
                                return Partial(message);
                            }
                        }
                    }
                    }
                } else {
                    // Two score rows plus two-bit decisions, same tie rule.
                    long cells=(long)n*m;
                    var decisions=new byte[(int)((cells+3)/4)];
                    var next=new int[m+1];var current=new int[m+1];
                    // Exact ordinal IDs avoid repeated string comparisons in the bounded DP.
                    // Cap additional metadata independently; keep the original path for small/skewed matrices.
                    int[] idsA=null,idsB=null;
                    if(cells>=65536 && n>=16 && m>=16 && (long)n+m<=131072){
                        var ids=new Dictionary<string,int>(StringComparer.Ordinal);
                        idsA=new int[n];idsB=new int[m];
                        for(int side=0;side<2;side++){
                            string[] lines=side==0?a:b;int[] target=side==0?idsA:idsB;
                            for(int k=0;k<target.Length;k++){
                                if((k&1023)==0)token.ThrowIfCancellationRequested();
                                string line=lines[prefix+k];int id;
                                if(!ids.TryGetValue(line,out id)){id=ids.Count+1;ids.Add(line,id);}
                                target[k]=id;
                            }
                        }
                    }
                    for(int i=n-1;i>=0;i--) {
                        token.ThrowIfCancellationRequested();
                        current[m]=0;
                        for(int j=m-1;j>=0;j--) {
                            if((j&4095)==0)token.ThrowIfCancellationRequested();
                            int choice;
                            if(idsA!=null?idsA[i]==idsB[j]:Eq(a[prefix+i],b[prefix+j])){current[j]=1+next[j+1];choice=0;}
                            else if(next[j]>=current[j+1]){current[j]=next[j];choice=1;}
                            else{current[j]=current[j+1];choice=2;}
                            long cell=(long)i*m+j;
                            decisions[(int)(cell/4)]|=(byte)(choice<<((int)(cell%4)*2));
                        }
                        var swap=next;next=current;current=swap;
                    }
                    int x=0,y=0;
                    while(x<n || y<m) {
                        if(((x+y)&1023)==0)token.ThrowIfCancellationRequested();
                        long cell=(long)x*m+y;
                        int choice=x==n?2:y==m?1:(decisions[(int)(cell/4)]>>((int)(cell%4)*2))&3;
                        if(choice==0) {
                            rows.Add(Same(a,prefix+x,prefix+y)); x++; y++;
                        } else if(choice==1) {
                            rows.Add(Del(a,prefix+x)); x++;
                        } else { rows.Add(Add(b,prefix+y)); y++; }
                    }
                }
                for(int i=0;i<suffix;i++){if((i&1023)==0)token.ThrowIfCancellationRequested();rows.Add(Same(a,a.Length-suffix+i,b.Length-suffix+i));}
                int ia=0,ib=0;
                foreach(DiffRow row in rows) {
                    if(((ia+ib)&1023)==0)token.ThrowIfCancellationRequested();
                    if(row.Kind!="Add") {
                        if(ia>=a.Length || row.LineA!=ia+1 || !Eq(row.Text,a[ia++]))
                            return Partial("A reconstruction invariant failed.");
                    } else if(row.LineA.HasValue) return Partial("Unexpected A line.");
                    if(row.Kind!="Remove") {
                        if(ib>=b.Length || row.LineB!=ib+1 || !Eq(row.Text,b[ib++]))
                            return Partial("B reconstruction invariant failed.");
                    } else if(row.LineB.HasValue) return Partial("Unexpected B line.");
                }
                if(ia!=a.Length || ib!=b.Length) return Partial("Incomplete edit script.");
                return new DiffResult { Status="Complete", Rows=rows.ToArray() };
            }
        }
        private static int ScalarWidth(string value,int index) {
            return Char.IsHighSurrogate(value[index]) && index+1<value.Length && Char.IsLowSurrogate(value[index+1])?2:1;
        }
        private static int PreviousScalarWidth(string value,int end) {
            return end>=2 && Char.IsLowSurrogate(value[end-1]) && Char.IsHighSurrogate(value[end-2])?2:1;
        }
        private static bool ScalarEqual(string a,int x,int w,string b,int y,int z) {
            return w==z && a[x]==b[y] && (w==1 || a[x+1]==b[y+1]);
        }
        // Trim common Unicode scalar boundaries before allocating the inline matrix.
        // The work budget counts scanned units and the remaining exact matrix.
        private static bool InlineMiddle(string a,string b,ref long remaining,CancellationToken token,
            out int prefix,out int lengthA,out int lengthB,out long cost) {
            prefix=0;lengthA=0;lengthB=0;cost=0;
            int endA=a.Length,endB=b.Length;
            while(prefix<endA && prefix<endB) {
                if((prefix&4095)==0)token.ThrowIfCancellationRequested();
                if(remaining<=0)return false;
                remaining--;
                int wa=ScalarWidth(a,prefix),wb=ScalarWidth(b,prefix);
                if(!ScalarEqual(a,prefix,wa,b,prefix,wb))break;
                prefix+=wa;
            }
            while(endA>prefix && endB>prefix) {
                token.ThrowIfCancellationRequested();
                if(remaining<=0)return false;
                remaining--;
                int wa=PreviousScalarWidth(a,endA),wb=PreviousScalarWidth(b,endB);
                if(!ScalarEqual(a,endA-wa,wa,b,endB-wb,wb))break;
                endA-=wa;endB-=wb;
            }
            lengthA=endA-prefix;lengthB=endB-prefix;
            cost=((long)lengthA+1)*((long)lengthB+1);
            if(lengthA>4096 || lengthB>4096 || cost>remaining || cost>65536)return false;
            remaining-=cost;
            return true;
        }
        private static string[] Scalars(string value) {
            var units=new List<string>();
            for(int i=0;i<value.Length;i++) {
                int len=Char.IsHighSurrogate(value[i]) && i+1<value.Length && Char.IsLowSurrogate(value[i+1])?2:1;
                units.Add(value.Substring(i,len)); i+=len-1;
            }
            return units.ToArray();
        }
        private static void AppendSpan(List<TextSpan> spans,int offset,int len) {
            if(spans.Count>0) {
                TextSpan last=spans[spans.Count-1];
                if(last.Start+last.Length==offset) { last.Length+=len; return; }
            }
            spans.Add(new TextSpan{Start=offset,Length=len});
        }
        // Compare ordered line bodies independently of diff alignment/budget.
        // Missing final terminator is allowed; adding/removing a blank line is not.
        internal static bool OnlyLineEndingsDiffer(string a,string b,CancellationToken token) {
            int i=0,j=0; bool changed=false;
            while(i<a.Length && j<b.Length) {
                token.ThrowIfCancellationRequested();
                while(i<a.Length && j<b.Length && a[i]!='\r' && a[i]!='\n' && b[j]!='\r' && b[j]!='\n') {
                    if((i&4095)==0)token.ThrowIfCancellationRequested();
                    if(a[i++]!=b[j++])return false;
                }
                if(i<a.Length && a[i]!='\r' && a[i]!='\n')return false;
                if(j<b.Length && b[j]!='\r' && b[j]!='\n')return false;
                int endA=ConsumeLineEnding(a,i),endB=ConsumeLineEnding(b,j);
                int lenA=endA-i,lenB=endB-j;
                if(lenA!=lenB || (lenA>0 && a[i]!=b[j]))changed=true;
                i=endA;j=endB;
            }
            return changed && i==a.Length && j==b.Length;
        }
        // Strict opt-in policy: final terminator presence is content, not convention.
        internal static bool SameFinalTerminatorPresence(string a,string b) {
            bool ea=a.Length>0&&(a[a.Length-1]=='\r'||a[a.Length-1]=='\n');
            bool eb=b.Length>0&&(b[b.Length-1]=='\r'||b[b.Length-1]=='\n');
            return ea==eb;
        }
        public static bool OnlyEolConventionDiffers(string a,string b,CancellationToken token) {
            return SameFinalTerminatorPresence(a,b)&&OnlyLineEndingsDiffer(a,b,token);
        }
        // Ordinal bounded comparison of two verified literal slices; do not allocate normalized XML copies.
        public static bool EqualWithNormalizedLineEndings(string a,int startA,int lengthA,string b,int startB,int lengthB,CancellationToken token) {
            if(a==null||b==null||startA<0||startB<0||lengthA<0||lengthB<0||startA>a.Length-lengthA||startB>b.Length-lengthB)
                throw new ArgumentOutOfRangeException();
            int i=startA,j=startB,ea=startA+lengthA,eb=startB+lengthB,steps=0;
            while(i<ea&&j<eb) {
                if((steps++&4095)==0)token.ThrowIfCancellationRequested();
                char x=a[i++],y=b[j++];
                if(x=='\r'){if(i<ea&&a[i]=='\n')i++;x='\n';}
                if(y=='\r'){if(j<eb&&b[j]=='\n')j++;y='\n';}
                if(x!=y)return false;
            }
            token.ThrowIfCancellationRequested();
            return i==ea&&j==eb;
        }
        private static int ConsumeLineEnding(string s,int i) {
            if(i==s.Length)return i;
            if(s[i]=='\r' && i+1<s.Length && s[i+1]=='\n')return i+2;
            return i+1;
        }
        private static int BodyLength(string s) {
            int n=s.Length;
            if(n>0&&s[n-1]=='\n') { n--; if(n>0&&s[n-1]=='\r')n--; }
            else if(n>0&&s[n-1]=='\r')n--;
            return n;
        }
        // Reorder a minimal edit block only if both sequences of line bodies
        // are ordinally identical. Each side's order and edit cost are preserved.
        private static void AlignEolBlocks(DiffResult result,CancellationToken token) {
            DiffRow[] rows=result.Rows;int i=0;
            while(i<rows.Length) {
                token.ThrowIfCancellationRequested();
                if(rows[i].Kind=="Equal"){i++;continue;}
                int start=i;var a=new List<DiffRow>();var b=new List<DiffRow>();
                while(i<rows.Length&&rows[i].Kind!="Equal") {
                    if((i&1023)==0)token.ThrowIfCancellationRequested();
                    if(rows[i].Kind=="Remove")a.Add(rows[i]);else b.Add(rows[i]);i++;
                }
                if(a.Count==0||a.Count!=b.Count)continue;
                bool matched=true;
                for(int j=0;j<a.Count;j++){
                    if((j&1023)==0)token.ThrowIfCancellationRequested();
                    string x=a[j].Text,y=b[j].Text;int len=BodyLength(x);
                    if(len!=BodyLength(y)||String.CompareOrdinal(x,0,y,0,len)!=0||Eq(x,y)){matched=false;break;}
                }
                if(!matched)continue;
                for(int j=0;j<a.Count;j++){
                    if((j&1023)==0)token.ThrowIfCancellationRequested();
                    DiffRow x=a[j],y=b[j];int n=BodyLength(x.Text);
                    int p=n,xa=x.Text.Length,yb=y.Text.Length;
                    while(p<xa&&p<yb&&x.Text[p]==y.Text[p])p++;
                    while(xa>p&&yb>p&&x.Text[xa-1]==y.Text[yb-1]){xa--;yb--;}
                    x.ChangedSpans=xa>p?new[]{new TextSpan{Start=p,Length=xa-p}}:new TextSpan[0];
                    y.ChangedSpans=yb>p?new[]{new TextSpan{Start=p,Length=yb-p}}:new TextSpan[0];
                    x.AlignedLine=y.LineB;y.AlignedLine=x.LineA;x.EolOnly=y.EolOnly=true;
                    x.InlineStatus=y.InlineStatus="Complete";
                    rows[start+2*j]=x;rows[start+2*j+1]=y;
                }
            }
        }
        // Only a single removed/added line within an edit block is aligned.
        // Multi-line blocks are intentionally not guessed: entire rows remain
        // changed, with explicit unaligned status. No semantic line matching.
        private static void AddInline(DiffResult result,long maxCells,CancellationToken token) {
            long remaining=Math.Min(maxCells,4000000);
            bool limited=false,unaligned=false;
            DiffRow[] rows=result.Rows;
            int i=0;
            while(i<rows.Length) {
                if((i&255)==0)token.ThrowIfCancellationRequested();
                if(rows[i].Kind=="Equal"||rows[i].EolOnly) { i++; continue; }
                int start=i, removals=0, additions=0;
                DiffRow a=null,b=null;
                while(i<rows.Length && rows[i].Kind!="Equal") {
                    if((i&255)==0)token.ThrowIfCancellationRequested();
                    if(rows[i].Kind=="Remove") { a=rows[i]; removals++; }
                    else { b=rows[i]; additions++; }
                    i++;
                }
                if(removals!=1 || additions!=1) {
                    bool mixed=removals>0 && additions>0;
                    if(mixed) unaligned=true;
                    for(int j=start;j<i;j++) rows[j].InlineStatus=mixed?"UnalignedBlock":"WholeLine";
                    continue;
                }
                int prefix,lengthA,lengthB;long cost;
                if(!InlineMiddle(a.Text,b.Text,ref remaining,token,out prefix,out lengthA,out lengthB,out cost)) {
                    a.InlineStatus=b.InlineStatus="Inconclusive"; limited=true; continue;
                }
                DiffResult script=CompareUnits(Scalars(a.Text.Substring(prefix,lengthA)),
                    Scalars(b.Text.Substring(prefix,lengthB)),cost,token);
                if(script.Status!="Complete") { a.InlineStatus=b.InlineStatus="Inconclusive"; limited=true; continue; }
                var left=new List<TextSpan>(); var right=new List<TextSpan>();
                int offsetA=prefix,offsetB=prefix;
                foreach(DiffRow part in script.Rows) {
                    if(part.Kind=="Remove") AppendSpan(left,offsetA,part.Text.Length);
                    if(part.Kind=="Add") AppendSpan(right,offsetB,part.Text.Length);
                    if(part.Kind!="Add") offsetA+=part.Text.Length;
                    if(part.Kind!="Remove") offsetB+=part.Text.Length;
                }
                a.ChangedSpans=left.ToArray(); b.ChangedSpans=right.ToArray();
                a.AlignedLine=b.LineB; b.AlignedLine=a.LineA;
                a.InlineStatus=b.InlineStatus="Complete";
            }
            result.InlineStatus=limited?"Inconclusive":unaligned?"UnalignedBlocks":"Complete";
            result.InlineDiagnostic=limited?"Inline work/length budget exceeded; original line diff retained.":
                unaligned?"Mixed multi-line edit blocks retained without speculative alignment.":null;
        }
    }
}
