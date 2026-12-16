// Content dispatch policy shared by external files and package entries.
using System;
using System.IO;
using System.Collections.Generic;
namespace CentralBC.Comparator {
    public static class ContentPolicy {
        private static readonly HashSet<string> TextExtensions=new HashSet<string>(
            new string[]{".skye",".txt",".css",".js",".cjs",".mjs",".html",".htm",".xml",".json",".yaml",".yml",
                ".properties",".log",".sql",".ps1",".psd1",".psm1",".cs",".java",".md",".csv",".svg",".ini",".config",".bat",".cmd",".sh",
                ".ts",".tsx",".jsx",".scss",".sass",".less",".toml",".conf",".env",".tsv",".py",".rb",".php",".go",".rs",".c",".h",".cpp",".hpp",".vb",".vue",".svelte",".xaml",".xsd",".xsl",".xslt",".wsdl"},
            StringComparer.OrdinalIgnoreCase);
        // Extension is a dispatch hint, not a claim of valid image encoding.
        private static readonly HashSet<string> BinaryImageExtensions=new HashSet<string>(
            new string[]{".png",".apng",".jpg",".jpeg",".jpe",".jfif",".gif",".webp",".avif",
                ".ico",".bmp",".tif",".tiff",".heic",".heif",".svgz",".jxl"},
            StringComparer.OrdinalIgnoreCase);
        public static bool IsBinaryImageCandidate(string name) {
            return BinaryImageExtensions.Contains(Path.GetExtension(name));
        }
        public static bool IsSvgCandidate(string name) {
            return String.Equals(Path.GetExtension(name),".svg",StringComparison.OrdinalIgnoreCase);
        }
        public static bool IsXmlCandidate(string name) {
            string ext=Path.GetExtension(name);
            return IsSvgCandidate(name)||String.Equals(ext,".xml",StringComparison.OrdinalIgnoreCase)||
                String.Equals(ext,".xaml",StringComparison.OrdinalIgnoreCase)||String.Equals(ext,".xsd",StringComparison.OrdinalIgnoreCase)||
                String.Equals(ext,".xsl",StringComparison.OrdinalIgnoreCase)||String.Equals(ext,".xslt",StringComparison.OrdinalIgnoreCase)||
                String.Equals(ext,".wsdl",StringComparison.OrdinalIgnoreCase);
        }
        public static string Kind(string name) {
            if(IsSvgCandidate(name))return "SvgXml";
            if(IsBinaryImageCandidate(name))return "BinaryImage";
            if(IsDocumentBinaryCandidate(name))return "BinaryDocument";
            if(IsZipCandidate(name))return "Zip";
            if(IsTextCandidate(name))return "DeclaredText";
            if(IsExtensionlessCandidate(name))return "ExtensionlessCandidate";
            return "UnclassifiedBinary";
        }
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
