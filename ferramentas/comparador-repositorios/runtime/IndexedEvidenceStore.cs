// Experimental run-scoped store; no paths, database provider or network.
// Caller supplies a fresh readable/writable/seekable stream. No reopen/cache.
using System;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Security.Cryptography;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class EvidenceIndexRow {
        public int Id { get; internal set; }
        public string Path { get; internal set; }
        public string AlternatePath { get; internal set; }
        public string Category { get; internal set; }
        public string ContentKind { get; internal set; }
        public string PackageCondition { get; internal set; }
        public string ReviewPriority { get; internal set; }
        public string ScanInvestigation { get; internal set; }
        public string ScanCorrespondence { get; internal set; }
        public string DefinitionReview { get { return ContentKind=="Zip" ? ReviewPriority : null; } }
        public bool Incomplete { get; internal set; }
        public bool InvestigationIncomplete { get; internal set; }
        public long? SizeA { get; internal set; }
        public long? SizeB { get; internal set; }
        public bool HasDirectory { get; internal set; }
        internal long Offset;
        internal long Length;
        internal byte[] PayloadHash;
        internal long LogicalLength;
        internal byte[] LogicalHash;
        internal bool Compressed;
        internal EvidenceFrame[] Frames;
        internal Dictionary<string,EvidenceRange> Segments;
    }
    internal sealed class EvidenceFrame {
        internal long PhysicalOffset;
        internal int PhysicalLength,LogicalLength;
        internal long LogicalOffset;
        internal bool Compressed;
        internal byte[] PhysicalHash,LogicalHash;
    }
    internal sealed class EvidenceRange {
        internal long Offset,Length;
        internal int DiffRows=-1;
        internal int ArrayRows=-1,ArrayChunks;
        internal bool Supplementary;
        internal bool Reviewable;
        internal byte[] Navigation;
    }
    public sealed class EvidenceTextPage {
        public string Text {get;internal set;}
        public int PageIndex {get;internal set;}
        public int PageCount {get;internal set;}
        public long StartByte {get;internal set;}
        public long EndByte {get;internal set;}
        public long TotalBytes {get;internal set;}
    }
    public sealed class EvidenceArraySegment {
        public string Key {get;internal set;}
        public int RowCount {get;internal set;}
        public int ChunkCount {get;internal set;}
    }
    public sealed class EvidenceDiffSegment {
        public string Key {get;internal set;}
        public int RowCount {get;internal set;}
        public bool Reviewable {get;internal set;}
    }
    // Private transport owned by one producer, then consumed once in plan order.
    // Backing stream is a leased delete-on-close workspace, never a source path.
    public sealed class EvidenceJsonSpool : TextWriter {
        private readonly Stream backing;
        private readonly StreamWriter writer;
        private readonly SpoolWriteStream bounded;
        private readonly CancellationToken token;
        private bool completed,disposed;
        private readonly Dictionary<string,EvidenceRange> segments=new Dictionary<string,EvidenceRange>(StringComparer.Ordinal);
        private readonly Dictionary<string,byte[]> pendingNavigation=new Dictionary<string,byte[]>(StringComparer.Ordinal);
        // Independent per-record logical safety ceiling, not a physical store quota.
        public const long MaxLogicalRecordBytes=8589934592L;
        public long Characters {get;private set;}
        public long LogicalBytes {get{if(!completed||disposed)throw new InvalidOperationException("Spool unavailable.");return bounded.Written;}}
        public int SegmentCount {get{return segments.Count;}}
        public long EstimateIndexRetentionBytes(){
            if(!completed||disposed)throw new InvalidOperationException("Spool unavailable.");
            long bytes=0;
            foreach(var kv in segments)bytes+=512L+4L*kv.Key.Length+(kv.Value.Navigation==null?0:kv.Value.Navigation.LongLength);
            return bytes;
        }
        public long HostBatchCount {get;private set;}
        public long HostBatchRows {get;private set;}
        public long HostBatchCharacters {get;private set;}
        public long NativeArrayCount {get;private set;}
        public long NativeArrayRows {get;private set;}
        public long HostSingleFallbackCount {get;private set;}
        public void RecordHostBatch(int rows,int chars){
            token.ThrowIfCancellationRequested();
            if(completed||disposed||rows<1||chars<1)throw new InvalidOperationException("Invalid host batch metrics.");
            HostBatchCount++;HostBatchRows+=rows;HostBatchCharacters+=chars;
        }
        public void RecordNativeArray(int rows){
            token.ThrowIfCancellationRequested();
            if(completed||disposed||rows<1)throw new InvalidOperationException("Invalid native array metrics.");
            NativeArrayCount++;NativeArrayRows+=rows;
        }
        public void RecordHostSingleFallback(){
            token.ThrowIfCancellationRequested();
            if(completed||disposed)throw new InvalidOperationException("Invalid fallback metrics.");
            HostSingleFallbackCount++;
        }
        public EvidenceJsonSpool(Stream backing,CancellationToken token) {
            if(backing==null||!backing.CanSeek||!backing.CanRead||!backing.CanWrite||backing.Length!=0)
                throw new ArgumentException("Fresh spool required.");
            this.backing=backing;this.token=token;
            bounded=new SpoolWriteStream(backing,token);
            writer=new StreamWriter(bounded,new UTF8Encoding(false,true),65536,true);
        }
        public override Encoding Encoding {get{return writer.Encoding;}}
        private void Reserve(int n) {
            if(completed||disposed)throw new InvalidOperationException("Spool closed.");
            token.ThrowIfCancellationRequested();
            if(n>MaxLogicalRecordBytes-Characters)throw new IOException("Logical evidence character limit exceeded.");
            Characters+=n;
        }
        public override void Write(char value){Reserve(1);writer.Write(value);}
        public override void Write(string value){if(value!=null){Reserve(value.Length);writer.Write(value);}}
        public override void Write(char[] buffer,int index,int count){
            if(buffer==null||index<0||count<0||index>buffer.Length-count)throw new ArgumentException("Invalid write range.");
            Reserve(count);writer.Write(buffer,index,count);
        }
        // The buffered UTF-8 writer checks the exact encoded byte budget on
        // block writes, without querying file length for every JSON token.
        private sealed class SpoolWriteStream : Stream {
            private readonly Stream target;
            private readonly CancellationToken token;
            internal long Written {get;private set;}
            internal SpoolWriteStream(Stream target,CancellationToken token){this.target=target;this.token=token;}
            public override void Write(byte[] buffer,int offset,int count){
                token.ThrowIfCancellationRequested();
                if(buffer==null||offset<0||count<0||offset>buffer.Length-count)throw new ArgumentException("Invalid write range.");
                if(count>MaxLogicalRecordBytes-Written)throw new IOException("Logical evidence byte limit exceeded.");
                target.Write(buffer,offset,count);Written+=count;
            }
            public override void Flush(){/* private buffered backing; Complete flushes it */}
            public override bool CanRead {get{return false;}}
            public override bool CanSeek {get{return false;}}
            public override bool CanWrite {get{return true;}}
            public override long Length {get{throw new NotSupportedException();}}
            public override long Position {get{throw new NotSupportedException();}set{throw new NotSupportedException();}}
            public override int Read(byte[] b,int o,int n){throw new NotSupportedException();}
            public override long Seek(long n,SeekOrigin origin){throw new NotSupportedException();}
            public override void SetLength(long n){throw new NotSupportedException();}
        }
        public long BeginSegment(){
            if(completed||disposed)throw new InvalidOperationException("Spool closed.");
            token.ThrowIfCancellationRequested();writer.Flush();return bounded.Written;
        }
        public void EndSegment(string key,long start){
            long end=BeginSegment();
            if(String.IsNullOrEmpty(key)||start<0||start>=end||end>MaxLogicalRecordBytes||segments.ContainsKey(key))
                throw new IOException("Invalid evidence segment.");
            byte[] navigation;
            pendingNavigation.TryGetValue(key,out navigation);pendingNavigation.Remove(key);
            segments.Add(key,new EvidenceRange{Offset=start,Length=end-start,Navigation=navigation});
        }
        public void StageDiffNavigation(string key,byte[] navigation){
            if(completed||disposed||String.IsNullOrEmpty(key)||segments.ContainsKey(key)||pendingNavigation.ContainsKey(key))
                throw new InvalidOperationException("Invalid staged diff navigation.");
            if(navigation==null)return;
            DiffNavigationBuilder.Validate(navigation,navigation.Length,token);
            pendingNavigation.Add(key,navigation);
        }
        public void SetDiffSegmentInfo(string key,int count,bool reviewable){
            EvidenceRange range;
            if(completed||disposed||count<0||!segments.TryGetValue(key,out range)||range.DiffRows>=0)
                throw new InvalidOperationException("Invalid diff segment metadata.");
            if(range.Navigation!=null&&range.Navigation.Length!=count)throw new InvalidOperationException("Diff navigation cardinality.");
            range.DiffRows=count;range.Reviewable=reviewable;
        }
        public void SetArraySegmentInfo(string key,int count,int chunks,bool supplementary){
            EvidenceRange range;
            if(completed||disposed||count<0||chunks<0||!segments.TryGetValue(key,out range)||range.ArrayRows>=0)
                throw new InvalidOperationException("Invalid array segment metadata.");
            if(chunks!=(count+255L)/256)throw new InvalidOperationException("Invalid array chunk cardinality.");
            range.ArrayRows=count;range.ArrayChunks=chunks;range.Supplementary=supplementary;
        }
        internal Dictionary<string,EvidenceRange> CopySegments(){
            if(!completed||disposed)throw new InvalidOperationException("Spool unavailable.");
            return new Dictionary<string,EvidenceRange>(segments,StringComparer.Ordinal);
        }
        public void Complete(){
            if(completed||disposed)throw new InvalidOperationException("Spool closed.");
            token.ThrowIfCancellationRequested();writer.Flush();backing.Flush();
            if(Characters==0||bounded.Written==0)throw new IOException("Empty evidence spool.");
            if(pendingNavigation.Count!=0)throw new IOException("Unattached diff navigation.");
            if(backing.Length!=bounded.Written)throw new IOException("Evidence spool length mismatch.");
            completed=true;
        }
        internal Stream OpenRead(){
            if(!completed||disposed)throw new InvalidOperationException("Spool unavailable.");
            if(backing.Length!=bounded.Written)throw new IOException("Evidence spool length changed.");
            backing.Position=0;return backing;
        }
        // Private process-to-process transport. Only a completed spool can be
        // sent. A receiving spool remains unavailable until the full header,
        // payload, digest and EOF have been verified. No giant JSON string.
        private const int LegacyTransportMagic=0x31435042; // BPC1
        private const int RangeTransportMagic=0x32435042; // BPC2, 64-bit logical ranges
        private const int TransportMagic=0x33435042; // BPC3, optional compact navigation
        private const int TransportHeaderLimit=32*1024*1024;
        private static readonly UTF8Encoding TransportUtf8=new UTF8Encoding(false,true);
        private static void WriteTransportString(BinaryWriter w,string value,int limit){
            if(value==null)throw new ArgumentNullException("value");
            int n=TransportUtf8.GetByteCount(value);
            if(n<1||n>limit)throw new IOException("Isolated evidence string limit exceeded.");
            w.Write(n);w.Write(TransportUtf8.GetBytes(value));
        }
        private static byte[] ReadTransportBytes(BinaryReader r,int n){
            if(n<0)throw new IOException("Invalid isolated evidence length.");
            byte[] data=r.ReadBytes(n);
            if(data.Length!=n)throw new EndOfStreamException("Incomplete isolated evidence.");
            return data;
        }
        private static string ReadTransportString(BinaryReader r,int limit){
            int n=r.ReadInt32();
            if(n<1||n>limit)throw new IOException("Invalid isolated evidence string length.");
            return TransportUtf8.GetString(ReadTransportBytes(r,n));
        }
        public void WriteTransport(Stream output,string envelope,CancellationToken cancellation){
            if(output==null||!output.CanWrite)throw new ArgumentException("Writable transport required.");
            Stream source=OpenRead();
            byte[] header;
            using(var mem=new MemoryStream())
            using(var w=new BinaryWriter(mem,TransportUtf8,true)){
                w.Write(TransportMagic);w.Write(LogicalBytes);w.Write(Characters);
                WriteTransportString(w,envelope,8*1024*1024);
                if(segments.Count>262144)throw new IOException("Isolated evidence segment limit exceeded.");
                w.Write(segments.Count);
                foreach(var kv in segments){
                    cancellation.ThrowIfCancellationRequested();
                    WriteTransportString(w,kv.Key,16384);
                    var v=kv.Value;w.Write(v.Offset);w.Write(v.Length);w.Write(v.DiffRows);
                    w.Write(v.ArrayRows);w.Write(v.ArrayChunks);w.Write(v.Supplementary);w.Write(v.Reviewable);
                    w.Write(v.Navigation==null?0:v.Navigation.Length);
                    if(v.Navigation!=null)w.Write(v.Navigation);
                    if(mem.Length>TransportHeaderLimit)throw new IOException("Isolated evidence header limit exceeded.");
                }
                w.Flush();header=mem.ToArray();
            }
            using(var sha=SHA256.Create())
            using(var w=new BinaryWriter(output,TransportUtf8,true)){
                cancellation.ThrowIfCancellationRequested();
                w.Write(header.Length);w.Write(header);
                sha.TransformBlock(header,0,header.Length,header,0);
                var buffer=new byte[65536];long left=LogicalBytes;
                while(left>0){
                    cancellation.ThrowIfCancellationRequested();
                    int n=source.Read(buffer,0,(int)Math.Min(left,buffer.Length));
                    if(n<=0)throw new EndOfStreamException("Incomplete isolated evidence spool.");
                    sha.TransformBlock(buffer,0,n,buffer,0);w.Write(buffer,0,n);left-=n;
                }
                sha.TransformFinalBlock(new byte[0],0,0);w.Write(sha.Hash);w.Flush();
            }
        }
        public sealed class ReceivedTransport : IDisposable {
            public string Envelope {get;internal set;}
            public EvidenceJsonSpool Spool {get;internal set;}
            public void Dispose(){if(Spool!=null){Spool.Dispose();Spool=null;}}
        }
        public static ReceivedTransport ReadTransport(Stream input,Stream target,long maxLogicalBytes,CancellationToken cancellation){
            EvidenceJsonSpool spool=null;
            try{
                if(input==null||!input.CanRead||maxLogicalBytes<1||maxLogicalBytes>MaxLogicalRecordBytes)throw new ArgumentException("Invalid isolated transport.");
                spool=new EvidenceJsonSpool(target,cancellation);target=null;
                using(var reader=new BinaryReader(input,TransportUtf8,true))
                using(var sha=SHA256.Create()){
                    cancellation.ThrowIfCancellationRequested();
                    int headerLength=reader.ReadInt32();
                    if(headerLength<20||headerLength>TransportHeaderLimit)throw new IOException("Invalid isolated evidence header.");
                    byte[] header=ReadTransportBytes(reader,headerLength);
                    sha.TransformBlock(header,0,header.Length,header,0);
                    string envelope;long length,characters;
                    using(var mem=new MemoryStream(header,false))
                    using(var h=new BinaryReader(mem,TransportUtf8,true)){
                        int version=h.ReadInt32();
                        if(version!=TransportMagic&&version!=RangeTransportMagic&&version!=LegacyTransportMagic)throw new IOException("Invalid isolated evidence version.");
                        bool legacy=version==LegacyTransportMagic;
                        length=legacy?(long)h.ReadInt32():h.ReadInt64();characters=legacy?(long)h.ReadInt32():h.ReadInt64();
                        if(length<1||length>maxLogicalBytes||characters<1||characters>length)throw new IOException("Isolated evidence logical limit exceeded.");
                        envelope=ReadTransportString(h,8*1024*1024);
                        int count=h.ReadInt32();
                        if(count<0||count>262144)throw new IOException("Invalid isolated evidence segment count.");
                        for(int i=0;i<count;i++){
                            cancellation.ThrowIfCancellationRequested();
                            string key=ReadTransportString(h,16384);
                            var v=new EvidenceRange{Offset=legacy?(long)h.ReadInt32():h.ReadInt64(),Length=legacy?(long)h.ReadInt32():h.ReadInt64(),DiffRows=h.ReadInt32(),ArrayRows=h.ReadInt32(),ArrayChunks=h.ReadInt32(),Supplementary=h.ReadBoolean(),Reviewable=h.ReadBoolean()};
                            if(v.Offset<0||v.Length<1||v.Offset>length-v.Length||v.DiffRows< -1||v.ArrayRows< -1||
                               v.ArrayChunks<0||(v.ArrayRows<0?v.ArrayChunks!=0:v.ArrayChunks!=(v.ArrayRows+255L)/256)||
                               (v.DiffRows>=0&&v.ArrayRows>=0&&v.DiffRows!=v.ArrayRows)||
                               spool.segments.ContainsKey(key))throw new IOException("Invalid isolated evidence range.");
                            if(version==TransportMagic){
                                int navigationLength=h.ReadInt32();
                                if(navigationLength<0||navigationLength>2000000||navigationLength>mem.Length-mem.Position||
                                   (navigationLength>0&&navigationLength!=v.DiffRows))throw new IOException("Invalid isolated diff navigation.");
                                if(navigationLength>0){
                                    v.Navigation=ReadTransportBytes(h,navigationLength);
                                    DiffNavigationBuilder.Validate(v.Navigation,v.DiffRows,cancellation);
                                }
                            }
                            spool.segments.Add(key,v);
                        }
                        if(mem.Position!=mem.Length)throw new IOException("Unexpected isolated evidence header data.");
                    }
                    var buffer=new byte[65536];long remaining=length;
                    while(remaining>0){
                        cancellation.ThrowIfCancellationRequested();
                        int n=input.Read(buffer,0,(int)Math.Min(remaining,buffer.Length));
                        if(n<=0)throw new EndOfStreamException("Incomplete isolated evidence payload.");
                        sha.TransformBlock(buffer,0,n,buffer,0);spool.bounded.Write(buffer,0,n);remaining-=n;
                    }
                    sha.TransformFinalBlock(new byte[0],0,0);
                    byte[] expected=ReadTransportBytes(reader,32),actual=sha.Hash;int mismatch=0;
                    for(int i=0;i<expected.Length;i++)mismatch|=expected[i]^actual[i];
                    if(mismatch!=0||input.ReadByte()!=-1)throw new IOException("Isolated evidence integrity mismatch.");
                    cancellation.ThrowIfCancellationRequested();
                    spool.Characters=characters;spool.Complete();
                    var result=new ReceivedTransport{Envelope=envelope,Spool=spool};spool=null;return result;
                }
            }finally{
                if(spool!=null)spool.Dispose();
                if(target!=null)target.Dispose();
            }
        }
        protected override void Dispose(bool disposing){
            if(disposing&&!disposed){disposed=true;try{writer.Dispose();}catch{if(completed)throw;}finally{backing.Dispose();}}
            base.Dispose(disposing);
        }
    }
    public sealed class IndexedEvidenceStore : IDisposable {
        private readonly Stream stream;
        private readonly object gate=new object();
        private readonly long maxBytes;
        private readonly int maxRecords;
        private readonly bool compressRecords;
        private readonly List<EvidenceIndexRow> rows=new List<EvidenceIndexRow>();
        private readonly Dictionary<string,int> counts=new Dictionary<string,int>(StringComparer.Ordinal);
        private static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        private bool sealedStore,disposed,faulted;
        private long expectedLength;
        private long logicalLength;
        private long compressionTicks,hashTicks,writeTicks;
        private long frameCount,segmentCount,framedRecords;
        public long FrameCount {get{lock(gate){return frameCount;}}}
        public long IndexedSegmentCount {get{lock(gate){return segmentCount;}}}
        public long FramedRecordCount {get{lock(gate){return framedRecords;}}}
        public double CompressionMs {get {lock(gate){return compressionTicks*1000.0/Stopwatch.Frequency;}}}
        public double PayloadHashMs {get {lock(gate){return hashTicks*1000.0/Stopwatch.Frequency;}}}
        public double StreamWriteMs {get {lock(gate){return writeTicks*1000.0/Stopwatch.Frequency;}}}
        // Length is derived from successful appends, not from an untrusted backing stream.
        // Speculative compression never writes beyond the physical quota or
        // the uncompressed length. Excess output is counted but not retained.
        // The caller truncates a rejected candidate before trying plain UTF-8.
        private sealed class CompressionCandidate : Stream {
            private readonly Stream target;
            private readonly long capacity;
            private readonly CancellationToken token;
            private readonly SHA256 sha=SHA256.Create();
            private long count;
            public CompressionCandidate(Stream target,long capacity,CancellationToken token){
                this.target=target;this.capacity=Math.Max(0,capacity);this.token=token;
            }
            public long Count {get{return count;}}
            public byte[] Finish(){
                if(count>capacity)throw new InvalidOperationException("Compression candidate exceeds retained bytes.");
                token.ThrowIfCancellationRequested();
                sha.TransformFinalBlock(new byte[0],0,0);return sha.Hash;
            }
            public override void Write(byte[] buffer,int offset,int length){
                if(buffer==null||offset<0||length<0||offset>buffer.Length-length)throw new ArgumentException("Invalid write range.");
                token.ThrowIfCancellationRequested();
                if(count<=capacity && length<=capacity-count){
                    target.Write(buffer,offset,length);
                    sha.TransformBlock(buffer,offset,length,buffer,offset);
                }
                count=checked(count+length);
            }
            public override bool CanRead {get{return false;}}
            public override bool CanSeek {get{return false;}}
            public override bool CanWrite {get{return true;}}
            public override long Length {get{throw new NotSupportedException();}}
            public override long Position {get{throw new NotSupportedException();}set{throw new NotSupportedException();}}
            public override void Flush(){}
            public override int Read(byte[] b,int o,int n){throw new NotSupportedException();}
            public override long Seek(long n,SeekOrigin origin){throw new NotSupportedException();}
            public override void SetLength(long n){throw new NotSupportedException();}
            protected override void Dispose(bool disposing){if(disposing)sha.Dispose();base.Dispose(disposing);}
        }
        private void VerifyLength() {
            if(stream.Length!=expectedLength) throw new IOException("Evidence stream length mismatch.");
        }
        public IndexedEvidenceStore(Stream backing,long maxBytes,int maxRecords) : this(backing,maxBytes,maxRecords,false) {}
        // Compression is local to the current stream. Never a cache or an external format.
        public IndexedEvidenceStore(Stream backing,long maxBytes,int maxRecords,bool compressRecords) {
            if(backing==null||!backing.CanRead||!backing.CanWrite||!backing.CanSeek||backing.Length!=0)
                throw new ArgumentException("Fresh empty seekable stream required.");
            if(maxBytes<1||maxRecords<1||maxRecords>1000000) throw new ArgumentOutOfRangeException("limits");
            stream=backing;this.maxBytes=maxBytes;this.maxRecords=maxRecords;this.compressRecords=compressRecords;
        }
        private void Check(bool read) {
            if(disposed) throw new ObjectDisposedException("IndexedEvidenceStore");
            if(faulted) throw new InvalidOperationException("Store faulted.");
            if(read!=sealedStore) throw new InvalidOperationException(read?"Evidence not sealed.":"Evidence already sealed.");
        }
        public int Count { get { lock(gate) { return rows.Count; } } }
        public long PayloadBytes { get { lock(gate) { return stream.Length; } } }
        public long LogicalPayloadBytes { get { lock(gate) { return logicalLength; } } }
        public bool IsSealed { get { lock(gate) { return sealedStore&&!disposed&&!faulted; } } }
        public void Append(string path,string alternatePath,string category,bool incomplete,string json) {
            Append(path,alternatePath,category,null,incomplete,json);
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json) {
            Append(path,alternatePath,category,contentKind,incomplete,json,null,null,contentKind=="Directory"||category=="Directory");
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json,long? sizeA,long? sizeB,bool hasDirectory) {
            Append(path,alternatePath,category,contentKind,incomplete,json,sizeA,sizeB,hasDirectory,null);
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json,long? sizeA,long? sizeB,bool hasDirectory,string packageCondition) {
            Append(path,alternatePath,category,contentKind,incomplete,json,sizeA,sizeB,hasDirectory,packageCondition,null);
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json,long? sizeA,long? sizeB,bool hasDirectory,string packageCondition,string definitionReview) {
            Append(path,alternatePath,category,contentKind,incomplete,json,sizeA,sizeB,hasDirectory,packageCondition,definitionReview,CancellationToken.None);
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json,long? sizeA,long? sizeB,bool hasDirectory,string packageCondition,string definitionReview,CancellationToken token) {
            lock(gate) {
                Check(false);
                try {
                    if(String.IsNullOrEmpty(path)||String.IsNullOrEmpty(category)||String.IsNullOrEmpty(json))
                        throw new ArgumentException("Index identity, category and payload required.");
                    if(rows.Count>=maxRecords) throw new IOException("Evidence record limit exceeded.");
                    VerifyLength();
                    long offset=expectedLength;
                    token.ThrowIfCancellationRequested();
                    // Large records use a bounded UTF-8 encoding buffer, not a second
                    // full logical byte array. Small records retain the cheap path.
                    byte[] bytes=null,hash=null,rawHash=null;
                    int originalLength,length;
                    bool compressed=false;
                    if(json.Length<2048){
                        bytes=Utf8.GetBytes(json);originalLength=bytes.Length;
                    }else originalLength=Utf8.GetByteCount(json);
                    length=originalLength;
                    long mark=Stopwatch.GetTimestamp();
                    if(compressRecords&&originalLength>=4096) {
                        long available=maxBytes-offset;
                        stream.Position=offset;
                        using(var packed=new CompressionCandidate(stream,Math.Min(available,(long)originalLength-1),token)) {
                            try {
                                using(var deflate=new DeflateStream(packed,CompressionLevel.Fastest,true))
                                    rawHash=ZipIntegrity.WriteUtf8Hash(deflate,json,originalLength,token);
                                if(packed.Count<originalLength){
                                    length=checked((int)packed.Count);
                                    if(length<=available){hash=packed.Finish();compressed=true;}
                                }
                            } finally {
                                if(!compressed){stream.SetLength(offset);stream.Position=offset;}
                            }
                        }
                    }
                    compressionTicks+=Stopwatch.GetTimestamp()-mark;
                    if(length>maxBytes-offset) throw new IOException(String.Format(System.Globalization.CultureInfo.InvariantCulture,
                        "Evidence byte limit exceeded. Used={0}; Next={1}; Limit={2}; Remaining={3} bytes. Logical next={4} bytes.",
                        offset,length,maxBytes,maxBytes-offset,originalLength));
                    token.ThrowIfCancellationRequested();
                    if(compressed) {
                        // Physical hash was computed during speculative writing;
                        // no second compressed buffer or copy to the backing store.
                        if(stream.Length!=offset+length)throw new IOException("Compressed evidence length mismatch.");
                    }else if(bytes!=null) {
                        mark=Stopwatch.GetTimestamp();
                        using(var sha=SHA256.Create())hash=sha.ComputeHash(bytes,0,length);
                        hashTicks+=Stopwatch.GetTimestamp()-mark;
                        mark=Stopwatch.GetTimestamp();
                        stream.Position=offset;
                        for(int pos=0;pos<length;){token.ThrowIfCancellationRequested();int n=Math.Min(65536,length-pos);stream.Write(bytes,pos,n);pos+=n;}
                        writeTicks+=Stopwatch.GetTimestamp()-mark;
                    }else{
                        // Direct uncompressed write also hashes the exact bytes.
                        mark=Stopwatch.GetTimestamp();
                        stream.Position=offset;
                        hash=ZipIntegrity.WriteUtf8Hash(stream,json,originalLength,token);
                        writeTicks+=Stopwatch.GetTimestamp()-mark;
                    }
                    token.ThrowIfCancellationRequested();
                    if(!compressed)rawHash=null;
                    expectedLength=offset+length;logicalLength+=originalLength;
                    rows.Add(new EvidenceIndexRow{Id=rows.Count+1,Path=path,AlternatePath=alternatePath,
                        Category=category,ContentKind=contentKind,PackageCondition=packageCondition,ReviewPriority=definitionReview,Incomplete=incomplete,SizeA=sizeA,SizeB=sizeB,HasDirectory=hasDirectory,Offset=offset,Length=length,PayloadHash=hash,LogicalLength=originalLength,LogicalHash=rawHash,Compressed=compressed});
                    int count;counts.TryGetValue(category,out count);counts[category]=count+1;
                } catch { faulted=true;throw; }
            }
        }
        // Preserve the existing per-record wire and physical/logical hashes,
        // without allocating a complete JSON string or UTF-8 byte array.
        private static byte[] CopyHash(Stream source,Stream target,int length,CancellationToken token) {
            byte[] buffer=new byte[65536];
            using(var sha=SHA256.Create()){
                int total=0;
                while(total<length){
                    token.ThrowIfCancellationRequested();
                    int n=source.Read(buffer,0,Math.Min(buffer.Length,length-total));
                    if(n<=0)throw new IOException("Incomplete evidence spool.");
                    sha.TransformBlock(buffer,0,n,buffer,0);
                    target.Write(buffer,0,n);total+=n;
                }
                if(source.ReadByte()!=-1)throw new IOException("Evidence spool length changed.");
                sha.TransformFinalBlock(new byte[0],0,0);return sha.Hash;
            }
        }
        // Independent frames preserve exact UTF-8 and permit authenticated ranges.
        private const int FrameBytes=1024*1024;
        public void AppendSpool(string path,string alternatePath,string category,string contentKind,bool incomplete,EvidenceJsonSpool spool,long? sizeA,long? sizeB,bool hasDirectory,string packageCondition,string definitionReview,CancellationToken token) {
            lock(gate){
                Check(false);long offset=expectedLength;
                try{
                    if(String.IsNullOrEmpty(path)||String.IsNullOrEmpty(category)||spool==null)throw new ArgumentException("Index identity and spool required.");
                    if(rows.Count>=maxRecords)throw new IOException("Evidence record limit exceeded.");
                    VerifyLength();token.ThrowIfCancellationRequested();
                    Stream source=spool.OpenRead();
                    long originalLength=source.Length,pos=0;
                    if(originalLength<1||originalLength>EvidenceJsonSpool.MaxLogicalRecordBytes)throw new IOException("Invalid logical record length.");
                    var segments=spool.CopySegments();
                    foreach(var segment in segments.Values)
                        if(segment.Offset<0||segment.Length<1||segment.Offset>originalLength-segment.Length)
                            throw new IOException("Evidence segment outside record.");
                    var frames=new List<EvidenceFrame>();
                    byte[] raw=new byte[(int)Math.Min(FrameBytes,originalLength)];
                    stream.Position=offset;
                    using(var whole=SHA256.Create()){
                        while(pos<originalLength){
                            token.ThrowIfCancellationRequested();
                            int n=(int)Math.Min(raw.Length,originalLength-pos),filled=0;
                            while(filled<n){
                                token.ThrowIfCancellationRequested();
                                int got=source.Read(raw,filled,n-filled);
                                if(got<=0)throw new IOException("Incomplete evidence spool.");
                                filled+=got;
                            }
                            long mark=Stopwatch.GetTimestamp();
                            byte[] logicalHash;
                            using(var sha=SHA256.Create())logicalHash=sha.ComputeHash(raw,0,n);
                            whole.TransformBlock(raw,0,n,raw,0);
                            hashTicks+=Stopwatch.GetTimestamp()-mark;
                            byte[] physical=raw;int physicalCount=n;bool compressed=false;
                            mark=Stopwatch.GetTimestamp();
                            if(compressRecords&&n>=4096){
                                using(var packed=new MemoryStream()){
                                    using(var deflate=new DeflateStream(packed,CompressionLevel.Fastest,true))
                                        deflate.Write(raw,0,n);
                                    if(packed.Length<n){physical=packed.ToArray();physicalCount=physical.Length;compressed=true;}
                                }
                            }
                            compressionTicks+=Stopwatch.GetTimestamp()-mark;
                            long physicalOffset=stream.Position;
                            if(physicalCount>maxBytes-physicalOffset)
                                throw new IOException(String.Format(System.Globalization.CultureInfo.InvariantCulture,
                                    "Evidence byte limit exceeded. Used={0}; Next={1}; Limit={2}; Remaining={3} bytes. Logical next={4} bytes.",
                                    physicalOffset,physicalCount,maxBytes,maxBytes-physicalOffset,n));
                            byte[] physicalHash=logicalHash;
                            if(compressed){
                                mark=Stopwatch.GetTimestamp();
                                using(var sha=SHA256.Create())physicalHash=sha.ComputeHash(physical,0,physicalCount);
                                hashTicks+=Stopwatch.GetTimestamp()-mark;
                            }
                            mark=Stopwatch.GetTimestamp();stream.Write(physical,0,physicalCount);writeTicks+=Stopwatch.GetTimestamp()-mark;
                            frames.Add(new EvidenceFrame{PhysicalOffset=physicalOffset,PhysicalLength=physicalCount,LogicalOffset=pos,LogicalLength=n,Compressed=compressed,PhysicalHash=physicalHash,LogicalHash=logicalHash});
                            pos+=n;
                        }
                        if(source.ReadByte()!=-1||source.Length!=originalLength)throw new IOException("Evidence spool length changed.");
                        whole.TransformFinalBlock(new byte[0],0,0);token.ThrowIfCancellationRequested();
                        long length=stream.Position-offset;
                        if(stream.Length!=offset+length)throw new IOException("Evidence spool write length mismatch.");
                        var row=new EvidenceIndexRow{Id=rows.Count+1,Path=path,AlternatePath=alternatePath,Category=category,ContentKind=contentKind,PackageCondition=packageCondition,ReviewPriority=definitionReview,Incomplete=incomplete,SizeA=sizeA,SizeB=sizeB,HasDirectory=hasDirectory,Offset=offset,Length=length,LogicalLength=originalLength,LogicalHash=whole.Hash,Frames=frames.ToArray(),Segments=segments};
                        rows.Add(row);expectedLength=offset+length;logicalLength+=originalLength;
                        frameCount+=frames.Count;segmentCount+=segments.Count;framedRecords++;
                    }
                    int count;counts.TryGetValue(category,out count);counts[category]=count+1;
                }catch{
                    faulted=true;try{stream.SetLength(offset);stream.Position=offset;}catch{}
                    throw;
                }
            }
        }
        public string[] SegmentKeys(int id){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var segments=rows[id-1].Segments;
                if(segments==null)return new string[0];
                var keys=new List<string>(segments.Keys);keys.Sort(StringComparer.Ordinal);return keys.ToArray();
            }
        }
        public bool HasSegment(int id,string key){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                return key!=null&&rows[id-1].Segments!=null&&rows[id-1].Segments.ContainsKey(key);
            }
        }
        // One bounded pair of buffers per query, reused across all frames.
        // Never hash padding outside the recorded physical/logical length.
        private sealed class FrameBuffers {
            internal readonly byte[] Physical,Logical;
            internal FrameBuffers(int capacity){Physical=new byte[capacity];Logical=new byte[capacity];}
        }
        private byte[] ReadFrame(EvidenceFrame frame,FrameBuffers buffers,CancellationToken token){
            token.ThrowIfCancellationRequested();
            byte[] physical=buffers.Physical;stream.Position=frame.PhysicalOffset;
            if(frame.PhysicalLength<1||frame.PhysicalLength>physical.Length||frame.LogicalLength<1||frame.LogicalLength>buffers.Logical.Length)
                throw new IOException("Invalid evidence frame length.");
            int filled=0;
            while(filled<frame.PhysicalLength){
                token.ThrowIfCancellationRequested();
                int n=stream.Read(physical,filled,frame.PhysicalLength-filled);
                if(n<=0)throw new IOException("Incomplete evidence frame.");
                filled+=n;
            }
            using(var sha=SHA256.Create())VerifyHash(sha.ComputeHash(physical,0,frame.PhysicalLength),frame.PhysicalHash,"Evidence frame payload hash mismatch.");
            if(!frame.Compressed){
                if(frame.PhysicalLength!=frame.LogicalLength)throw new IOException("Invalid uncompressed frame length.");
                return physical;
            }
            byte[] raw=buffers.Logical;
            using(var packed=new MemoryStream(physical,0,frame.PhysicalLength,false))
            using(var deflate=new DeflateStream(packed,CompressionMode.Decompress)){
                filled=0;
                while(filled<frame.LogicalLength){
                    token.ThrowIfCancellationRequested();
                    int n=deflate.Read(raw,filled,frame.LogicalLength-filled);
                    if(n<=0)throw new IOException("Incomplete compressed frame.");
                    filled+=n;
                }
                if(deflate.ReadByte()!=-1)throw new IOException("Evidence frame exceeds logical length.");
            }
            using(var sha=SHA256.Create())VerifyHash(sha.ComputeHash(raw,0,frame.LogicalLength),frame.LogicalHash,"Evidence frame logical hash mismatch.");
            return raw;
        }
        // Strings are only a bounded projection, never the representation of a large record.
        public const long MaxMaterializedEvidenceBytes=536870912L;
        private static void RequireMaterializable(long length){
            if(length>MaxMaterializedEvidenceBytes)throw new InvalidOperationException("Evidence exceeds the materialized view limit; use authenticated pages or streamed export.");
        }
        private string ReadFramedRange(EvidenceIndexRow row,long offset,long length,bool whole,CancellationToken token){
            if(offset<0||length<1||offset>row.LogicalLength-length)throw new IOException("Invalid evidence range.");
            RequireMaterializable(length);
            long end=offset+length,pos=offset;
            var decoder=Utf8.GetDecoder();
            var result=new StringBuilder((int)Math.Min(length,65536));
            char[] chars=new char[Utf8.GetMaxCharCount((int)Math.Min(FrameBytes,length))];
            var buffers=new FrameBuffers((int)Math.Min(FrameBytes,row.LogicalLength));
            using(var sha=whole?SHA256.Create():null){
                for(int i=checked((int)(offset/FrameBytes));i<row.Frames.Length&&pos<end;i++){
                    var frame=row.Frames[i];byte[] raw=ReadFrame(frame,buffers,token);
                    long relative=pos-frame.LogicalOffset;
                    if(relative<0||relative>=frame.LogicalLength)throw new IOException("Evidence frame range mismatch.");
                    int start=(int)relative,n=(int)Math.Min(frame.LogicalLength-relative,end-pos);
                    if(start<0||n<=0)throw new IOException("Evidence frame range mismatch.");
                    if(sha!=null)sha.TransformBlock(raw,start,n,raw,start);
                    pos+=n;int count=decoder.GetChars(raw,start,n,chars,0,pos==end);
                    result.Append(chars,0,count);
                }
                if(pos!=end)throw new IOException("Incomplete evidence range.");
                if(sha!=null){sha.TransformFinalBlock(new byte[0],0,0);VerifyHash(sha.Hash,row.LogicalHash,"Evidence record logical hash mismatch.");}
            }
            token.ThrowIfCancellationRequested();return result.ToString();
        }
        public DiffLayoutIndex GetDiffNavigationLayout(int id,string key,bool fold,bool split,int context,CancellationToken token){
            lock(gate){
                Check(true);token.ThrowIfCancellationRequested();
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                EvidenceRange range;var segments=rows[id-1].Segments;
                if(key==null||segments==null||!segments.TryGetValue(key,out range)||range.Navigation==null)return null;
                VerifyLength();
                return DiffNavigationBuilder.Build(range.Navigation,fold,split,context,token);
            }
        }
        public EvidenceDiffSegment GetDiffSegment(int id,string key){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];EvidenceRange range;
                if(key==null||row.Segments==null||!row.Segments.TryGetValue(key,out range)||range.DiffRows<0)return null;
                return new EvidenceDiffSegment{Key=key,RowCount=range.DiffRows,Reviewable=range.Reviewable};
            }
        }
        // A projection is not the canonical record. Only the indexed diff row
        // arrays are replaced by []. Every byte returned is authenticated.
        // The last verified frame is reused across adjacent visible ranges.
        private sealed class ProjectionCursor {
            internal int Index=-1;
            internal byte[] Raw;
            internal readonly FrameBuffers Buffers;
            internal ProjectionCursor(int capacity){Buffers=new FrameBuffers(capacity);}
        }
        private void AppendVisible(EvidenceIndexRow row,long start,long end,StringBuilder result,ProjectionCursor cursor,char[] chars,CancellationToken token){
            if(start==end)return;
            var decoder=Utf8.GetDecoder();
            long pos=start;
            while(pos<end){
                token.ThrowIfCancellationRequested();
                int i=checked((int)(pos/FrameBytes));
                if(i>=row.Frames.Length)throw new IOException("Projection outside evidence.");
                if(cursor.Index!=i){cursor.Raw=ReadFrame(row.Frames[i],cursor.Buffers,token);cursor.Index=i;}
                long relative=pos-row.Frames[i].LogicalOffset;
                if(relative<0||relative>=row.Frames[i].LogicalLength)throw new IOException("Projection frame mismatch.");
                int offset=(int)relative;
                int n=(int)Math.Min(row.Frames[i].LogicalLength-relative,end-pos);
                if(offset<0||n<=0)throw new IOException("Projection frame mismatch.");
                pos+=n;
                int count=decoder.GetChars(cursor.Raw,offset,n,chars,0,pos==end);
                result.Append(chars,0,count);
            }
        }
        public EvidenceArraySegment GetArraySegment(int id,string key){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                EvidenceRange range;var segments=rows[id-1].Segments;
                if(key==null||segments==null||!segments.TryGetValue(key,out range)||range.ArrayRows<0)return null;
                return new EvidenceArraySegment{Key=key,RowCount=range.ArrayRows,ChunkCount=range.ArrayChunks};
            }
        }
        public string ReadArrayChunk(int id,string key,int chunk,CancellationToken token){
            lock(gate){
                var info=GetArraySegment(id,key);
                if(info==null||chunk<0||chunk>=info.ChunkCount)throw new ArgumentOutOfRangeException("chunk");
                return "["+ReadSegment(id,key+"/@"+chunk.ToString(System.Globalization.CultureInfo.InvariantCulture),token)+"]";
            }
        }
        public string ReadMemberDiffProjection(int id,CancellationToken token){return ReadDetailProjection(id,false,token);}
        // Large partial-history literal strings are independently indexed.
        // Preserve the exact canonical JSON, omit only from the UI projection.
        private static bool IsDeferredHistoryLiteral(string key,EvidenceRange range){
            return range.Length>65536L&&
                (key.EndsWith("/historyA/literalText",StringComparison.Ordinal)||
                 key.EndsWith("/historyB/literalText",StringComparison.Ordinal));
        }
        public string[] DeferredHistoryLiteralKeys(int id){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var keys=new List<string>();var segments=rows[id-1].Segments;
                if(segments!=null)foreach(var kv in segments)if(IsDeferredHistoryLiteral(kv.Key,kv.Value))keys.Add(kv.Key);
                keys.Sort(StringComparer.Ordinal);return keys.ToArray();
            }
        }
        public long SegmentLogicalBytes(int id,string key){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                EvidenceRange range;var segments=rows[id-1].Segments;
                if(key==null||segments==null||!segments.TryGetValue(key,out range))throw new ArgumentException("Evidence segment not indexed.");
                return range.Length;
            }
        }
        private sealed class DetailOmission {
            internal EvidenceRange Range;
            internal string Replacement;
        }
        // Same omission plan for diagnostics and authenticated projection.
        private List<DetailOmission> DetailOmissions(EvidenceIndexRow row,bool supplementary,out long visible){
            var omissions=new List<DetailOmission>();
            if(row.Segments!=null)foreach(var kv in row.Segments){
                var range=kv.Value;
                string replacement=range.DiffRows>0||(supplementary&&range.Supplementary&&range.ArrayRows>0)?"[]":
                    supplementary&&IsDeferredHistoryLiteral(kv.Key,range)?"null":null;
                if(replacement!=null)omissions.Add(new DetailOmission{Range=range,Replacement=replacement});
            }
            omissions.Sort(delegate(DetailOmission a,DetailOmission b){return a.Range.Offset.CompareTo(b.Range.Offset);});
            visible=row.LogicalLength;long previousEnd=0;
            foreach(var omission in omissions){
                var range=omission.Range;
                if(range.Offset<previousEnd||range.Length<1||range.Offset>row.LogicalLength-range.Length){
                    faulted=true;throw new IOException("Overlapping or invalid projection range.");
                }
                previousEnd=range.Offset+range.Length;visible=checked(visible-range.Length+omission.Replacement.Length);
            }
            return omissions;
        }
        public long DetailProjectionLogicalBytes(int id,bool supplementary){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                long visible;DetailOmissions(rows[id-1],supplementary,out visible);return visible;
            }
        }
        public string ReadDetailProjection(int id,bool supplementary,CancellationToken token){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];long visible;
                var omissions=DetailOmissions(row,supplementary,out visible);
                if(omissions.Count==0)return Read(id,token);
                RequireMaterializable(visible);
                try{
                    VerifyLength();token.ThrowIfCancellationRequested();
                    int capacity=(int)Math.Min(FrameBytes,row.LogicalLength);
                    var text=new StringBuilder();var cursor=new ProjectionCursor(capacity);
                    char[] chars=new char[Utf8.GetMaxCharCount(capacity)];
                    long pos=0;
                    foreach(var omission in omissions){
                        var range=omission.Range;
                        if(range.Offset<pos||range.Length<1||range.Offset>row.LogicalLength-range.Length)
                            throw new IOException("Overlapping or invalid projection range.");
                        AppendVisible(row,pos,range.Offset,text,cursor,chars,token);
                        text.Append(omission.Replacement);pos=range.Offset+range.Length;
                    }
                    AppendVisible(row,pos,row.LogicalLength,text,cursor,chars,token);
                    token.ThrowIfCancellationRequested();return text.ToString();
                }catch(OperationCanceledException){if(!token.IsCancellationRequested)faulted=true;throw;}
                catch{faulted=true;throw;}
            }
        }
        // Byte-aligned windows in the original JSON, not independently valid
        // JSON documents. Round shared boundaries back to the UTF-8 lead byte
        // so concatenating adjacent pages reproduces the exact text.
        public const int EvidenceTextPageBytes=65536;
        private long TextBoundary(EvidenceIndexRow row,long position,long floor,long ceiling,ProjectionCursor cursor,CancellationToken token){
            if(position==floor||position==ceiling)return position;
            int moved=0;
            while(position>floor){
                token.ThrowIfCancellationRequested();
                int index=checked((int)(position/FrameBytes));
                var frame=row.Frames[index];
                if(cursor.Index!=index){cursor.Raw=ReadFrame(frame,cursor.Buffers,token);cursor.Index=index;}
                int relative=checked((int)(position-frame.LogicalOffset));
                if(relative<0||relative>=frame.LogicalLength)throw new IOException("Evidence text boundary outside frame.");
                if((cursor.Raw[relative]&0xc0)!=0x80)return position;
                position--;if(++moved>3)throw new IOException("Invalid UTF-8 evidence boundary.");
            }
            return position;
        }
        public EvidenceTextPage ReadEvidenceTextPage(int id,string key,int pageIndex,CancellationToken token){
            lock(gate){
                Check(true);token.ThrowIfCancellationRequested();
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];long offset=0,length=row.LogicalLength;
                if(!String.IsNullOrEmpty(key)){
                    EvidenceRange range;
                    if(row.Segments==null||!row.Segments.TryGetValue(key,out range))throw new ArgumentException("Evidence segment not indexed.");
                    offset=range.Offset;length=range.Length;
                }
                int pages=checked((int)((length+EvidenceTextPageBytes-1)/EvidenceTextPageBytes));
                if(pageIndex<0||pageIndex>=pages)throw new ArgumentOutOfRangeException("pageIndex");
                if(row.Frames==null)throw new InvalidOperationException("Paged text requires framed evidence.");
                try{
                    VerifyLength();
                    int capacity=(int)Math.Min(FrameBytes,row.LogicalLength);
                    var cursor=new ProjectionCursor(capacity);
                    long limit=offset+length;
                    long start=TextBoundary(row,offset+(long)pageIndex*EvidenceTextPageBytes,offset,limit,cursor,token);
                    long end=TextBoundary(row,Math.Min(limit,offset+(long)(pageIndex+1)*EvidenceTextPageBytes),offset,limit,cursor,token);
                    if(end<=start)throw new IOException("Invalid evidence text page.");
                    var text=new StringBuilder(EvidenceTextPageBytes);
                    AppendVisible(row,start,end,text,cursor,new char[Utf8.GetMaxCharCount(capacity)],token);
                    token.ThrowIfCancellationRequested();
                    return new EvidenceTextPage{Text=text.ToString(),PageIndex=pageIndex,PageCount=pages,StartByte=start-offset,EndByte=end-offset,TotalBytes=length};
                }catch(OperationCanceledException){if(!token.IsCancellationRequested)faulted=true;throw;}
                catch{faulted=true;throw;}
            }
        }
        public long RecordLogicalBytes(int id){
            lock(gate){Check(true);if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");return rows[id-1].LogicalLength;}
        }
        // The target is an unpublished staging stream. If any validation fails,
        // the caller must discard it; no bytes are returned as a verified export.
        public string CopyRecordTo(int id,Stream target,CancellationToken token){
            if(target==null||!target.CanWrite||Object.ReferenceEquals(target,stream))throw new ArgumentException("Independent writable target required.");
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];token.ThrowIfCancellationRequested();
                if(row.Frames==null){
                    // Reference records retain the original compatibility path.
                    string json=Read(id,token);
                    return ZipIntegrity.WriteUtf8(target,json,checked((int)row.LogicalLength),token);
                }
                bool writing=false;
                try{
                    VerifyLength();
                    var buffers=new FrameBuffers((int)Math.Min(FrameBytes,row.LogicalLength));
                    using(var sha=SHA256.Create()){
                        long total=0;
                        foreach(var frame in row.Frames){
                            token.ThrowIfCancellationRequested();
                            if(frame.LogicalOffset!=total||frame.LogicalLength>row.LogicalLength-total)throw new IOException("Evidence frame sequence mismatch.");
                            byte[] raw=ReadFrame(frame,buffers,token);
                            sha.TransformBlock(raw,0,frame.LogicalLength,raw,0);
                            writing=true;target.Write(raw,0,frame.LogicalLength);writing=false;
                            total+=frame.LogicalLength;
                        }
                        if(total!=row.LogicalLength)throw new IOException("Incomplete evidence record.");
                        sha.TransformFinalBlock(new byte[0],0,0);
                        VerifyHash(sha.Hash,row.LogicalHash,"Evidence record logical hash mismatch.");
                        token.ThrowIfCancellationRequested();
                        return BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant();
                    }
                }catch(OperationCanceledException){if(!token.IsCancellationRequested&&!writing)faulted=true;throw;}
                catch{if(!writing)faulted=true;throw;}
            }
        }
        public string ReadSegment(int id,string key,CancellationToken token){
            lock(gate){
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];EvidenceRange range;
                if(key==null||row.Segments==null||!row.Segments.TryGetValue(key,out range))throw new ArgumentException("Evidence segment not indexed.");
                RequireMaterializable(range.Length);
                try{VerifyLength();return ReadFramedRange(row,range.Offset,range.Length,false,token);}
                catch(OperationCanceledException){if(!token.IsCancellationRequested)faulted=true;throw;}
                catch{faulted=true;throw;}
            }
        }
        // Coordinator attaches only the compact observed decision before sealing.
        // No source access and no mutation after publication.
        public void SetLastScanInvestigation(int id,string decision) { SetLastScanInvestigation(id,decision,null); }
        public void SetLastScanInvestigation(int id,string decision,string correspondence) { SetLastScanInvestigation(id,decision,correspondence,false); }
        public void SetLastScanInvestigation(int id,string decision,string correspondence,bool investigationIncomplete) {
            lock(gate) {
                Check(false);
                if(id<1||id!=rows.Count||rows[id-1].ScanInvestigation!=null)throw new InvalidOperationException("Invalid investigation index identity.");
                if(decision!="Match"&&decision!="NoMatch"&&decision!="Indeterminate"&&decision!="NotApplicable")throw new ArgumentException("Investigation decision");
                if(correspondence!=null&&correspondence.Length>512)throw new ArgumentException("Correspondence summary limit");
                rows[id-1].ScanInvestigation=decision;
                rows[id-1].ScanCorrespondence=correspondence;
                rows[id-1].InvestigationIncomplete=investigationIncomplete || decision=="Indeterminate";
            }
        }
        public void Seal(int expectedCount) {
            lock(gate) {
                Check(false);
                if(expectedCount!=rows.Count) { faulted=true;throw new IOException("Evidence count mismatch."); }
                try { stream.Flush();VerifyLength();sealedStore=true; } catch { faulted=true;throw; }
            }
        }
        public Dictionary<string,int> Counts() {
            lock(gate) {
                Check(true);return new Dictionary<string,int>(counts,StringComparer.Ordinal);
            }
        }
        // Directory totals count index rows, not bytes; an ambiguous row is counted
        // once even if both paths fall under the same directory.
        private static bool Under(string path,string directory) {
            if(path==null)return false;
            if(directory.Length==0)return true;
            return path.StartsWith(directory+"\\",StringComparison.Ordinal);
        }
        public Dictionary<string,int> DirectoryCounts(string directory) {
            lock(gate) {
                Check(true);
                if(directory==null)directory="";
                if(directory.StartsWith("\\",StringComparison.Ordinal)||directory.EndsWith("\\",StringComparison.Ordinal)||
                    directory.IndexOf('/')>=0)throw new ArgumentException("Relative directory required.");
                if(directory.Length>0)foreach(string part in directory.Split('\\'))
                    if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
                var result=new Dictionary<string,int>(StringComparer.Ordinal);
                foreach(var row in rows) {
                    if(!Under(row.Path,directory)&&!Under(row.AlternatePath,directory))continue;
                    int count;result.TryGetValue(row.Category,out count);result[row.Category]=count+1;
                }
                return result;
            }
        }
        private static bool DirectChild(string path,string directory) {
            if(!Under(path,directory))return false;
            int start=directory.Length==0?0:directory.Length+1;
            return path.IndexOf('\\',start)<0;
        }
        public int DirectoryChildCount(string directory) {
            lock(gate) {
                Check(true);if(directory==null)directory="";
                int count=0;foreach(var row in rows)if(DirectChild(row.Path,directory))count++;
                return count;
            }
        }
        // Children of a real directory prefix; no invented folders or case folding.
        public EvidenceIndexRow[] DirectoryPage(string directory,int offset,int limit) {
            lock(gate) {
                Check(true);
                if(directory==null)directory="";
                if(offset<0||limit<1||limit>500)throw new ArgumentOutOfRangeException("page");
                if(directory.IndexOf('/')>=0||directory.IndexOf(':')>=0)throw new ArgumentException("Relative directory required.");
                if(directory.Length>0)foreach(string part in directory.Split('\\'))
                    if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
                var result=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!DirectChild(row.Path,directory))continue;
                    if(offset>0){offset--;continue;}
                    result.Add(row);if(result.Count==limit)break;
                }
                return result.ToArray();
            }
        }
        // Folder-only children for the lazy tree. No filesystem consultation.
        public int DirectoryFolderCount(string directory) {
            lock(gate) {
                Check(true);ValidateDirectory(directory);
                int count=0;
                foreach(var row in rows)
                    if(row.HasDirectory&&DirectChild(row.Path,directory))count++;
                return count;
            }
        }
        private static void ValidateDirectory(string directory) {
            if(directory==null)throw new ArgumentNullException("directory");
            if(directory.IndexOf('/')>=0||directory.IndexOf(':')>=0)throw new ArgumentException("Relative directory required.");
            if(directory.Length>0)foreach(string part in directory.Split('\\'))
                if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
        }
        public EvidenceIndexRow[] DirectoryFolderPage(string directory,int offset,int limit) {
            lock(gate) {
                Check(true);ValidateDirectory(directory);
                if(offset<0||limit<1||limit>500)throw new ArgumentOutOfRangeException("page");
                var result=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!row.HasDirectory||!DirectChild(row.Path,directory))continue;
                    if(offset>0){offset--;continue;}
                    result.Add(row);if(result.Count==limit)break;
                }
                return result.ToArray();
            }
        }
        public int MatchCount(string category,string query,string contentKind,bool incompleteOnly) {
            lock(gate) {
                Check(true);int count=0;
                foreach(var row in rows) if(Matches(row,category,query,contentKind,incompleteOnly)) count++;
                return count;
            }
        }
        private static bool Matches(EvidenceIndexRow row,string category,string query,string contentKind,bool incompleteOnly) {
            if(category=="ExceptEqual") {
                if(row.Category=="Equal"||row.Category=="Directory")return false;
            } else if(!String.IsNullOrEmpty(category)&&!String.Equals(category,row.Category,StringComparison.Ordinal)) return false;
            if(!String.IsNullOrEmpty(contentKind)&&!String.Equals(contentKind,row.ContentKind,StringComparison.Ordinal)) return false;
            if(incompleteOnly&&!row.Incomplete&&!row.InvestigationIncomplete) return false;
            return String.IsNullOrEmpty(query)||row.Path.IndexOf(query,StringComparison.OrdinalIgnoreCase)>=0||
                (row.AlternatePath!=null&&row.AlternatePath.IndexOf(query,StringComparison.OrdinalIgnoreCase)>=0);
        }
        // Search is display-only case-insensitive substring; comparison identity stays ordinal.
        // Offset is applied after filtering, no materialization of all matching payloads.
        public EvidenceIndexRow[] Page(string category,string query,bool incompleteOnly,int offset,int limit) {
            return Page(category,query,null,incompleteOnly,offset,limit);
        }
        public EvidenceIndexRow[] Page(string category,string query,string contentKind,bool incompleteOnly,int offset,int limit) {
            lock(gate) {
                Check(true);
                if(offset<0||limit<1||limit>500) throw new ArgumentOutOfRangeException("page");
                var found=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!Matches(row,category,query,contentKind,incompleteOnly))continue;
                    if(offset>0) { offset--;continue; }
                    found.Add(row);if(found.Count==limit) break;
                }
                return found.ToArray();
            }
        }
        // Display-only predicates, separate from ordinal pairing identity.
        private static bool SearchText(string path,string query,bool nameOnly,string mode,bool caseSensitive) {
            if(path==null)return false;
            if(nameOnly)path=Path.GetFileName(path);
            var comparison=caseSensitive?StringComparison.Ordinal:StringComparison.OrdinalIgnoreCase;
            if(mode=="Exact")return String.Equals(path,query,comparison);
            if(mode=="Starts")return path.StartsWith(query,comparison);
            if(mode=="Ends")return path.EndsWith(query,comparison);
            return path.IndexOf(query,comparison)>=0;
        }
        private static bool QueryMatches(EvidenceIndexRow row,string category,string query,string contentKind,bool incompleteOnly,
            string packageCondition,bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,string reviewPriority,string scanInvestigation) {
            if(!String.IsNullOrEmpty(scanInvestigation)&&!String.Equals(row.ScanInvestigation,scanInvestigation,StringComparison.Ordinal))return false;
            bool disregarded = row.Category=="Different" && !row.Incomplete && (row.ReviewPriority=="ReviewRecommendedVersion" || row.ReviewPriority=="ReviewRecommendedEol" || row.ReviewPriority=="ReviewRecommendedVersionEol");
            if(reviewPriority=="ReviewRelevant") { if(disregarded)return false; }
            else if(reviewPriority=="ReviewDisregarded") { if(!disregarded)return false; }
            else if(!String.IsNullOrEmpty(reviewPriority)&&!String.Equals(row.ReviewPriority,reviewPriority,StringComparison.Ordinal))return false;
            if(!Matches(row,category,null,contentKind,incompleteOnly))return false;
            if(!String.IsNullOrEmpty(packageCondition)&&!String.Equals(row.PackageCondition,packageCondition,StringComparison.Ordinal))return false;
            if(folderOnly&&!DirectChild(row.Path,directory))return false;
            return String.IsNullOrEmpty(query)||SearchText(row.Path,query,nameOnly,mode,caseSensitive)||
                SearchText(row.AlternatePath,query,nameOnly,mode,caseSensitive);
        }
        private static void ValidateQuery(bool folderOnly,string directory,string mode) {
            if(folderOnly)ValidateDirectory(directory);
            if(mode!="Contains"&&mode!="Exact"&&mode!="Starts"&&mode!="Ends")throw new ArgumentException("Search mode");
        }
        public int QueryCount(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive) {
            return QueryCount(category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,null);
        }
        public int QueryCount(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,string reviewPriority) {
            return QueryCount(category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,reviewPriority,null);
        }
        public int QueryCount(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,string reviewPriority,string scanInvestigation) {
            lock(gate) {
                Check(true);ValidateQuery(folderOnly,directory,mode);int count=0;
                foreach(var row in rows)if(QueryMatches(row,category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,reviewPriority,scanInvestigation))count++;
                return count;
            }
        }
        public EvidenceIndexRow[] QueryPage(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,int offset,int limit) {
            return QueryPage(category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,offset,limit,null);
        }
        public EvidenceIndexRow[] QueryPage(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,int offset,int limit,string reviewPriority) {
            return QueryPage(category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,offset,limit,reviewPriority,null);
        }
        public EvidenceIndexRow[] QueryPage(string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,int offset,int limit,string reviewPriority,string scanInvestigation) {
            lock(gate) {
                Check(true);ValidateQuery(folderOnly,directory,mode);
                if(offset<0||limit<1||limit>500)throw new ArgumentOutOfRangeException("page");
                var result=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!QueryMatches(row,category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,reviewPriority,scanInvestigation))continue;
                    if(offset>0){offset--;continue;}
                    result.Add(row);if(result.Count==limit)break;
                }
                return result.ToArray();
            }
        }
        // One pass per category; no payload reads and no quadratic pagination.
        public string[] ChangedPaths(string target,string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive) {
            return ChangedPaths(target,category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,null);
        }
        public string[] ChangedPaths(string target,string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,string reviewPriority) {
            return ChangedPaths(target,category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,reviewPriority,null);
        }
        public string[] ChangedPaths(string target,string category,string query,string contentKind,bool incompleteOnly,string packageCondition,
            bool folderOnly,string directory,bool nameOnly,string mode,bool caseSensitive,string reviewPriority,string scanInvestigation) {
            if(target!="Different"&&target!="OnlyA"&&target!="OnlyB")throw new ArgumentException("List category");
            lock(gate) {
                Check(true);ValidateQuery(folderOnly,directory,mode);
                var result=new List<string>();
                foreach(var row in rows) {
                    if(row.Category!=target||row.HasDirectory||row.Incomplete)continue;
                    if(QueryMatches(row,category,query,contentKind,incompleteOnly,packageCondition,folderOnly,directory,nameOnly,mode,caseSensitive,reviewPriority,scanInvestigation))
                        result.Add(row.Path);
                }
                result.Sort(StringComparer.Ordinal);
                return result.ToArray();
            }
        }
        public string Read(int id) { return Read(id,CancellationToken.None); }
        // A bounded read window hashes exactly the consumed physical record,
        // without allocating a compressed record-sized byte array.
        private sealed class RecordWindow : Stream {
            private readonly Stream source;
            private readonly int length;
            private readonly CancellationToken token;
            private readonly SHA256 sha=SHA256.Create();
            private int used;
            public RecordWindow(Stream source,long offset,int length,CancellationToken token){
                this.source=source;this.length=length;this.token=token;source.Position=offset;
            }
            public override int Read(byte[] buffer,int offset,int count){
                token.ThrowIfCancellationRequested();
                if(used==length||count==0)return 0;
                int n=source.Read(buffer,offset,Math.Min(count,length-used));
                if(n<=0)throw new IOException("Incomplete evidence stream.");
                sha.TransformBlock(buffer,offset,n,buffer,offset);used+=n;return n;
            }
            public byte[] Finish(){
                byte[] buffer=new byte[65536];
                while(used<length)Read(buffer,0,buffer.Length);
                token.ThrowIfCancellationRequested();sha.TransformFinalBlock(new byte[0],0,0);return sha.Hash;
            }
            public override bool CanRead {get{return true;}}
            public override bool CanSeek {get{return false;}}
            public override bool CanWrite {get{return false;}}
            public override long Length {get{return length;}}
            public override long Position {get{return used;}set{throw new NotSupportedException();}}
            public override void Flush(){}
            public override void Write(byte[] b,int o,int n){throw new NotSupportedException();}
            public override long Seek(long n,SeekOrigin origin){throw new NotSupportedException();}
            public override void SetLength(long n){throw new NotSupportedException();}
            protected override void Dispose(bool disposing){if(disposing)sha.Dispose();base.Dispose(disposing);}
        }
        private static void VerifyHash(byte[] actual,byte[] expected,string message){
            int difference=0;
            if(actual==null||expected==null||actual.Length!=expected.Length)throw new IOException(message);
            for(int i=0;i<actual.Length;i++)difference|=actual[i]^expected[i];
            if(difference!=0)throw new IOException(message);
        }
        private static string DecodeRecord(Stream source,int length,byte[] expected,CancellationToken token){
            byte[] bytes=new byte[65536];
            char[] chars=new char[Utf8.GetMaxCharCount(bytes.Length)];
            Decoder decoder=Utf8.GetDecoder();
            var text=new StringBuilder((int)Math.Min(length,65536));
            using(var sha=SHA256.Create()){
                int total=0;
                while(total<length){
                    token.ThrowIfCancellationRequested();
                    int n=source.Read(bytes,0,Math.Min(bytes.Length,length-total));
                    if(n<=0)throw new IOException("Incomplete logical evidence.");
                    sha.TransformBlock(bytes,0,n,bytes,0);total+=n;
                    int count=decoder.GetChars(bytes,0,n,chars,0,total==length);
                    text.Append(chars,0,count);
                }
                if(source.ReadByte()!=-1)throw new IOException("Evidence exceeds recorded logical length.");
                sha.TransformFinalBlock(new byte[0],0,0);
                VerifyHash(sha.Hash,expected,"Logical evidence payload hash mismatch.");
                token.ThrowIfCancellationRequested();return text.ToString();
            }
        }
        public string Read(int id,CancellationToken token) {
            lock(gate) {
                Check(true);
                if(id<1||id>rows.Count)throw new ArgumentOutOfRangeException("id");
                var row=rows[id-1];RequireMaterializable(row.LogicalLength);
                try{
                    VerifyLength();token.ThrowIfCancellationRequested();
                    if(row.Frames!=null)return ReadFramedRange(row,0,row.LogicalLength,true,token);
                    // Authenticate compressed bytes before decompression, then hash
                    // the exact window again while decoding. The second check also
                    // guards against a changed backing between the two passes.
                    if(row.Compressed){
                        using(var verify=new RecordWindow(stream,row.Offset,checked((int)row.Length),token))
                            VerifyHash(verify.Finish(),row.PayloadHash,"Evidence payload hash mismatch.");
                    }
                    using(var window=new RecordWindow(stream,row.Offset,checked((int)row.Length),token)){
                        string result;
                        if(row.Compressed){
                            using(var deflate=new DeflateStream(window,CompressionMode.Decompress,true))
                                result=DecodeRecord(deflate,checked((int)row.LogicalLength),row.LogicalHash,token);
                        }else result=DecodeRecord(window,checked((int)row.LogicalLength),row.PayloadHash,token);
                        VerifyHash(window.Finish(),row.PayloadHash,"Evidence payload hash mismatch.");
                        token.ThrowIfCancellationRequested();return result;
                    }
                }catch(OperationCanceledException){if(!token.IsCancellationRequested)faulted=true;throw;}
                catch{faulted=true;throw;}
            }
        }
        public void Dispose() {
            lock(gate) {
                if(disposed)return;
                disposed=true;rows.Clear();counts.Clear();stream.Dispose();
            }
        }
    }
}
