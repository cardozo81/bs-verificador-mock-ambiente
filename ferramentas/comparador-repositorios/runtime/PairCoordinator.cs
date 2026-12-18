// Provisional orchestration; never a published repository result.
using System;
using System.IO;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class PairEvidence {
        public string RelativePath { get; internal set; }
        public string BinaryStatus { get; internal set; }
        public string ContentKind { get; internal set; }
        public string TextStatus { get; internal set; }
        public string Diagnostic { get; internal set; }
        public string Sha256A { get; internal set; }
        public string Sha256B { get; internal set; }
        public long? SizeA { get; internal set; }
        public long? SizeB { get; internal set; }
        public string EncodingA { get; internal set; }
        public string EncodingB { get; internal set; }
        public bool? BomA { get; internal set; }
        public bool? BomB { get; internal set; }
        public DiffResult Diff { get; internal set; }
        public string TextPolicy { get; internal set; }
        public string FileReview { get; internal set; }
        public LiteralPairPreview LiteralPreview { get; internal set; }
        // Internal storage is not a new public wire property.
        internal CompactTextAlignment CompactRows;
        internal bool EolConventionOnly;
        public bool HasEolConventionOnly(){return EolConventionOnly;}
        public CompactTextAlignment GetCompactRows(){return CompactRows;}
    }
    // Transient original captures; never serialize this object into a workspace.
    public sealed class CapturedPair {
        public PairEvidence Evidence { get; internal set; }
        public FileEvidence Left { get; internal set; }
        public FileEvidence Right { get; internal set; }
    }
    public static class PairCoordinator {
        // No inference of structural/packaging equivalence or file absence here.
        public static PairEvidence CompareFile(InventoryResult a,InventoryResult b,PairItem item,int maxBytes,int maxLines,long maxCells) {
            return CompareCaptured(CaptureFile(a,b,item,maxBytes),maxBytes,maxLines,maxCells);
        }
        public static CapturedPair CaptureFile(InventoryResult a,InventoryResult b,PairItem item,int maxBytes) {
            return CaptureFile(a,b,item,maxBytes,CancellationToken.None);
        }
        public static CapturedPair CaptureFile(InventoryResult a,InventoryResult b,PairItem item,int maxBytes,CancellationToken token) {
            return CaptureCore(a,b,item,maxBytes,true,token);
        }
        // Recovery is explicitly diagnostic; no member/text capture is attempted.
        public static PairEvidence RecoverBinaryOnly(InventoryResult a,InventoryResult b,PairItem item,CancellationToken token){
            var captured=CaptureCore(a,b,item,1,false,token);
            if(captured.Evidence.BinaryStatus=="Inconclusive")return captured.Evidence;
            return MemoryFailureEvidence(captured.Evidence,"ObservationOrWorkerSerialization");
        }
        public static PairEvidence MemoryFailureEvidence(PairEvidence source,string phase){
            if(source==null||(source.BinaryStatus!="Equal"&&source.BinaryStatus!="Different")||
               String.IsNullOrEmpty(source.Sha256A)||String.IsNullOrEmpty(source.Sha256B))
                throw new ArgumentException("Stable binary evidence required for diagnostic recovery.");
            if(phase!="ObservationOrWorkerSerialization"&&phase!="CoordinatorSerialization")throw new ArgumentException("Invalid recovery phase.");
            return new PairEvidence{RelativePath=source.RelativePath,ContentKind=source.ContentKind,
                BinaryStatus=source.BinaryStatus,SizeA=source.SizeA,SizeB=source.SizeB,
                Sha256A=source.Sha256A,Sha256B=source.Sha256B,TextStatus="Inconclusive",
                Diagnostic="ProcessMemoryExhausted: managed memory failure; phase="+phase+
                    "; only verified binary evidence retained; complete comparison not established.",
                FileReview="ReviewUndetermined"};
        }
        private static CapturedPair CaptureCore(InventoryResult a,InventoryResult b,PairItem item,int maxBytes,bool capture,CancellationToken token){
            if(item==null || item.Condition!="PairedFile" || item.A.Length!=1 || item.B.Length!=1 || item.A[0].Kind!="File" || item.B[0].Kind!="File" ||
                !String.Equals(item.A[0].RelativePath,item.B[0].RelativePath,StringComparison.Ordinal))
                throw new ArgumentException("Exact file pair required.");
            string relative=item.A[0].RelativePath;
            if(Path.IsPathRooted(relative) || Array.Exists(relative.Split('\\'),delegate(string s){return s.Length==0 || s=="." || s=="..";})) throw new ArgumentException("Relative identity required.");
            string pathA=ReadOnlyFiles.LocalPath(Path.Combine(a.Root,relative));
            string pathB=ReadOnlyFiles.LocalPath(Path.Combine(b.Root,relative));
            bool text=ContentPolicy.IsTextCandidate(relative)||ContentPolicy.IsExtensionlessCandidate(relative);
            bool zip=ContentPolicy.IsZipCandidate(relative);
            bool workbook=String.Equals(Path.GetExtension(relative),".xlsx",StringComparison.OrdinalIgnoreCase)||String.Equals(Path.GetExtension(relative),".xls",StringComparison.OrdinalIgnoreCase);
            bool image=ContentPolicy.IsBinaryImageCandidate(relative);
            // Only small raster candidates receive a bounded probe capture.
            // The same hashed read is reused; no extra filesystem pass.
            int captureLimit=image?Math.Min(maxBytes,RasterPreview.MaxSvgProbeBytes):maxBytes;
            FileEvidence left=ReadOnlyFiles.Read(pathA,captureLimit,capture&&(text||zip||workbook||image),a.Root,a.RootIdentity,token);
            FileEvidence right=ReadOnlyFiles.Read(pathB,captureLimit,capture&&(text||zip||workbook||image),b.Root,b.RootIdentity,token);
            var result=new PairEvidence{RelativePath=relative,ContentKind=ContentPolicy.Kind(relative),Sha256A=left.Sha256,Sha256B=right.Sha256,
                SizeA=left.Size,SizeB=right.Size,BinaryStatus="Inconclusive",TextStatus="NotEvaluated"};
            var captured=new CapturedPair{Evidence=result,Left=left,Right=right};
            if(left.Status!="Observed" || right.Status!="Observed") {
                result.Diagnostic="Read failure. A: "+left.Diagnostic+"; B: "+right.Diagnostic;
                return captured;
            }
            if(!ConsistencyComparison.SameMetadata(item.A[0],left.ObservedMetadata) || !ConsistencyComparison.SameMetadata(item.B[0],right.ObservedMetadata)) {
                result.Diagnostic="Metadata differs from initial inventory; pair is inconclusive."; return captured;
            }
            result.BinaryStatus=IntegrityComparison.Compare(left,right);
            return captured;
        }
        public static PairEvidence CompareCaptured(CapturedPair captured,int maxBytes,int maxLines,long maxCells) {
            return CompareCaptured(captured,maxBytes,maxLines,maxCells,CancellationToken.None);
        }
        public static PairEvidence CompareCaptured(CapturedPair captured,int maxBytes,int maxLines,long maxCells,CancellationToken token) {
            return CompareCapturedCore(captured,maxBytes,maxLines,maxCells,false,token);
        }
        public static PairEvidence CompareCapturedForSpool(CapturedPair captured,int maxBytes,int maxLines,long maxCells,CancellationToken token){
            return CompareCapturedCore(captured,maxBytes,maxLines,maxCells,true,token);
        }
        private static PairEvidence CompareCapturedCore(CapturedPair captured,int maxBytes,int maxLines,long maxCells,bool spool,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(captured==null) throw new ArgumentNullException("captured");
            PairEvidence result=captured.Evidence;
            if(result.BinaryStatus=="Inconclusive") return result;
            FileEvidence left=captured.Left,right=captured.Right;
            string relative=result.RelativePath;
            bool zip=ContentPolicy.IsZipCandidate(relative),text=ContentPolicy.IsTextCandidate(relative)||ContentPolicy.IsExtensionlessCandidate(relative);
            bool detectedSvg=ContentPolicy.IsBinaryImageCandidate(relative)&&
                RasterPreview.IsSvgContent(left.Bytes)&&RasterPreview.IsSvgContent(right.Bytes);
            if(detectedSvg){
                result.ContentKind="SvgXml";
                result.TextPolicy="DetectedSvgContent";
                text=true;
            }
            if(result.BinaryStatus=="Equal") {
                result.TextStatus="NotEvaluatedIdenticalBytes";
                if(detectedSvg)result.Diagnostic="SVG content recognized despite raster extension.";
                return result;
            }
            if(zip) {
                result.Diagnostic="ZIP internal evidence delegated to the specialized package engine.";
                return result;
            }
            if(!text) {
                result.TextStatus=ContentPolicy.IsBinaryImageCandidate(relative)?"NotApplicableBinaryImage":ContentPolicy.IsDocumentBinaryCandidate(relative)?"NotApplicableBinaryDocument":"NotEvaluated";
                result.Diagnostic=ContentPolicy.IsBinaryImageCandidate(relative)?
                    "Binary image: size and SHA-256 only; no pixel equivalence, decoding or rendering claim.":
                    ContentPolicy.IsDocumentBinaryCandidate(relative)?
                    "Binary document: size and SHA-256 only; no semantic content comparison.":
                    "Text nature not established; binary evidence only.";
                return result;
            }
            if(!detectedSvg)result.TextPolicy=ContentPolicy.IsExtensionlessCandidate(relative)?"ExtensionlessStrictDecodeCandidate":"DeclaredTextExtension";
            var compared=spool?TextComparison.CompareForSpool(left.Bytes,right.Bytes,maxBytes,maxLines,maxCells,maxLines,
                maxLines==1000000?1000000:0,token):TextComparison.Compare(left.Bytes,right.Bytes,maxBytes,maxLines,maxCells,token);
            result.TextStatus=compared.Status; result.Diagnostic=compared.Diagnostic; result.Diff=compared.Diff;
            result.CompactRows=compared.Compact;
            if(compared.Compact!=null){
                result.Diff=new DiffResult{Status="Complete",InlineStatus=compared.Compact.InlineStatus,
                    InlineDiagnostic=compared.Compact.InlineDiagnostic};
            }
            if(compared.Status=="Inconclusive"&&left.Bytes!=null&&right.Bytes!=null)
                result.LiteralPreview=TextComparison.Preview(compared,left.Bytes.LongLength,right.Bytes.LongLength,Math.Min(maxBytes,8388608),50000,token);
            if(left.CaptureStatus=="LimitExceeded" || right.CaptureStatus=="LimitExceeded")
                result.Diagnostic="MaxCaptureBytes: file capture limit exceeded. Observed="+Math.Max(left.Size.GetValueOrDefault(),right.Size.GetValueOrDefault())+"; Limit="+maxBytes+".";
            // Binary difference remains authoritative. Only proven EOL-only changes get lower priority.
            if(ContentPolicy.IsTextCandidate(relative) || (compared.A!=null && compared.B!=null)) {
                result.FileReview="ReviewHigh";
                if(compared.A!=null && compared.B!=null &&
                   compared.A.EncodingName==compared.B.EncodingName && compared.A.HasBom==compared.B.HasBom &&
                   ExactText.OnlyLineEndingsDiffer(compared.A.Text,compared.B.Text,token))
                {
                    result.FileReview="ReviewIdeal";
                    result.EolConventionOnly=ExactText.SameFinalTerminatorPresence(compared.A.Text,compared.B.Text);
                }
            }
            if(compared.A!=null){result.EncodingA=compared.A.EncodingName;result.BomA=compared.A.HasBom;}
            if(compared.B!=null){result.EncodingB=compared.B.EncodingName;result.BomB=compared.B.HasBom;}
            if(detectedSvg)result.Diagnostic="SVG content recognized despite raster extension."+
                (String.IsNullOrEmpty(result.Diagnostic)?"":" "+result.Diagnostic);
            return result;
        }
    }
}
