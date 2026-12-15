// Experimental Windows-only file-backed workspace. No path-based create/delete.
// Existing disjoint directory is leased; a single random leaf is created relative
// to its handle using FILE_CREATE and FILE_DELETE_ON_CLOSE. No reopen or recovery.
using System;
using System.IO;
using System.Runtime.InteropServices;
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
        private static SafeFileHandle CreateLeaf(WindowsPathLease parent,string leaf) {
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
                    0x100u,0,2,0x00201060u,IntPtr.Zero,0);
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
        public static Stream Open(string rootA,string rootB,string directory) {
            string a=ReadOnlyFiles.LocalPath(rootA),b=ReadOnlyFiles.LocalPath(rootB),
                d=ReadOnlyFiles.LocalPath(directory);
            WindowsPathLease la=null,lb=null,ld=null;
            SafeFileHandle file=null;
            try {
                la=WindowsPathLease.Open(a,true,false);
                lb=WindowsPathLease.Open(b,true,false);
                ld=WindowsPathLease.Open(d,true,false);
                if(DestinationPolicy.Overlap(la,ld,a,d)||DestinationPolicy.Overlap(lb,ld,b,d))
                    throw new IOException("Workspace directory overlaps a source tree.");
                // No user-supplied leaf, no recursive creation, no existing file access.
                string leaf=".bc-compare-"+Guid.NewGuid().ToString("N")+".tmp";
                file=CreateLeaf(ld,leaf);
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
