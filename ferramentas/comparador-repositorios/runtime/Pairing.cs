// Nominal pairing only; no source reads or content interpretation.
using System;
using System.Collections.Generic;
namespace CentralBC.Comparator {
    public sealed class PairItem {
        public string Condition { get; internal set; }
        public InventoryEntry[] A { get; internal set; }
        public InventoryEntry[] B { get; internal set; }
    }
    public sealed class PlanSummary {
        public int filesA {get;internal set;}
        public int filesB {get;internal set;}
        public int commonPairs {get;internal set;}
        public int onlyA {get;internal set;}
        public int onlyB {get;internal set;}
        public long bytesA {get;internal set;}
        public long bytesB {get;internal set;}
    }
    public static class Pairing {
        public static PlanSummary Summarize(InventoryResult a,InventoryResult b,PairItem[] plan) {
            var s=new PlanSummary();
            foreach(var x in a.Entries)if(x.Kind=="File"){s.filesA++;s.bytesA+=x.Size.GetValueOrDefault();}
            foreach(var x in b.Entries)if(x.Kind=="File"){s.filesB++;s.bytesB+=x.Size.GetValueOrDefault();}
            foreach(var x in plan){
                if(x.Condition=="PairedFile")s.commonPairs++;
                else if(x.Condition=="OnlyA"&&x.A[0].Kind=="File")s.onlyA++;
                else if(x.Condition=="OnlyB"&&x.B[0].Kind=="File")s.onlyB++;
            }
            return s;
        }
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
    }
}
