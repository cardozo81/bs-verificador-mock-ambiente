// Compare captured bytes, independently of physical paths and archive roles.
using System;
using System.Text;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class TextComparisonResult {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public TextEvidence A { get; internal set; }
        public TextEvidence B { get; internal set; }
        public DiffResult Diff { get; internal set; }
        public CompactTextAlignment Compact {get;internal set;}
        public int MaterializedContextRows {get;internal set;}
    }
    public sealed class LiteralPairPreview {
        public TextEvidence A {get;internal set;}
        public TextEvidence B {get;internal set;}
        public int LineCountA {get;internal set;}
        public int LineCountB {get;internal set;}
        public int MaxLines {get;internal set;}
        public long CapturedBytes {get;internal set;}
        public string Policy {get;internal set;}
    }
    public static class TextComparison {
        public static LiteralPairPreview Preview(TextComparisonResult result,long bytesA,long bytesB,long maxBytes,int maxLines,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(result==null||result.A==null||result.B==null||maxLines<1||maxBytes<0||
                bytesA<0||bytesB<0||bytesA>maxBytes||bytesB>maxBytes-bytesA)return null;
            try {
                int a=ExactText.CountLines(result.A.Text,maxLines,token),b=ExactText.CountLines(result.B.Text,maxLines,token);
                if(b>maxLines-a)return null;
                return new LiteralPairPreview{A=result.A,B=result.B,LineCountA=a,LineCountB=b,MaxLines=maxLines,
                    CapturedBytes=bytesA+bytesB,Policy="IndependentLiteralSidesNotAligned"};
            }catch(InvalidOperationException){return null;}
        }
        // Caller has independently verified that both members have identical bytes.
        // Decode once and charge both retained sides to the existing preview budget.
        public static LiteralPairPreview PreviewIdentical(byte[] bytes,int maxDecodeBytes,long maxBytes,int maxLines,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(bytes==null||maxLines<2||maxBytes<0||bytes.LongLength>maxBytes/2)return null;
            try {
                var decoded=ExactText.Decode(bytes,maxDecodeBytes,token);
                return Preview(new TextComparisonResult{A=decoded,B=decoded},bytes.LongLength,bytes.LongLength,maxBytes,maxLines,token);
            }catch(InvalidOperationException){return null;}
             catch(DecoderFallbackException){return null;}
             catch(ArgumentException){return null;}
        }
        public static TextComparisonResult Compare(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells) {
            return Compare(a,b,maxBytes,maxLines,maxCells,CancellationToken.None);
        }
        public static TextComparisonResult Compare(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells,CancellationToken token) {
            return CompareCore(a,b,maxBytes,maxLines,maxCells,0,0,token);
        }
        public static TextComparisonResult CompareForSpool(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells,int maxLogicalRows,CancellationToken token){
            return CompareCore(a,b,maxBytes,maxLines,maxCells,maxLogicalRows,0,token);
        }
        public static TextComparisonResult CompareForSpool(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells,int maxLogicalRows,int maxContextOverflowRows,CancellationToken token){
            return CompareCore(a,b,maxBytes,maxLines,maxCells,maxLogicalRows,maxContextOverflowRows,token);
        }
        public static TextComparisonResult CompareForPackageSpool(byte[] a,byte[] b,int maxBytes,long maxCells,int regularRows,int contextRows,CancellationToken token){
            return CompareCore(a,b,maxBytes,1000000,maxCells,regularRows,contextRows,token,true);
        }
        private static TextComparisonResult CompareCore(byte[] a,byte[] b,int maxBytes,int maxLines,long maxCells,int maxLogicalRows,int maxContextOverflowRows,CancellationToken token,bool contextFirst=false){
            token.ThrowIfCancellationRequested();
            var result=new TextComparisonResult{Status="Inconclusive"};
            if(a==null || b==null) {
                result.Diagnostic="Text capture unavailable or limit exceeded."; return result;
            }
            try {
                result.A=ExactText.Decode(a,maxBytes,token);
                result.B=ExactText.Decode(b,maxBytes,token);
                // Literal equality is independently known even if the diff exceeds a limit;
                // keep the textual result inconclusive when the requested diff is incomplete.
                if(contextFirst || ((long)maxLogicalRows+maxContextOverflowRows>=16384 && maxLines>=16384 && Math.Min(result.A.Text.Length,result.B.Text.Length)>=16384)){
                    var compact=contextFirst?ExactText.PlanCompactPackageEvidence(result.A.Text,result.B.Text,maxCells,maxLogicalRows,maxContextOverflowRows,token):
                        ExactText.PlanCompactEvidence(result.A.Text,result.B.Text,maxLines,maxCells,maxLogicalRows,maxContextOverflowRows,token);
                    if(compact.EvidenceReady){
                        result.Compact=compact;
                        result.Status=String.Equals(result.A.Text,result.B.Text,StringComparison.Ordinal)?"Equal":"Different";
                        return result;
                    }
                    if(compact.TerminalFailure){result.Diagnostic=compact.Diagnostic;return result;}
                }
                result.Diff=ExactText.Compare(result.A.Text,result.B.Text,maxLines,maxCells,token);
                if(result.Diff.Status!="Complete") {
                    result.Diagnostic=result.Diff.Diagnostic; return result;
                }
                if(contextFirst){
                    long changed=0;
                    foreach(DiffRow row in result.Diff.Rows){
                        token.ThrowIfCancellationRequested();
                        if(row.Kind!="Equal")changed++;
                    }
                    int contextUsed;string diagnostic;
                    if(!ExactText.AdmitPackageRows(result.Diff.Rows.LongLength,changed,maxLogicalRows,maxContextOverflowRows,out contextUsed,out diagnostic)){
                        result.Diff=null;result.Diagnostic=diagnostic;return result;
                    }
                    result.MaterializedContextRows=contextUsed;
                }
                result.Status=String.Equals(result.A.Text,result.B.Text,StringComparison.Ordinal)?"Equal":"Different";
            } catch(DecoderFallbackException ex) { result.Diagnostic=ex.Message; }
              catch(InvalidOperationException ex) { result.Diagnostic=ex.Message; }
            return result;
        }
    }
}
