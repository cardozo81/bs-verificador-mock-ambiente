// Compare captured bytes, independently of physical paths and archive roles.
using System;
using System.Text;
namespace CentralBC.Comparator {
    public sealed class TextComparisonResult {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public TextEvidence A { get; internal set; }
        public TextEvidence B { get; internal set; }
        public DiffResult Diff { get; internal set; }
    }
    public static class TextComparison {
        public static TextComparisonResult Compare(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells) {
            var result=new TextComparisonResult{Status="Inconclusive"};
            if(a==null || b==null) {
                result.Diagnostic="Text capture unavailable or limit exceeded."; return result;
            }
            try {
                result.A=ExactText.Decode(a,maxBytes);
                result.B=ExactText.Decode(b,maxBytes);
                // Literal equality is independently known even if the diff exceeds a limit;
                // keep the textual result inconclusive when the requested diff is incomplete.
                result.Diff=ExactText.Compare(result.A.Text,result.B.Text,maxLines,maxCells);
                if(result.Diff.Status!="Complete") {
                    result.Diagnostic=result.Diff.Diagnostic; return result;
                }
                result.Status=String.Equals(result.A.Text,result.B.Text,StringComparison.Ordinal)?"Equal":"Different";
            } catch(DecoderFallbackException ex) { result.Diagnostic=ex.Message; }
              catch(InvalidOperationException ex) { result.Diagnostic=ex.Message; }
            return result;
        }
    }
}
