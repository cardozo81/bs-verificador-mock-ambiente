// Content dispatch policy shared by external files and package entries.
using System;
using System.IO;
using System.Collections.Generic;
namespace CentralBC.Comparator {
    public static class ContentPolicy {
        private static readonly HashSet<string> TextExtensions=new HashSet<string>(
            new string[]{".skye",".txt",".css",".js",".cjs",".mjs",".html",".htm",".xml",".json",".yaml",".yml",
                ".properties",".log",".sql",".ps1",".psd1",".psm1",".cs",".java",".md",".csv",".ini",".config",".bat",".cmd",".sh"},
            StringComparer.OrdinalIgnoreCase);
        public static bool IsTextCandidate(string name) {
            return TextExtensions.Contains(Path.GetExtension(name));
        }
        // Extensionless inputs can be tried under the strict round-trip text
        // policy, but a successful decode does not prove their format.
        public static bool IsExtensionlessCandidate(string name) {
            return String.IsNullOrEmpty(Path.GetExtension(name));
        }
        // Explicit first-release binary-only formats. Do not infer document semantics
        // from bytes, and do not dispatch XLSX to the Definition ZIP reader.
        public static bool IsDocumentBinaryCandidate(string name) {
            string ext=Path.GetExtension(name);
            return String.Equals(ext,".xls",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(ext,".xlsx",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(ext,".pdf",StringComparison.OrdinalIgnoreCase);
        }
        public static bool IsZipCandidate(string name) {
            return String.Equals(Path.GetExtension(name),".zip",StringComparison.OrdinalIgnoreCase);
        }
    }
}
