// Experimental Windows-only file-backed workspace. No path-based create/delete.
// Existing disjoint directory is leased; a single random leaf is created relative
// to its handle using FILE_CREATE and FILE_DELETE_ON_CLOSE. No reopen or recovery.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using Microsoft.Win32.SafeHandles;
namespace CentralBC.Comparator {
    public static class TemporaryWorkspace {
        [StructLayout(LayoutKind.Sequential)]
        private struct UnicodeString {
            public ushort Length,MaximumLength;
            public IntPtr Buffer;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct ObjectAttributes {
            public int Length;
            public IntPtr RootDirectory,ObjectName;
            public uint Attributes;
            public IntPtr SecurityDescriptor,SecurityQualityOfService;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct IoStatusBlock {
            public IntPtr Status,Information;
        }
        [DllImport("ntdll.dll",ExactSpelling=true)]
        private static extern int NtCreateFile(out IntPtr handle,uint access,ref ObjectAttributes attributes,
            out IoStatusBlock status,IntPtr allocationSize,uint fileAttributes,uint share,uint disposition,
            uint options,IntPtr eaBuffer,uint eaLength);
        private sealed class LeasedStream : FileStream {
            private WindowsPathLease[] leases;
            internal LeasedStream(SafeFileHandle handle,WindowsPathLease[] leases)
                :base(handle,FileAccess.ReadWrite,65536,false) { this.leases=leases; }
            protected override void Dispose(bool disposing) {
                try { base.Dispose(disposing); }
                finally {
                    if(leases!=null) {
                        for(int i=leases.Length-1;i>=0;i--) leases[i].Dispose();
                        leases=null;
                    }
                }
            }
        }
        [DllImport("ntdll.dll",ExactSpelling=true)]
        private static extern int NtSetInformationFile(SafeFileHandle file,out IoStatusBlock status,
            IntPtr information,uint length,int informationClass);
        [StructLayout(LayoutKind.Sequential)]
        private struct RenameInfo {
            public byte ReplaceIfExists;
            public IntPtr RootDirectory;
            public uint FileNameLength;
            public ushort FileName;
        }
        private static void RequireSuccess(int status,string operation) {
            if(status!=0) throw new IOException(operation+" failed (NTSTATUS 0x"+unchecked((uint)status).ToString("X8")+").");
        }
        private static void RenameExclusive(SafeFileHandle file,WindowsPathLease parent,string leaf) {
            byte[] name=Encoding.Unicode.GetBytes(leaf);
            int rootOffset=Marshal.OffsetOf(typeof(RenameInfo),"RootDirectory").ToInt32();
            int lengthOffset=Marshal.OffsetOf(typeof(RenameInfo),"FileNameLength").ToInt32();
            int nameOffset=Marshal.OffsetOf(typeof(RenameInfo),"FileName").ToInt32();
            int length=nameOffset+name.Length;
            IntPtr info=Marshal.AllocHGlobal(length);
            bool held=false;
            try {
                Marshal.Copy(new byte[length],0,info,length);
                parent.Leaf.DangerousAddRef(ref held);
                Marshal.WriteIntPtr(info,rootOffset,parent.Leaf.DangerousGetHandle());
                Marshal.WriteInt32(info,lengthOffset,name.Length);
                Marshal.Copy(name,0,IntPtr.Add(info,nameOffset),name.Length);
                IoStatusBlock ios;
                RequireSuccess(NtSetInformationFile(file,out ios,info,(uint)length,10),"Exclusive workspace rename");
            } finally {
                if(held)parent.Leaf.DangerousRelease();
                Marshal.FreeHGlobal(info);
            }
        }
        private static void DeleteOwnedFile(SafeFileHandle file) {
            IntPtr info=Marshal.AllocHGlobal(1);
            try {
                Marshal.WriteByte(info,1);
                IoStatusBlock ios;
                RequireSuccess(NtSetInformationFile(file,out ios,info,1,13),"Delete incomplete export");
            } finally { Marshal.FreeHGlobal(info); }
        }
        private static SafeFileHandle CreateLeaf(WindowsPathLease parent,string leaf,bool deleteOnClose) {
            IntPtr buffer=IntPtr.Zero,name=IntPtr.Zero;
            bool held=false;
            try {
                buffer=Marshal.StringToHGlobalUni(leaf);
                var us=new UnicodeString{Length=(ushort)(leaf.Length*2),
                    MaximumLength=(ushort)((leaf.Length+1)*2),Buffer=buffer};
                name=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(UnicodeString)));
                Marshal.StructureToPtr(us,name,false);
                parent.Leaf.DangerousAddRef(ref held);
                var oa=new ObjectAttributes{Length=Marshal.SizeOf(typeof(ObjectAttributes)),
                    RootDirectory=parent.Leaf.DangerousGetHandle(),ObjectName=name,
                    Attributes=0x1040u}; // OBJ_DONT_REPARSE | OBJ_CASE_INSENSITIVE
                IntPtr raw;IoStatusBlock ios;
                // SYNCHRONIZE | DELETE | READ/WRITE_ATTRIBUTES | READ/WRITE_DATA;
                // FILE_ATTRIBUTE_TEMPORARY; no sharing; FILE_CREATE (never replace);
                // OPEN_REPARSE_POINT | DELETE_ON_CLOSE | NON_DIRECTORY | SYNCHRONOUS.
                int status=NtCreateFile(out raw,0x00110183u,ref oa,out ios,IntPtr.Zero,
                    deleteOnClose?0x100u:0x80u,0,2,deleteOnClose?0x00201060u:0x00200060u,IntPtr.Zero,0);
                if(status<0) throw new IOException("Workspace creation failed (NTSTATUS 0x"+
                    unchecked((uint)status).ToString("X8")+").");
                var handle=new SafeFileHandle(raw,true);
                if(handle.IsInvalid){handle.Dispose();throw new IOException("Invalid workspace handle.");}
                return handle;
            }finally{
                if(held) parent.Leaf.DangerousRelease();
                if(name!=IntPtr.Zero)Marshal.FreeHGlobal(name);
                if(buffer!=IntPtr.Zero)Marshal.FreeHGlobal(buffer);
            }
        }
        // Trusted caller supplies the private, already validated bundle stream.
        // A .part name is never a published ZIP. On abrupt process death it may
        // remain; no future run traverses or removes foreign/old staging files.
        public sealed class PublishedFile {
            public string Path { get; internal set; }
            public string Sha256 { get; internal set; }
            public long Size { get; internal set; }
        }
        public static PublishedFile PublishVerified(Stream source,string rootA,string identityA,
            string rootB,string identityB,string directory,CancellationToken token) {
            return PublishVerifiedCore(source,rootA,identityA,rootB,identityB,directory,token,false,false);
        }
        public static PublishedFile PublishVerifiedText(Stream source,string rootA,string identityA,
            string rootB,string identityB,string directory,CancellationToken token) {
            return PublishVerifiedCore(source,rootA,identityA,rootB,identityB,directory,token,true,false);
        }
        public static PublishedFile PublishDiagnosticLog(Stream source,string rootA,string identityA,
            string rootB,string identityB,string directory,CancellationToken token) {
            return PublishVerifiedCore(source,rootA,identityA,rootB,identityB,directory,token,true,true);
        }
        private static PublishedFile PublishVerifiedCore(Stream source,string rootA,string identityA,
            string rootB,string identityB,string directory,CancellationToken token,bool text,bool diagnostic) {
            if(source==null||!source.CanRead||!source.CanSeek||source.Length<=0)
                throw new ArgumentException("Verified nonempty seekable bundle required.");
            token.ThrowIfCancellationRequested();
            string a=ReadOnlyFiles.LocalPath(rootA),b=ReadOnlyFiles.LocalPath(rootB),d=ReadOnlyFiles.LocalPath(directory);
            using(var la=WindowsPathLease.Open(a,true,false))
            using(var lb=WindowsPathLease.Open(b,true,false))
            using(var ld=WindowsPathLease.Open(d,true,false)) {
                if(la.Metadata("",true).PhysicalIdentity!=identityA||lb.Metadata("",true).PhysicalIdentity!=identityB)
                    throw new IOException("Source root identity no longer matches the session.");
                if(DestinationPolicy.Overlap(la,ld,a,d)||DestinationPolicy.Overlap(lb,ld,b,d))
                    throw new IOException("Export directory overlaps a source tree.");
                string id=Guid.NewGuid().ToString("N");
                string staging=".bc-export-"+id+".part",leaf=diagnostic?"diagnostico-comparacao-"+id+".txt":text?"lista-comparacao-"+id+".txt":"comparacao-"+id+".zip";
                string stagingPath=Path.Combine(d,staging),finalPath=Path.Combine(d,leaf);
                SafeFileHandle file=null; FileStream target=null;
                bool committed=false;
                try {
                    file=CreateLeaf(ld,staging,false);
                    WindowsPathLease.ValidateNewFile(file,stagingPath);
                    target=new FileStream(file,FileAccess.ReadWrite,65536,false);
                    long size=source.Length,total=0;
                    source.Position=0;
                    byte[] buffer=new byte[65536],expected;
                    using(var sha=SHA256.Create()) {
                        int count;
                        while((count=source.Read(buffer,0,buffer.Length))>0) {
                            token.ThrowIfCancellationRequested();
                            total+=count;
                            if(total>size)throw new IOException("Bundle stream grew.");
                            sha.TransformBlock(buffer,0,count,buffer,0);
                            target.Write(buffer,0,count);
                        }
                        sha.TransformFinalBlock(new byte[0],0,0);expected=sha.Hash;
                    }
                    if(total!=size||source.Length!=size)throw new IOException("Bundle size changed.");
                    target.Flush(true);target.Position=0;
                    byte[] actual;
                    using(var sha=SHA256.Create()) {
                        int count;
                        while((count=target.Read(buffer,0,buffer.Length))>0) {
                            token.ThrowIfCancellationRequested();sha.TransformBlock(buffer,0,count,buffer,0);
                        }
                        sha.TransformFinalBlock(new byte[0],0,0);actual=sha.Hash;
                    }
                    if(!String.Equals(BitConverter.ToString(expected),BitConverter.ToString(actual),StringComparison.Ordinal))
                        throw new IOException("Export copy hash mismatch.");
                    WindowsPathLease.ValidateOwnedFile(file,stagingPath,size);
                    // Revalidate directory identities/attributes with held handles before rename.
                    if(DestinationPolicy.Overlap(la,ld,a,d)||DestinationPolicy.Overlap(lb,ld,b,d))
                        throw new IOException("Export directory no longer disjoint.");
                    token.ThrowIfCancellationRequested();
                    RenameExclusive(file,ld,leaf);
                    committed=true;
                    return new PublishedFile{Path=finalPath,Size=size,
                        Sha256=BitConverter.ToString(actual).Replace("-","").ToLowerInvariant()};
                } finally {
                    try {
                        if(!committed&&file!=null&&!file.IsInvalid&&!file.IsClosed)
                            DeleteOwnedFile(file);
                    } finally {
                        if(target!=null)target.Dispose();else if(file!=null)file.Dispose();
                    }
                }
            }
        }
        // Explicit-pair diagnostic: observe directory identity without enumerating
        // children. Subsequent workspace leases must match these identities.
        public static string ObserveDirectoryIdentity(string directory){
            string path=ReadOnlyFiles.LocalPath(directory);
            using(var lease=WindowsPathLease.Open(path,true,false))
                return lease.Metadata("",true).PhysicalIdentity;
        }
        public static Stream Open(string rootA,string rootB,string directory) {
            return Open(rootA,rootB,directory,null,null);
        }
        public static Stream Open(string rootA,string rootB,string directory,string identityA,string identityB) {
            string a=ReadOnlyFiles.LocalPath(rootA),b=ReadOnlyFiles.LocalPath(rootB),
                d=ReadOnlyFiles.LocalPath(directory);
            WindowsPathLease la=null,lb=null,ld=null;
            SafeFileHandle file=null;
            try {
                la=WindowsPathLease.Open(a,true,false);
                lb=WindowsPathLease.Open(b,true,false);
                ld=WindowsPathLease.Open(d,true,false);
                if((identityA!=null && la.Metadata("",true).PhysicalIdentity!=identityA)||
                   (identityB!=null && lb.Metadata("",true).PhysicalIdentity!=identityB))
                    throw new IOException("Source root identity no longer matches the session.");
                if(DestinationPolicy.Overlap(la,ld,a,d)||DestinationPolicy.Overlap(lb,ld,b,d))
                    throw new IOException("Workspace directory overlaps a source tree.");
                // No user-supplied leaf, no recursive creation, no existing file access.
                string leaf=".bc-compare-"+Guid.NewGuid().ToString("N")+".tmp";
                file=CreateLeaf(ld,leaf,true);
                WindowsPathLease.ValidateNewFile(file,Path.Combine(d,leaf));
                var stream=new LeasedStream(file,new WindowsPathLease[]{la,lb,ld});
                file=null;la=lb=ld=null;
                return stream;
            }finally{
                if(file!=null)file.Dispose();
                if(ld!=null)ld.Dispose();
                if(lb!=null)lb.Dispose();
                if(la!=null)la.Dispose();
            }
        }
    }
}
