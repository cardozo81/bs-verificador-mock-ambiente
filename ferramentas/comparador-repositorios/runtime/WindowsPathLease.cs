// Native read-only handle checks. Keep ancestors open during enumeration/read.
// No create, delete, write, privilege elevation or reparse traversal.
using System;
using System.IO;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace CentralBC.Comparator {
    internal sealed class WindowsPathLease : IDisposable {
        [StructLayout(LayoutKind.Sequential)]
        private struct NativeTime { public uint Low,High; }
        [StructLayout(LayoutKind.Sequential)]
        private struct NativeInfo {
            public uint Attributes;
            public NativeTime Creation,Access,Write;
            public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,ExactSpelling=true)]
        private static extern SafeFileHandle CreateFileW(string name,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle,out NativeInfo info);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,ExactSpelling=true)]
        private static extern uint GetFinalPathNameByHandleW(SafeFileHandle handle,StringBuilder name,uint size,uint flags);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle handle);

        private readonly List<SafeFileHandle> handles=new List<SafeFileHandle>();
        private readonly List<string> paths=new List<string>();
        private readonly List<string> identities=new List<string>();
        internal SafeFileHandle Leaf { get { return handles[handles.Count-1]; } }
        private static IOException Error(string operation) {
            return new IOException(operation+" failed (Win32 "+Marshal.GetLastWin32Error()+").");
        }
        private static string Identity(NativeInfo info) {
            return info.Volume.ToString("X8")+":"+info.IndexHigh.ToString("X8")+info.IndexLow.ToString("X8");
        }
        private static DateTime Time(NativeTime t) {
            return DateTime.FromFileTimeUtc(((long)t.High<<32)|t.Low);
        }
        internal static void ValidateNewFile(SafeFileHandle handle,string path) {
            NativeInfo info=Inspect(handle,path,false);
            if(info.Links!=1 || info.SizeHigh!=0 || info.SizeLow!=0)
                throw new IOException("New workspace file is not empty with a single link.");
        }
        internal static void ValidateOwnedFile(SafeFileHandle handle,string path,long size) {
            NativeInfo info=Inspect(handle,path,false);
            if(info.Links!=1 || (((long)info.SizeHigh<<32)|info.SizeLow)!=size)
                throw new IOException("Owned file link count or size changed.");
        }
        private static NativeInfo Inspect(SafeFileHandle handle,string path,bool directory) {
            if(GetFileType(handle)!=1) throw new IOException("Not a disk handle.");
            NativeInfo info;
            if(!GetFileInformationByHandle(handle,out info)) throw Error("GetFileInformationByHandle");
            FileAttributes attrs=(FileAttributes)info.Attributes;
            if((attrs&FileAttributes.ReparsePoint)!=0) throw new IOException("Reparse point rejected: "+path);
            if(((attrs&FileAttributes.Directory)!=0)!=directory) throw new IOException("Unexpected file/directory type: "+path);
            if(info.IndexHigh==0 && info.IndexLow==0) throw new IOException("File identity unavailable: "+path);
            var name=new StringBuilder(32768);
            uint length=GetFinalPathNameByHandleW(handle,name,(uint)name.Capacity,0);
            if(length==0 || length>=name.Capacity) throw Error("GetFinalPathNameByHandleW");
            string actual=name.ToString();
            if(!actual.StartsWith(@"\\?\",StringComparison.Ordinal) ||
                !String.Equals(actual.Substring(4),path,StringComparison.OrdinalIgnoreCase))
                throw new IOException("Resolved path alias or mismatch: "+path);
            return info;
        }
        private void OpenOne(string path,bool directory,bool readContent) {
            // LIST_DIRECTORY establishes directory read sharing. A content handle
            // excludes writers/deleters; directory handles exclude deletion but
            // allow normal child writes, which final revalidation must detect.
            uint access=directory?0x81u:readContent?0x80000000u:0x80u;
            uint share=directory || !readContent?3u:1u;
            SafeFileHandle h=CreateFileW(path,access,share,IntPtr.Zero,3,0x02200000u,IntPtr.Zero);
            if(h.IsInvalid) { IOException e=Error("CreateFileW"); h.Dispose(); throw e; }
            try {
                NativeInfo info=Inspect(h,path,directory);
                handles.Add(h); paths.Add(path); identities.Add(Identity(info));
            } catch { h.Dispose(); throw; }
        }
        internal static WindowsPathLease Open(string full,bool directory,bool readContent) {
            var lease=new WindowsPathLease();
            try {
                string root=Path.GetPathRoot(full);
                if(String.IsNullOrEmpty(root)) throw new IOException("Local root required.");
                lease.OpenOne(root,true,false);
                string current=root;
                string[] parts=full.Substring(root.Length).Split(new char[]{'\\'},StringSplitOptions.RemoveEmptyEntries);
                if(parts.Length==0 && !directory) throw new IOException("Root is not a file.");
                for(int i=0;i<parts.Length;i++) {
                    current=Path.Combine(current,parts[i]);
                    bool last=i==parts.Length-1;
                    lease.OpenOne(current,!last || directory,last && readContent);
                }
                lease.Check(directory);
                return lease;
            } catch { lease.Dispose(); throw; }
        }
        private NativeInfo Check(bool directory) {
            NativeInfo last=new NativeInfo();
            for(int i=0;i<handles.Count;i++) {
                last=Inspect(handles[i],paths[i],i<handles.Count-1 || directory);
                if(!String.Equals(Identity(last),identities[i],StringComparison.Ordinal))
                    throw new IOException("Handle identity changed: "+paths[i]);
            }
            return last;
        }
        internal string[] AncestorIdentities {
            get { return identities.ToArray(); }
        }
        internal bool ContainsIdentity(string identity) {
            return identities.Contains(identity);
        }
        internal void RequireAncestor(string path,string identity) {
            for(int i=0;i<paths.Count;i++)
                if(String.Equals(paths[i],path,StringComparison.OrdinalIgnoreCase) &&
                   String.Equals(identities[i],identity,StringComparison.Ordinal)) return;
            throw new IOException("Expected source root identity not present in the validated handle chain.");
        }
        internal InventoryEntry Metadata(string relative,bool directory) {
            NativeInfo info=Check(directory);
            long size=((long)info.SizeHigh<<32)|info.SizeLow;
            if(size<0) throw new IOException("Unsupported file size.");
            return new InventoryEntry {
                RelativePath=relative,Kind=directory?"Directory":"File",
                Size=directory?(long?)null:size,Attributes=(FileAttributes)info.Attributes,
                LastWriteUtc=Time(info.Write),CreationUtc=Time(info.Creation),
                PhysicalIdentity=Identity(info),LinkCount=info.Links
            };
        }
        public void Dispose() {
            for(int i=handles.Count-1;i>=0;i--) handles[i].Dispose();
            handles.Clear();paths.Clear();identities.Clear();
        }
    }
}
