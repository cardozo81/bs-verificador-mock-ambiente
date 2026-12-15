// Pure binary comparison of evidence from the same captured reads.
using System;
namespace CentralBC.Comparator {
    public static class IntegrityComparison {
        public static string Compare(FileEvidence a,FileEvidence b) {
            if(a==null || b==null || a.Status!="Observed" || b.Status!="Observed" ||
                !a.Size.HasValue || !b.Size.HasValue ||
                String.IsNullOrEmpty(a.Sha256) || String.IsNullOrEmpty(b.Sha256))
                return "Inconclusive";
            return a.Size==b.Size && String.Equals(a.Sha256,b.Sha256,StringComparison.Ordinal)?"Equal":"Different";
        }
    }
}
