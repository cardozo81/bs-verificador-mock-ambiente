// Experimental pairing and per-file evidence, not a complete repository result.
using System;
using System.IO;
using System.Collections.Generic;
using System.Text;
namespace CentralBC.Comparator {
    public sealed class PairItem {
        public string Condition { get; internal set; }
        public InventoryEntry[] A { get; internal set; }
        public InventoryEntry[] B { get; internal set; }
    }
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
    public static class Pairing {
        private static Dictionary<string,List<InventoryEntry>> Group(InventoryEntry[] entries) {
            var result=new Dictionary<string,List<InventoryEntry>>(StringComparer.OrdinalIgnoreCase);
            foreach(var e in entries) {
                List<InventoryEntry> group;
                if(!result.TryGetValue(e.RelativePath,out group)) {
                    group=new List<InventoryEntry>(); result.Add(e.RelativePath,group);
                }
                group.Add(e);
            }
            return result;
        }
        private static InventoryEntry[] Get(Dictionary<string,List<InventoryEntry>> index,string path) {
            List<InventoryEntry> found;
            return index.TryGetValue(path,out found)?found.ToArray():new InventoryEntry[0];
        }
        private static bool Ambiguous(InventoryEntry[] a,InventoryEntry[] b) {
            return a.Length>1 || b.Length>1 ||
                (a.Length==1 && b.Length==1 && !String.Equals(a[0].RelativePath,b[0].RelativePath,StringComparison.Ordinal));
        }
        private static bool HasAmbiguousAncestor(string path,HashSet<string> ambiguous) {
            int offset=path.IndexOf('\\');
            while(offset>=0) {
                if(ambiguous.Contains(path.Substring(0,offset))) return true;
                offset=path.IndexOf('\\',offset+1);
            }
            return false;
        }
        // Conditions are provisional until final inventory/coverage revalidation.
        // Refuse case-only matching even on case-insensitive volumes until the
        // volume-specific policy is certified; never pair on basename or hash.
        public static PairItem[] Plan(InventoryResult a,InventoryResult b) {
            if(a==null || b==null) throw new ArgumentNullException("inventory");
            var left=Group(a.Entries); var right=Group(b.Entries);
            var all=new HashSet<string>(left.Keys,StringComparer.OrdinalIgnoreCase);
            all.UnionWith(right.Keys);
            var keys=new List<string>(all); keys.Sort(StringComparer.Ordinal);
            var ambiguous=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach(string k in keys) if(Ambiguous(Get(left,k),Get(right,k))) ambiguous.Add(k);
            bool complete=a.Status=="Observed" && b.Status=="Observed";
            var pairs=new List<PairItem>();
            foreach(string k in keys) {
                var x=Get(left,k); var y=Get(right,k);
                string condition;
                if(ambiguous.Contains(k) || HasAmbiguousAncestor(k,ambiguous)) condition="AmbiguousPath";
                else if(x.Length==0 || y.Length==0) condition=!complete?"InconclusiveCoverage":x.Length==0?"OnlyB":"OnlyA";
                else if(x[0].Kind!=y[0].Kind) condition="TypeConflict";
                else condition=x[0].Kind=="Directory"?"PairedDirectory":"PairedFile";
                pairs.Add(new PairItem{A=x,B=y,Condition=condition});
            }
            return pairs.ToArray();
        }
        // No inference of structural/packaging equivalence or file absence here.
        public static PairEvidence CompareFile(InventoryResult a,InventoryResult b,PairItem item,int maxBytes,int maxLines,long maxCells) {
            if(item==null || item.Condition!="PairedFile" || item.A.Length!=1 || item.B.Length!=1 ||
                !String.Equals(item.A[0].RelativePath,item.B[0].RelativePath,StringComparison.Ordinal))
                throw new ArgumentException("Exact file pair required.");
            string relative=item.A[0].RelativePath;
            if(Path.IsPathRooted(relative)) throw new ArgumentException("Relative identity required.");
            string pathA=ReadOnlyFiles.LocalPath(Path.Combine(a.Root,relative));
            string pathB=ReadOnlyFiles.LocalPath(Path.Combine(b.Root,relative));
            bool text=ReadOnlyFiles.IsTextCandidate(relative);
            bool zip=String.Equals(Path.GetExtension(relative),".zip",StringComparison.OrdinalIgnoreCase);
            FileEvidence left=ReadOnlyFiles.Read(pathA,maxBytes,text);
            FileEvidence right=ReadOnlyFiles.Read(pathB,maxBytes,text);
            var result=new PairEvidence{RelativePath=relative,Sha256A=left.Sha256,Sha256B=right.Sha256,
                SizeA=left.Size,SizeB=right.Size,BinaryStatus="Inconclusive",TextStatus="NotEvaluated"};
            if(left.Status!="Observed" || right.Status!="Observed") {
                result.Diagnostic="Read failure. A: "+left.Diagnostic+"; B: "+right.Diagnostic;
                return result;
            }
            if(left.Size!=item.A[0].Size || right.Size!=item.B[0].Size) {
                result.Diagnostic="Size differs from initial inventory."; return result;
            }
            result.BinaryStatus=left.Size==right.Size && String.Equals(left.Sha256,right.Sha256,StringComparison.Ordinal)?"Equal":"Different";
            if(result.BinaryStatus=="Equal") {
                result.TextStatus="NotEvaluatedIdenticalBytes"; return result;
            }
            if(zip) {
                result.Diagnostic="ZIP internal comparison not implemented by this primitive.";
                return result;
            }
            if(!text) {
                result.Diagnostic="Text nature not established; binary evidence only.";
                return result;
            }
            result.TextStatus="Inconclusive";
            if(left.Bytes==null || right.Bytes==null) {
                result.Diagnostic="Text capture limit exceeded."; return result;
            }
            try {
                TextEvidence ta=ExactText.Decode(left.Bytes,maxBytes),tb=ExactText.Decode(right.Bytes,maxBytes);
                result.EncodingA=ta.EncodingName; result.EncodingB=tb.EncodingName;
                result.BomA=ta.HasBom; result.BomB=tb.HasBom;
                result.Diff=ExactText.Compare(ta.Text,tb.Text,maxLines,maxCells);
                if(result.Diff.Status!="Complete") {
                    result.Diagnostic=result.Diff.Diagnostic; return result;
                }
                result.TextStatus=String.Equals(ta.Text,tb.Text,StringComparison.Ordinal)?"Equal":"Different";
            } catch(DecoderFallbackException ex) { result.Diagnostic=ex.Message; }
              catch(InvalidOperationException ex) { result.Diagnostic=ex.Message; }
            return result;
        }
    }
}
