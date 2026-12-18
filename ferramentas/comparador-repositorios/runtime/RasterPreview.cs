// Optional static PNG subset, only bytes already captured and hashed.
// No filesystem, network, native decoder or pixel-equivalence comparison here.
using System;
using System.IO;
using System.IO.Compression;
using System.Threading;
using System.Xml;
namespace CentralBC.Comparator {
    public sealed class RasterPreview {
        public string status {get;private set;}
        public string side {get;private set;}
        public int maxBytes {get;private set;}
        public int width {get;private set;}
        public int height {get;private set;}
        public string base64 {get;private set;}
        public string diagnostic {get;private set;}
        public static bool IsCandidate(string path) {
            return String.Equals(Path.GetExtension(path),".png",StringComparison.OrdinalIgnoreCase);
        }
        // Recognition by signature only; decoding still validates content.
        private static bool Magic(byte[] bytes,int offset,params byte[] prefix){
            if(bytes==null||offset<0||offset>bytes.Length-prefix.Length)return false;
            for(int i=0;i<prefix.Length;i++)if(bytes[offset+i]!=prefix[i])return false;
            return true;
        }
        private static bool Tag(byte[] bytes,int offset,string tag){
            if(bytes==null||offset<0||offset>bytes.Length-tag.Length)return false;
            for(int i=0;i<tag.Length;i++)if(bytes[offset+i]!=(byte)tag[i])return false;
            return true;
        }
        public static string DetectFormat(byte[] bytes){
            if(Magic(bytes,0,137,80,78,71,13,10,26,10))return "PNG";
            if(Magic(bytes,0,255,216,255))return "JPEG";
            if(Tag(bytes,0,"GIF87a")||Tag(bytes,0,"GIF89a"))return "GIF";
            if(Tag(bytes,0,"BM"))return "BMP";
            if(Magic(bytes,0,73,73,42,0)||Magic(bytes,0,77,77,0,42))return "TIFF";
            if(Magic(bytes,0,0,0,1,0))return "ICO";
            if(Tag(bytes,0,"RIFF")&&Tag(bytes,8,"WEBP"))return "WebP";
            if(Magic(bytes,0,255,10)||Magic(bytes,0,0,0,0,12,74,88,76,32,13,10,135,10))return "JPEG XL";
            if(Tag(bytes,4,"ftyp")&&bytes.Length>=16){
                long end=Math.Min((long)bytes.Length,Math.Min(4096L,(long)Be(bytes,0)));
                bool heif=false;
                for(int i=8;i+4<=end;i+=4){
                    if(i==12)continue;
                    if(Tag(bytes,i,"avif")||Tag(bytes,i,"avis"))return "AVIF";
                    if(Tag(bytes,i,"heic")||Tag(bytes,i,"heix")||Tag(bytes,i,"hevc")||Tag(bytes,i,"hevx")||Tag(bytes,i,"mif1")||Tag(bytes,i,"msf1"))heif=true;
                }
                if(heif)return "HEIF";
            }
            if(Magic(bytes,0,31,139))return "GZip";
            return IsSvgContent(bytes)?"SVG":"Unknown";
        }
        // Bound format recognition; no DTD, resolver, script or external reads.
        // Only a namespace-qualified SVG document element qualifies.
        public const int MaxSvgProbeBytes=1048576;
        public static bool IsSvgContent(byte[] bytes){
            if(bytes==null||bytes.Length==0||bytes.Length>MaxSvgProbeBytes)return false;
            int i=0;
            if(Magic(bytes,0,239,187,191))i=3;
            while(i<bytes.Length&&(bytes[i]==9||bytes[i]==10||bytes[i]==13||bytes[i]==32))i++;
            if(i==bytes.Length)return false;
            if(bytes[i]!=60&&!Magic(bytes,0,255,254)&&!Magic(bytes,0,254,255)&&
               !Magic(bytes,0,0,60)&&!Magic(bytes,0,60,0))return false;
            try{
                var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,
                    MaxCharactersInDocument=MaxSvgProbeBytes,MaxCharactersFromEntities=1024};
                using(var stream=new MemoryStream(bytes,false))
                using(var reader=XmlReader.Create(stream,settings)){
                    return reader.MoveToContent()==XmlNodeType.Element&&reader.LocalName=="svg"&&
                        reader.NamespaceURI=="http://www.w3.org/2000/svg";
                }
            }catch(XmlException){return false;}
            catch(ArgumentException){return false;}
        }
        private static void Need(bool ok,string message) {if(!ok)throw new InvalidDataException(message);}
        private static uint Be(byte[] b,int i) {
            return ((uint)b[i]<<24)|((uint)b[i+1]<<16)|((uint)b[i+2]<<8)|b[i+3];
        }
        private static void Inspect(byte[] bytes,int limit,CancellationToken token,out int width,out int height) {
            width=height=0;
            Need(bytes!=null&&bytes.Length>=45&&bytes.Length<=limit&&limit>0&&limit<=4194304,"PNG capture unavailable or byte limit.");
            byte[] sig={137,80,78,71,13,10,26,10};
            for(int i=0;i<sig.Length;i++)Need(bytes[i]==sig[i],"PNG signature unavailable.");
            int stride=0,pos=8,chunks=0;bool data=false,end=false;
            using(var compressed=new MemoryStream()){
                while(pos<bytes.Length){
                    token.ThrowIfCancellationRequested();
                    Need(++chunks<=1024&&bytes.Length-pos>=12,"PNG chunk limit or truncation.");
                    uint n=Be(bytes,pos);Need(n<=(uint)(bytes.Length-pos-12),"PNG truncated chunk.");
                    int length=(int)n;
                    string type=System.Text.Encoding.ASCII.GetString(bytes,pos+4,4);
                    Need(ZipIntegrity.Crc(bytes,pos+4,length+4)==Be(bytes,pos+8+length),"PNG chunk CRC mismatch.");
                    if(chunks==1){
                        Need(type=="IHDR"&&length==13,"PNG header unavailable.");
                        uint w=Be(bytes,pos+8),h=Be(bytes,pos+12);
                        Need(w>0&&h>0&&w<=2048&&h<=2048&&((long)w*h)<=4194304,"PNG dimensions exceed preview safety limit.");
                        width=(int)w;height=(int)h;
                        int color=bytes[pos+17];
                        int channels=color==0?1:color==2?3:color==4?2:color==6?4:0;
                        Need(bytes[pos+16]==8&&channels>0&&bytes[pos+18]==0&&bytes[pos+19]==0&&bytes[pos+20]==0,
                            "PNG preview supports only static non-interlaced 8-bit grayscale/RGB with optional alpha.");
                        stride=1+width*channels;
                    }else if(type=="IDAT"){
                        data=true;compressed.Write(bytes,pos+8,length);
                    }else if(type=="IEND"){
                        Need(data&&length==0&&pos+12==bytes.Length,"PNG invalid end.");end=true;
                    }else{
                        // Deliberately exclude animation, profiles, compressed metadata,
                        // palette/transparency and unfamiliar chunks. No inferred rendering.
                        Need(!data&&((type=="sRGB"&&length==1)||(type=="gAMA"&&length==4)||(type=="pHYs"&&length==9)||(type=="cHRM"&&length==32)),
                            "PNG chunk outside supported preview subset.");
                    }
                    pos+=12+length;
                }
                Need(end&&compressed.Length>=6,"PNG image data unavailable.");
                byte[] raw=compressed.GetBuffer();int count=(int)compressed.Length;
                int header=raw[0]*256+raw[1];
                Need((raw[0]&15)==8&&(raw[0]>>4)<=7&&header%31==0&&(raw[1]&32)==0,"PNG invalid zlib header.");
                int expected=checked(stride*height),total=0;uint a=1,b=0;
                var buffer=new byte[32768];
                using(var input=new MemoryStream(raw,2,count-6,false))
                using(var deflate=new DeflateStream(input,CompressionMode.Decompress)){
                    while(total<expected){
                        token.ThrowIfCancellationRequested();
                        int n=deflate.Read(buffer,0,Math.Min(buffer.Length,expected-total));
                        Need(n>0,"PNG image data truncated.");
                        for(int i=0;i<n;i++){
                            if((total+i)%stride==0)Need(buffer[i]<=4,"PNG invalid scanline filter.");
                            a=(a+buffer[i])%65521;b=(b+a)%65521;
                        }
                        total+=n;
                    }
                    Need(deflate.ReadByte()==-1,"PNG image expansion exceeds declared dimensions.");
                }
                Need(((b<<16)|a)==Be(raw,count-4),"PNG image data checksum mismatch.");
            }
        }
        public static RasterPreview Capture(byte[] bytes,string side,int limit,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(side!="A"&&side!="B")throw new ArgumentException("Invalid preview side.");
            var result=new RasterPreview{status="Unavailable",side=side,maxBytes=limit};
            try {
                int w,h;Inspect(bytes,limit,token,out w,out h);
                result.width=w;result.height=h;result.base64=Convert.ToBase64String(bytes);result.status="Captured";
            }catch(InvalidDataException ex){result.diagnostic=ex.Message;}
             catch(IOException ex){result.diagnostic=ex.Message;}
            return result;
        }
        public static byte[] Open(string base64,string expectedSha,int limit,CancellationToken token) {
            Need(base64!=null&&limit>0&&limit<=4194304&&base64.Length<=4*((limit+2)/3),"PNG preview exceeds capture limit.");
            byte[] bytes=Convert.FromBase64String(base64);
            int w,h;Inspect(bytes,limit,token,out w,out h);
            Need(String.Equals(ZipIntegrity.Sha256(bytes),expectedSha,StringComparison.Ordinal),"PNG preview does not match observed SHA-256.");
            return bytes;
        }
    }
}
