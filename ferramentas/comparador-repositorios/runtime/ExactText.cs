// Text evidence candidate v1. No filesystem access or external dependencies.
using System;
using System.Collections.Generic;
using System.Text;
namespace CentralBC.Comparator {
    public sealed class TextEvidence {
        public string EncodingName { get; internal set; }
        public bool HasBom { get; internal set; }
        public string Text { get; internal set; }
    }
    public sealed class DiffRow {
        public string Kind { get; internal set; }
        public int? LineA { get; internal set; }
        public int? LineB { get; internal set; }
        public string Text { get; internal set; }
    }
    public sealed class DiffResult {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public DiffRow[] Rows { get; internal set; }
    }
    public static class ExactText {
        // BOM-free input uses the explicit strict UTF-8 policy, not encoding inference.
        public static TextEvidence Decode(byte[] bytes, int maxBytes) {
            if (bytes == null) throw new ArgumentNullException("bytes");
            if (maxBytes < 1 || bytes.Length > maxBytes)
                throw new InvalidOperationException("Text byte limit exceeded.");
            Encoding enc = new UTF8Encoding(false, true);
            string name = "UTF-8";
            int offset = 0;
            if (Starts(bytes, 0x00, 0x00, 0xFE, 0xFF)) {
                enc = new UTF32Encoding(true, false, true); name = "UTF-32BE"; offset = 4;
            } else if (Starts(bytes, 0xFF, 0xFE, 0x00, 0x00)) {
                enc = new UTF32Encoding(false, false, true); name = "UTF-32LE"; offset = 4;
            } else if (Starts(bytes, 0xEF, 0xBB, 0xBF)) {
                offset = 3;
            } else if (Starts(bytes, 0xFE, 0xFF)) {
                enc = new UnicodeEncoding(true, false, true); name = "UTF-16BE"; offset = 2;
            } else if (Starts(bytes, 0xFF, 0xFE)) {
                enc = new UnicodeEncoding(false, false, true); name = "UTF-16LE"; offset = 2;
            }
            string value = enc.GetString(bytes, offset, bytes.Length - offset);
            foreach (char c in value)
                if (char.IsControl(c) && c != '\r' && c != '\n' && c != '\t')
                    throw new InvalidOperationException("Unsupported control character; textual interpretation inconclusive.");
            byte[] roundtrip = enc.GetBytes(value);
            if (roundtrip.Length != bytes.Length - offset)
                throw new InvalidOperationException("Encoding round-trip mismatch.");
            for (int i = 0; i < roundtrip.Length; i++)
                if (roundtrip[i] != bytes[i + offset])
                    throw new InvalidOperationException("Encoding round-trip mismatch.");
            return new TextEvidence { EncodingName = name, HasBom = offset != 0, Text = value };
        }
        private static bool Starts(byte[] bytes, params byte[] prefix) {
            if (bytes.Length < prefix.Length) return false;
            for (int i = 0; i < prefix.Length; i++) if (bytes[i] != prefix[i]) return false;
            return true;
        }
        public static string[] Lines(string text, int maxLines) {
            if (text == null) throw new ArgumentNullException("text");
            if (maxLines < 1) throw new ArgumentOutOfRangeException("maxLines");
            List<string> lines = new List<string>();
            int start = 0;
            for (int i = 0; i < text.Length; i++) {
                if (text[i] != '\r' && text[i] != '\n') continue;
                if (text[i] == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                if (lines.Count == maxLines) throw new InvalidOperationException("Line limit exceeded.");
                lines.Add(text.Substring(start, i + 1 - start));
                start = i + 1;
            }
            if (start < text.Length) {
                if (lines.Count == maxLines) throw new InvalidOperationException("Line limit exceeded.");
                lines.Add(text.Substring(start));
            }
            return lines.ToArray();
        }
        private static bool Eq(string a, string b) { return String.Equals(a,b,StringComparison.Ordinal); }
        private static DiffRow Same(string[] a,int i,int j) {
            return new DiffRow { Kind="Equal", LineA=i+1, LineB=j+1, Text=a[i] };
        }
        private static DiffRow Del(string[] a,int i) {
            return new DiffRow { Kind="Remove", LineA=i+1, Text=a[i] };
        }
        private static DiffRow Add(string[] b,int j) {
            return new DiffRow { Kind="Add", LineB=j+1, Text=b[j] };
        }
        private static DiffResult Partial(string reason) {
            return new DiffResult { Status="Inconclusive", Diagnostic=reason, Rows=new DiffRow[0] };
        }
        // Exact LCS with common prefix/suffix reduction. Bounded matrix; baseline candidate,
        // not an assertion of scalability. Ties prefer removal. No partial scripts are returned.
        public static DiffResult Compare(string textA,string textB,int maxLines,long maxCells) {
            if (maxCells < 1 || maxCells > 16000000) throw new ArgumentOutOfRangeException("maxCells");
            try {
                string[] a=Lines(textA,maxLines), b=Lines(textB,maxLines);
                int prefix=0,suffix=0;
                while(prefix<a.Length && prefix<b.Length && Eq(a[prefix],b[prefix])) prefix++;
                while(suffix<a.Length-prefix && suffix<b.Length-prefix &&
                      Eq(a[a.Length-1-suffix],b[b.Length-1-suffix])) suffix++;
                int n=a.Length-prefix-suffix,m=b.Length-prefix-suffix;
                if(n>0 && m>0 && ((long)n+1)*((long)m+1)>maxCells)
                    return Partial("Diff matrix limit exceeded.");
                List<DiffRow> rows=new List<DiffRow>();
                for(int i=0;i<prefix;i++) rows.Add(Same(a,i,i));
                if(n==0 || m==0) {
                    for(int i=0;i<n;i++) rows.Add(Del(a,prefix+i));
                    for(int j=0;j<m;j++) rows.Add(Add(b,prefix+j));
                } else {
                    int[,] lcs=new int[n+1,m+1];
                    for(int i=n-1;i>=0;i--)
                        for(int j=m-1;j>=0;j--)
                            lcs[i,j]=Eq(a[prefix+i],b[prefix+j]) ? 1+lcs[i+1,j+1] :
                                Math.Max(lcs[i+1,j],lcs[i,j+1]);
                    int x=0,y=0;
                    while(x<n || y<m) {
                        if(x<n && y<m && Eq(a[prefix+x],b[prefix+y])) {
                            rows.Add(Same(a,prefix+x,prefix+y)); x++; y++;
                        } else if(x<n && (y==m || lcs[x+1,y]>=lcs[x,y+1])) {
                            rows.Add(Del(a,prefix+x)); x++;
                        } else { rows.Add(Add(b,prefix+y)); y++; }
                    }
                }
                for(int i=0;i<suffix;i++) rows.Add(Same(a,a.Length-suffix+i,b.Length-suffix+i));
                int ia=0,ib=0;
                foreach(DiffRow row in rows) {
                    if(row.Kind!="Add") {
                        if(ia>=a.Length || row.LineA!=ia+1 || !Eq(row.Text,a[ia++]))
                            return Partial("A reconstruction invariant failed.");
                    } else if(row.LineA.HasValue) return Partial("Unexpected A line.");
                    if(row.Kind!="Remove") {
                        if(ib>=b.Length || row.LineB!=ib+1 || !Eq(row.Text,b[ib++]))
                            return Partial("B reconstruction invariant failed.");
                    } else if(row.LineB.HasValue) return Partial("Unexpected B line.");
                }
                if(ia!=a.Length || ib!=b.Length) return Partial("Incomplete edit script.");
                return new DiffResult { Status="Complete", Rows=rows.ToArray() };
            } catch(InvalidOperationException ex) { return Partial(ex.Message); }
        }
    }
}
