// Read-only filesystem access service for Windows; no output/workspace writes.
using System;
using System.IO;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Threading;
using System.Diagnostics;

namespace CentralBC.Comparator {
    public sealed class InventoryEntry {
        public string RelativePath { get; internal set; }
        public string Kind { get; internal set; }
        public long? Size { get; internal set; }
        public DateTime LastWriteUtc { get; internal set; }
        public DateTime CreationUtc { get; internal set; }
        public FileAttributes Attributes { get; internal set; }
        public string PhysicalIdentity { get; internal set; }
        public uint LinkCount { get; internal set; }
    }
    public sealed class InventoryDiagnostic {
        public string RelativePath { get; internal set; }
        public string Message { get; internal set; }
    }
    public sealed class InventoryResult {
        public string Root { get; internal set; }
        public string RootIdentity { get; internal set; }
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
        public double StreamReadMs {get;internal set;}
        public double ShaMs {get;internal set;}
        public double CaptureCopyMs {get;internal set;}
    }
    public static class ReadOnlyFiles {
        // Conservative local drive policy for the prototype. UNC, device, ADS,
        // and relative paths are not accepted. Native handle checks reject resolved aliases;
        // residual races still require certification before a production writer is enabled.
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
        internal static bool Expected(Exception e) {
            return e is IOException || e is UnauthorizedAccessException ||
                e is ArgumentException || e is NotSupportedException ||
                e is System.Security.SecurityException;
        }
        internal static InventoryEntry Inspect(string path,string relative,FileAttributes attrs) {
            bool directory=(attrs & FileAttributes.Directory)!=0;
            using(var lease=WindowsPathLease.Open(path,directory,false))
                return lease.Metadata(relative,directory);
        }
        // SHA-256 is computed on exactly the bytes optionally captured for analysis.
        // FileShare.Read rejects concurrent opens for write/delete on Windows;
        // the observations do not guarantee an atomic snapshot of the repositories.
        public static FileEvidence Read(string path,int maxCaptureBytes,bool capture) {
            return Read(path,maxCaptureBytes,capture,null,null,CancellationToken.None);
        }
        public static FileEvidence Read(string path,int maxCaptureBytes,bool capture,string root,string rootIdentity,CancellationToken token) {
            if(maxCaptureBytes<0 || maxCaptureBytes>268435456) throw new ArgumentOutOfRangeException("maxCaptureBytes");
            try {
                token.ThrowIfCancellationRequested();
                string full=LocalPath(path);
                using(var lease=WindowsPathLease.Open(full,false,true))
                using(SHA256 sha=SHA256.Create()) {
                    if(root!=null) lease.RequireAncestor(root,rootIdentity);
                    InventoryEntry before=lease.Metadata("",false);
                    using(FileStream file=new FileStream(lease.Leaf,FileAccess.Read,65536,false)) {
                    if(file.Length!=before.Size.Value) throw new IOException("Size changed before reading.");
                    bool keep=capture && file.Length<=maxCaptureBytes;
                    {
                        byte[] captured=keep?new byte[(int)before.Size.Value]:null;
                        // Read directly into the final bounded capture where possible.
                        // A separate small buffer handles streaming and the EOF probe,
                        // so growth is still detected even with a full/empty capture.
                        byte[] buffer=new byte[65536];
                        long total=0,readTicks=0,shaTicks=0; int count;
                        while(true) {
                            token.ThrowIfCancellationRequested();
                            bool direct=keep&&total<before.Size.Value;
                            byte[] target=direct?captured:buffer;
                            int offset=direct?(int)total:0;
                            int requested=direct?(int)Math.Min(65536L,before.Size.Value-total):buffer.Length;
                            long mark=Stopwatch.GetTimestamp();
                            count=file.Read(target,offset,requested);
                            readTicks+=Stopwatch.GetTimestamp()-mark;
                            if(count<=0)break;
                            token.ThrowIfCancellationRequested();
                            total+=count;
                            if(total>before.Size.Value) throw new IOException("File grew during reading.");
                            mark=Stopwatch.GetTimestamp();
                            sha.TransformBlock(target,offset,count,target,offset);
                            shaTicks+=Stopwatch.GetTimestamp()-mark;
                        }
                        token.ThrowIfCancellationRequested();
                        long finalMark=Stopwatch.GetTimestamp();
                        sha.TransformFinalBlock(new byte[0],0,0);
                        string digest=BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant();
                        shaTicks+=Stopwatch.GetTimestamp()-finalMark;
                        double ms=1000.0/Stopwatch.Frequency;
                        InventoryEntry after=lease.Metadata("",false);
                        if(total!=before.Size.Value || file.Length!=total || !ConsistencyComparison.SameMetadata(before,after))
                            throw new IOException("File changed during reading.");
                        return new FileEvidence{Status="Observed",Size=total,
                            Sha256=digest,StreamReadMs=readTicks*ms,ShaMs=shaTicks*ms,CaptureCopyMs=0,
                            Bytes=captured,
                            CaptureStatus=keep?"Captured":capture?"LimitExceeded":"NotRequested", ObservedMetadata=after};
                    }
                    }
                }
            } catch(OperationCanceledException) {
                return new FileEvidence{Status="Cancelled",CaptureStatus="Unavailable"};
            } catch(Exception ex) {
                if(!Expected(ex)) throw;
                return new FileEvidence{Status="Inconclusive",Diagnostic=ex.Message,CaptureStatus="Unavailable"};
            }
        }
    }
}
