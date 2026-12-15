// Read-only preflight; never authorizes a later path-based write.
// Require an existing directory; resolve its complete native ancestor chain.
using System;
using System.IO;
namespace CentralBC.Comparator {
    public sealed class DestinationObservation {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public string Path { get; internal set; }
    }
    public static class DestinationPolicy {
        private static bool Within(string child,string parent) {
            if(String.Equals(child,parent,StringComparison.OrdinalIgnoreCase)) return true;
            return child.StartsWith(parent.EndsWith("\\",StringComparison.Ordinal)?parent:parent+"\\",
                StringComparison.OrdinalIgnoreCase);
        }
        internal static bool Overlap(WindowsPathLease a,WindowsPathLease b,string pa,string pb) {
            return Within(pa,pb)||Within(pb,pa)||
                a.ContainsIdentity(b.Metadata("",true).PhysicalIdentity)||
                b.ContainsIdentity(a.Metadata("",true).PhysicalIdentity);
        }
        // Workspace, staging, dependencies and export directories use the same rule.
        // Positive observations are deliberately NOT a write capability.
        public static DestinationObservation Observe(string rootA,string rootB,string directory) {
            try {
                string a=ReadOnlyFiles.LocalPath(rootA), b=ReadOnlyFiles.LocalPath(rootB),
                    d=ReadOnlyFiles.LocalPath(directory);
                using(var la=WindowsPathLease.Open(a,true,false))
                using(var lb=WindowsPathLease.Open(b,true,false))
                using(var ld=WindowsPathLease.Open(d,true,false)) {
                    if(Overlap(la,ld,a,d)||Overlap(lb,ld,b,d))
                        throw new IOException("Destination overlaps a source tree (path or physical identity).");
                    return new DestinationObservation {Status="ObservedDisjoint",Path=d,
                        Diagnostic="Read-only observation; no write authorization or race-free guarantee."};
                }
            } catch(Exception ex) {
                if(!ReadOnlyFiles.Expected(ex)) throw;
                return new DestinationObservation {Status="Blocked",Diagnostic=ex.Message};
            }
        }
    }
}
