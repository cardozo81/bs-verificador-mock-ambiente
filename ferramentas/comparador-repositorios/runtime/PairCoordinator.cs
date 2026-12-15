// Provisional orchestration; never a published repository result.
using System;
using System.IO;
namespace CentralBC.Comparator {
    public sealed class PairEvidence {
        public string RelativePath { get; internal set; }
        public string BinaryStatus { get; internal set; }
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
    }
    public static class PairCoordinator {
        // No inference of structural/packaging equivalence or file absence here.
        public static PairEvidence CompareFile(InventoryResult a,InventoryResult b,PairItem item,int maxBytes,int maxLines,long maxCells) {
            if(item==null || item.Condition!="PairedFile" || item.A.Length!=1 || item.B.Length!=1 ||
                !String.Equals(item.A[0].RelativePath,item.B[0].RelativePath,StringComparison.Ordinal))
                throw new ArgumentException("Exact file pair required.");
            string relative=item.A[0].RelativePath;
            if(Path.IsPathRooted(relative)) throw new ArgumentException("Relative identity required.");
            string pathA=ReadOnlyFiles.LocalPath(Path.Combine(a.Root,relative));
            string pathB=ReadOnlyFiles.LocalPath(Path.Combine(b.Root,relative));
            bool text=ContentPolicy.IsTextCandidate(relative);
            bool zip=ContentPolicy.IsZipCandidate(relative);
            FileEvidence left=ReadOnlyFiles.Read(pathA,maxBytes,text);
            FileEvidence right=ReadOnlyFiles.Read(pathB,maxBytes,text);
            var result=new PairEvidence{RelativePath=relative,Sha256A=left.Sha256,Sha256B=right.Sha256,
                SizeA=left.Size,SizeB=right.Size,BinaryStatus="Inconclusive",TextStatus="NotEvaluated"};
            if(left.Status!="Observed" || right.Status!="Observed") {
                result.Diagnostic="Read failure. A: "+left.Diagnostic+"; B: "+right.Diagnostic;
                return result;
            }
            if(!ConsistencyComparison.SameMetadata(item.A[0],left.ObservedMetadata) || !ConsistencyComparison.SameMetadata(item.B[0],right.ObservedMetadata)) {
                result.Diagnostic="Metadata differs from initial inventory; pair is inconclusive."; return result;
            }
            result.BinaryStatus=IntegrityComparison.Compare(left,right);
            if(result.BinaryStatus=="Equal") {
                result.TextStatus="NotEvaluatedIdenticalBytes"; return result;
            }
            if(zip) {
                result.Diagnostic="ZIP internal comparison not implemented by this primitive.";
                return result;
            }
            if(!text) {
                result.TextStatus=ContentPolicy.IsDocumentBinaryCandidate(relative)?"NotApplicableBinaryDocument":"NotEvaluated";
                result.Diagnostic=ContentPolicy.IsDocumentBinaryCandidate(relative)?
                    "Binary document: size and SHA-256 only; no semantic content comparison.":
                    "Text nature not established; binary evidence only.";
                return result;
            }
            var compared=TextComparison.Compare(left.Bytes,right.Bytes,maxBytes,maxLines,maxCells);
            result.TextStatus=compared.Status; result.Diagnostic=compared.Diagnostic; result.Diff=compared.Diff;
            if(compared.A!=null){result.EncodingA=compared.A.EncodingName;result.BomA=compared.A.HasBom;}
            if(compared.B!=null){result.EncodingB=compared.B.EncodingName;result.BomB=compared.B.HasBom;}
            return result;
        }
    }
}
