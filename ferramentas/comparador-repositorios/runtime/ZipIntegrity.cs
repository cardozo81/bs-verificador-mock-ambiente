// Conservative classic ZIP directory validation. Compression stays in native
// .NET ZipArchive; this checks CRC and local/central agreement independently.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Security.Cryptography;
using System.Threading;
using System.Diagnostics;
namespace CentralBC.Comparator {
    public sealed class ZipRecord {
        public string Name { get; internal set; }
        public long Length { get; internal set; }
        public long CompressedLength { get; internal set; }
        public uint Crc32 { get; internal set; }
    }
    public static class ZipIntegrity {
        private static void Need(bool ok,string message) { if(!ok) throw new InvalidDataException(message); }
        private static int U16(byte[] b,int i) {
            Need(i>=0 && i<=b.Length-2,"Truncated ZIP field.");
            return b[i]|(b[i+1]<<8);
        }
        private static uint U32(byte[] b,int i) {
            Need(i>=0 && i<=b.Length-4,"Truncated ZIP field.");
            return (uint)b[i]|((uint)b[i+1]<<8)|((uint)b[i+2]<<16)|((uint)b[i+3]<<24);
        }
        private static void Extra(byte[] b,int p,int n) {
            int end=p+n;
            while(p<end) {
                Need(end-p>=4,"Malformed ZIP extra field.");
                int tag=U16(b,p),size=U16(b,p+2); p+=4;
                Need(size<=end-p,"Truncated ZIP extra field.");
                Need(tag!=1 && tag!=0x7075 && tag!=0x9901 && tag!=0x0017,"Unsupported ZIP extra field.");
                p+=size;
            }
        }
        public static ZipRecord[] Inspect(byte[] b,int maxEntries,long maxEntryBytes,long maxTotalBytes) {
            return Inspect(b,maxEntries,maxEntryBytes,maxTotalBytes,CancellationToken.None);
        }
        public static ZipRecord[] Inspect(byte[] b,int maxEntries,long maxEntryBytes,long maxTotalBytes,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(b==null || maxEntries<1 || maxEntryBytes<1 || maxTotalBytes<1)
                throw new ArgumentException("Invalid ZIP input or limits.");
            Need(b.Length>=22,"Truncated ZIP.");
            int end=-1;
            for(int p=b.Length-22;p>=Math.Max(0,b.Length-65557);p--) {
                if((p&1023)==0)token.ThrowIfCancellationRequested();
                if(U32(b,p)==0x06054b50U && (long)p+22+U16(b,p+20)==b.Length) {
                    Need(end<0,"Ambiguous ZIP end record."); end=p;
                }
            }
            Need(end>=0,"ZIP end record unavailable.");
            Need(U16(b,end+4)==0 && U16(b,end+6)==0,"Multi-disk ZIP unsupported.");
            int count=U16(b,end+10);
            Need(count!=65535 && count==U16(b,end+8),"ZIP count unsupported.");
            Need(count<=maxEntries,"MaxZipEntries: ZIP count over limit. Observed="+count+"; Limit="+maxEntries+".");
            uint centralSize=U32(b,end+12),centralStart=U32(b,end+16);
            Need((long)centralStart+centralSize==end,"Unsupported central directory layout.");
            int pos=(int)centralStart;
            var records=new List<ZipRecord>();
            var ranges=new List<KeyValuePair<int,int>>();
            long total=0;
            for(int i=0;i<count;i++) {
                token.ThrowIfCancellationRequested();
                Need(pos<=end-46 && U32(b,pos)==0x02014b50U,"Malformed central ZIP entry.");
                int flags=U16(b,pos+8),method=U16(b,pos+10);
                Need((flags & ~0x080e)==0 && (method==0 || method==8),"Unsupported ZIP flags or compression.");
                Need(method!=0 || (flags&6)==0,"Invalid stored entry flags.");
                uint crc=U32(b,pos+16),compressed=U32(b,pos+20),length=U32(b,pos+24);
                int names=U16(b,pos+28),extras=U16(b,pos+30),comments=U16(b,pos+32);
                Need(U16(b,pos+34)==0,"Split ZIP entry unsupported.");
                uint attrs=U32(b,pos+38),offset=U32(b,pos+42);
                Need((attrs&0x400U)==0 && ((attrs>>16)&0xf000U)!=0xa000U,"ZIP link/reparse entry rejected.");
                Need(compressed!=uint.MaxValue && length!=uint.MaxValue && offset!=uint.MaxValue,"ZIP64 unsupported.");
                Need(names>0 && (long)pos+46+names+extras+comments<=end,"Truncated central ZIP entry.");
                Need(length<=maxEntryBytes,"MaxZipEntryBytes: ZIP expansion limit exceeded for member. Observed="+length+"; Limit="+maxEntryBytes+".");
                Need(total<=maxTotalBytes-length,"MaxZipTotalBytes: ZIP expansion limit exceeded for archive. Observed at least="+(total+length)+"; Limit="+maxTotalBytes+".");
                total+=length;
                string name;
                if((flags&0x800)!=0) name=new UTF8Encoding(false,true).GetString(b,pos+46,names);
                else {
                    for(int k=0;k<names;k++) Need(b[pos+46+k]<128,"Non-ASCII legacy ZIP filename unsupported.");
                    name=Encoding.ASCII.GetString(b,pos+46,names);
                }
                Need(name.IndexOf('\0')<0,"ZIP null filename.");
                Need(!name.EndsWith("/",StringComparison.Ordinal) || length==0,"Nonempty ZIP directory entry.");
                Extra(b,pos+46+names,extras);
                Need(offset<=centralStart && (long)offset+30<=centralStart,"Bad local ZIP offset.");
                int local=(int)offset;
                Need(U32(b,local)==0x04034b50U && U16(b,local+6)==flags && U16(b,local+8)==method,"Local/central ZIP disagreement.");
                int ln=U16(b,local+26),le=U16(b,local+28);
                long data=(long)local+30+ln+le,stop=data+compressed;
                Need(ln==names && stop<=centralStart,"Invalid local ZIP range.");
                for(int k=0;k<ln;k++) Need(b[local+30+k]==b[pos+46+k],"Local/central ZIP name disagreement.");
                Extra(b,local+30+ln,le);
                if((flags&8)==0) {
                    Need(U32(b,local+14)==crc && U32(b,local+18)==compressed && U32(b,local+22)==length,"Local/central ZIP size or CRC disagreement.");
                } else {
                    uint lc=U32(b,local+14),ls=U32(b,local+18),ll=U32(b,local+22);
                    Need((lc==0 || lc==crc)&&(ls==0 || ls==compressed)&&(ll==0 || ll==length),"Local ZIP descriptor disagreement.");
                    int q=(int)stop;
                    bool plain=stop+12<=centralStart && U32(b,q)==crc && U32(b,q+4)==compressed && U32(b,q+8)==length;
                    bool signed=stop+16<=centralStart && U32(b,q)==0x08074b50U && U32(b,q+4)==crc && U32(b,q+8)==compressed && U32(b,q+12)==length;
                    Need(plain!=signed,"Missing or ambiguous ZIP data descriptor.");
                    stop+=signed?16:12;
                }
                Need(method!=0 || compressed==length,"Stored ZIP length disagreement.");
                ranges.Add(new KeyValuePair<int,int>(local,(int)stop));
                records.Add(new ZipRecord{Name=name,Length=length,CompressedLength=compressed,Crc32=crc});
                pos+=46+names+extras+comments;
            }
            Need(pos==end,"Unindexed central ZIP data.");
            ranges.Sort(delegate(KeyValuePair<int,int> x,KeyValuePair<int,int> y){return x.Key.CompareTo(y.Key);});
            int next=0;
            foreach(var r in ranges) {
                token.ThrowIfCancellationRequested();
                Need(r.Key==next,"Overlapping or unindexed local ZIP data."); next=r.Value;
            }
            Need(next==(int)centralStart,"Unindexed ZIP payload.");
            token.ThrowIfCancellationRequested();
            return records.ToArray();
        }
        private static readonly uint[] Table=BuildTable();
        private static uint[] BuildTable() {
            var t=new uint[256];
            for(int i=0;i<t.Length;i++) {
                uint c=(uint)i;
                for(int bit=0;bit<8;bit++) c=(c&1)!=0?0xedb88320U^(c>>1):c>>1;
                t[i]=c;
            }
            return t;
        }
        public static uint Crc(byte[] bytes) {
            return Crc(bytes,0,bytes.Length);
        }
        public static uint Crc(byte[] bytes,int offset,int length) {
            if(bytes==null||offset<0||length<0||offset>bytes.Length-length)throw new ArgumentOutOfRangeException();
            uint c=0xffffffffU;
            for(int i=offset;i<offset+length;i++)c=Table[(int)((c^bytes[i])&255)]^(c>>8);
            return c^0xffffffffU;
        }
        // Caller owns the entry stream. Declared length is verified, never used as equality evidence.
        public sealed class VerifiedEntry {
            public byte[] bytes {get;internal set;}
            public long size {get;internal set;}
            public string sha256 {get;internal set;}
            public double readAndDecompressMs {get;internal set;}
            public double crcMs {get;internal set;}
            public double shaMs {get;internal set;}
        }
        public static VerifiedEntry ReadEntry(Stream source,ZipRecord record,int maxEntryBytes,CancellationToken token) {
            return ReadEntry(source,record,maxEntryBytes,token,true);
        }
        public static VerifiedEntry ReadEntry(Stream source,ZipRecord record,int maxEntryBytes,CancellationToken token,bool capture) {
            if(source==null||record==null||record.Length<0||record.Length>maxEntryBytes||record.Length>Int32.MaxValue)
                throw new InvalidDataException("ZIP entry exceeds byte limit.");
            int length=(int)record.Length;
            byte[] data=new byte[capture?length:Math.Min(65536,length)];
            uint crc=0xffffffffU;
            long readTicks=0,crcTicks=0,shaTicks=0;
            using(var sha=SHA256.Create()) {
                int offset=0;
                while(offset<length) {
                    token.ThrowIfCancellationRequested();
                    long mark=Stopwatch.GetTimestamp();
                    int bufferOffset=capture?offset:0;
                    int n=source.Read(data,bufferOffset,Math.Min(65536,length-offset));
                    readTicks+=Stopwatch.GetTimestamp()-mark;
                    if(n<=0)throw new InvalidDataException("ZIP entry length or CRC-32 mismatch.");
                    mark=Stopwatch.GetTimestamp();
                    for(int i=bufferOffset;i<bufferOffset+n;i++)crc=Table[(int)((crc^data[i])&255)]^(crc>>8);
                    crcTicks+=Stopwatch.GetTimestamp()-mark;
                    mark=Stopwatch.GetTimestamp();
                    sha.TransformBlock(data,bufferOffset,n,data,bufferOffset);
                    shaTicks+=Stopwatch.GetTimestamp()-mark;
                    offset+=n;
                }
                token.ThrowIfCancellationRequested();
                long finalMark=Stopwatch.GetTimestamp();
                int trailing=source.ReadByte();
                readTicks+=Stopwatch.GetTimestamp()-finalMark;
                if(trailing!=-1||(crc^0xffffffffU)!=record.Crc32)
                    throw new InvalidDataException("ZIP entry length or CRC-32 mismatch.");
                finalMark=Stopwatch.GetTimestamp();
                sha.TransformFinalBlock(new byte[0],0,0);
                string digest=BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant();
                shaTicks+=Stopwatch.GetTimestamp()-finalMark;
                double ms=1000.0/Stopwatch.Frequency;
                return new VerifiedEntry{bytes=capture?data:null,size=length,sha256=digest,readAndDecompressMs=readTicks*ms,crcMs=crcTicks*ms,shaMs=shaTicks*ms};
            }
        }
        // Write and hash identical UTF-8 bytes in bounded chunks, preserving scalar boundaries.
        public static string WriteUtf8(Stream stream,string text,int expectedLength,CancellationToken token) {
            return BitConverter.ToString(WriteUtf8Hash(stream,text,expectedLength,token)).Replace("-","").ToLowerInvariant();
        }
        internal static byte[] WriteUtf8Hash(Stream stream,string text,int expectedLength,CancellationToken token) {
            if(stream==null||text==null||expectedLength<0)throw new ArgumentException("Invalid UTF-8 payload.");
            var encoding=new UTF8Encoding(false,true);
            var buffer=new byte[encoding.GetMaxByteCount(16384)];
            long total=0;
            using(var sha=SHA256.Create()){
                for(int offset=0;offset<text.Length;){
                    token.ThrowIfCancellationRequested();
                    int count=Math.Min(16384,text.Length-offset);
                    if(offset+count<text.Length&&Char.IsHighSurrogate(text[offset+count-1]))count--;
                    int length=encoding.GetBytes(text,offset,count,buffer,0);
                    total+=length;
                    if(total>expectedLength)throw new InvalidDataException("UTF-8 payload length mismatch.");
                    sha.TransformBlock(buffer,0,length,buffer,0);
                    stream.Write(buffer,0,length);
                    offset+=count;
                }
                token.ThrowIfCancellationRequested();
                if(total!=expectedLength)throw new InvalidDataException("UTF-8 payload length mismatch.");
                sha.TransformFinalBlock(new byte[0],0,0);
                return sha.Hash;
            }
        }
        public static string Sha256(byte[] bytes) {
            using(SHA256 sha=SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
        }
    }
}
