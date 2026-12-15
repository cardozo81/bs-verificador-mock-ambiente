// Read-only filesystem access service for Windows; no output/workspace writes.
using System;
using System.IO;
using System.Collections.Generic;
using System.Security.Cryptography;

namespace CentralBC.Comparator {
    public sealed class InventoryEntry {
        public string RelativePath { get; internal set; }
        public string Kind { get; internal set; }
        public long? Size { get; internal set; }
        public DateTime LastWriteUtc { get; internal set; }
        public DateTime CreationUtc { get; internal set; }
        public FileAttributes Attributes { get; internal set; }
    }
    public sealed class InventoryDiagnostic {
        public string RelativePath { get; internal set; }
        public string Message { get; internal set; }
    }
    public sealed class InventoryResult {
        public string Root { get; internal set; }
        public string Status { get; internal set; }
        public InventoryEntry[] Entries { get; internal set; }
        public InventoryDiagnostic[] Diagnostics { get; internal set; }
    }
    public sealed class FileEvidence {
        public string Status { get; internal set; }
        public string Diagnostic { get; internal set; }
        public string Sha256 { get; internal set; }
        public long? Size { get; internal set; }
        public byte[] Bytes { get; internal set; }
        public string CaptureStatus { get; internal set; }
        public InventoryEntry ObservedMetadata { get; internal set; }
    }
    public static class ReadOnlyFiles {
        // Conservative local drive policy for the prototype. UNC, device, ADS,
        // and relative paths are not accepted. Aliases and malicious races still
        // require handle-based validation before a production writer is enabled.
        public static string LocalPath(string path) {
            if (Environment.OSVersion.Platform != PlatformID.Win32NT)
                throw new PlatformNotSupportedException("Windows prototype.");
            if (String.IsNullOrEmpty(path) || path.Length < 3 ||
                !((path[0]>='A'&&path[0]<='Z')||(path[0]>='a'&&path[0]<='z')) ||
                path[1]!=':' || (path[2]!='\\' && path[2]!='/') ||
                path.IndexOf(':',2)>=0 || path.IndexOfAny(new char[]{'*','?','"','<','>','|'})>=0)
                throw new ArgumentException("Absolute local drive path required.");
            string full=path.Replace('/','\\');
            foreach (string segment in full.Substring(3).Split('\\')) {
                if (segment.Length==0) continue;
                if (segment.EndsWith(".") || segment.EndsWith(" "))
                    throw new ArgumentException("Ambiguous path segment.");
                foreach (char c in segment) if (Char.IsControl(c))
                    throw new ArgumentException("Control character in path.");
                string first=segment.Split('.')[0].ToUpperInvariant();
                if (first=="CON" || first=="PRN" || first=="AUX" || first=="NUL" ||
                    (first.Length==4 && (first.StartsWith("COM",StringComparison.Ordinal) ||
                    first.StartsWith("LPT",StringComparison.Ordinal)) &&
                    (Char.IsDigit(first[3]) || first[3]=='\u00B9' || first[3]=='\u00B2' || first[3]=='\u00B3')))
                    throw new ArgumentException("Reserved device path.");
            }
            full=Path.GetFullPath(full);
            string root=Path.GetPathRoot(full);
            DriveType type=new DriveInfo(root).DriveType;
            if (type!=DriveType.Fixed && type!=DriveType.Removable && type!=DriveType.Ram)
                throw new ArgumentException("Non-local or unsupported drive.");
            return full.Length==root.Length ? root : full.TrimEnd('\\');
        }
        internal static FileAttributes NoReparse(string full) {
            string root=Path.GetPathRoot(full);
            FileAttributes attrs=File.GetAttributes(root);
            if ((attrs & FileAttributes.ReparsePoint)!=0) throw new IOException("Reparse root.");
            string current=root;
            foreach (string s in full.Substring(root.Length).Split('\\')) {
                if (s.Length==0) continue;
                current=Path.Combine(current,s);
                attrs=File.GetAttributes(current);
                if ((attrs & FileAttributes.ReparsePoint)!=0) throw new IOException("Reparse point rejected: "+current);
            }
            return attrs;
        }
        internal static bool Expected(Exception e) {
            return e is IOException || e is UnauthorizedAccessException ||
                e is ArgumentException || e is NotSupportedException ||
                e is System.Security.SecurityException;
        }
        internal static InventoryEntry Inspect(string path,string relative,FileAttributes attrs) {
            bool dir=(attrs & FileAttributes.Directory)!=0;
            FileSystemInfo info=dir ? (FileSystemInfo)new DirectoryInfo(path) : new FileInfo(path);
            info.Refresh();
            if (!info.Exists || info.Attributes!=attrs) throw new IOException("Metadata changed during inspection.");
            return new InventoryEntry { RelativePath=relative, Kind=dir?"Directory":"File",
                Size=dir?(long?)null:((FileInfo)info).Length, Attributes=attrs,
                LastWriteUtc=info.LastWriteTimeUtc, CreationUtc=info.CreationTimeUtc };
        }
        // SHA-256 is computed on exactly the bytes optionally captured for analysis.
        // FileShare.Read rejects concurrent opens for write/delete on Windows;
        // the observations do not guarantee an atomic snapshot of the repositories.
        public static FileEvidence Read(string path,int maxCaptureBytes,bool capture) {
            if(maxCaptureBytes<0 || maxCaptureBytes>134217728) throw new ArgumentOutOfRangeException("maxCaptureBytes");
            try {
                string full=LocalPath(path);
                InventoryEntry before=Inspect(full,"",NoReparse(full));
                if(before.Kind!="File") throw new IOException("Not a regular file.");
                using(FileStream file=new FileStream(full,FileMode.Open,FileAccess.Read,FileShare.Read,65536,FileOptions.SequentialScan))
                using(SHA256 sha=SHA256.Create()) {
                    if(file.Length!=before.Size.Value) throw new IOException("Size changed before reading.");
                    bool keep=capture && file.Length<=maxCaptureBytes;
                    using(MemoryStream memory=keep?new MemoryStream():null) {
                        byte[] buffer=new byte[65536];
                        long total=0; int count;
                        while((count=file.Read(buffer,0,buffer.Length))>0) {
                            total+=count;
                            if(total>before.Size.Value) throw new IOException("File grew during reading.");
                            sha.TransformBlock(buffer,0,count,buffer,0);
                            if(keep) memory.Write(buffer,0,count);
                        }
                        sha.TransformFinalBlock(new byte[0],0,0);
                        InventoryEntry after=Inspect(full,"",NoReparse(full));
                        if(total!=before.Size.Value || file.Length!=total || !ConsistencyComparison.SameMetadata(before,after))
                            throw new IOException("File changed during reading.");
                        return new FileEvidence{Status="Observed",Size=total,
                            Sha256=BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant(),
                            Bytes=keep?memory.ToArray():null,
                            CaptureStatus=keep?"Captured":capture?"LimitExceeded":"NotRequested", ObservedMetadata=after};
                    }
                }
            } catch(Exception ex) {
                if(!Expected(ex)) throw;
                return new FileEvidence{Status="Inconclusive",Diagnostic=ex.Message,CaptureStatus="Unavailable"};
            }
        }
    }
}
