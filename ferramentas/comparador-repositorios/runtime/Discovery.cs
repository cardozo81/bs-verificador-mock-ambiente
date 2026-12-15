// Inventory engine: full identities and coverage, no content reads.
using System;
using System.IO;
using System.Collections.Generic;
namespace CentralBC.Comparator {
    public static class Discovery {
        private static string Relative(string prefix,string path) {
            if (!path.StartsWith(prefix,StringComparison.OrdinalIgnoreCase))
                throw new IOException("Enumeration returned path outside root.");
            return path.Substring(prefix.Length);
        }
        public static InventoryResult Inventory(string path,int maxEntries) {
            if(maxEntries<1) throw new ArgumentOutOfRangeException("maxEntries");
            string root=ReadOnlyFiles.LocalPath(path);
            string prefix=root.EndsWith("\\",StringComparison.Ordinal)?root:root+"\\";
            List<InventoryEntry> entries=new List<InventoryEntry>();
            List<InventoryDiagnostic> errors=new List<InventoryDiagnostic>();
            Stack<string> pending=new Stack<string>();
            string rootIdentity=null;
            pending.Push(root);
            while(pending.Count>0) {
                string folder=pending.Pop();
                string relative=String.Equals(folder,root,StringComparison.Ordinal)?"":Relative(prefix,folder);
                try {
                    using(var folderLease=WindowsPathLease.Open(folder,true,false)) {
                    InventoryEntry folderBefore=folderLease.Metadata(relative,true);
                    if(relative.Length==0) rootIdentity=folderBefore.PhysicalIdentity;
                    // Enumerate incrementally; on partial enumeration an error covers this subtree.
                    foreach(string child in Directory.EnumerateFileSystemEntries(folder)) {
                        if(entries.Count>=maxEntries) {
                            errors.Add(new InventoryDiagnostic{RelativePath="",Message="Inventory entry limit exceeded."});
                            pending.Clear();
                            break;
                        }
                        string rel=Relative(prefix,child);
                        try {
                            if(!String.Equals(ReadOnlyFiles.LocalPath(child),child,StringComparison.Ordinal))
                                throw new IOException("Non-canonical entry path.");
                            FileAttributes attrs=File.GetAttributes(child);
                            if((attrs&FileAttributes.ReparsePoint)!=0) throw new IOException("Reparse point rejected: "+child);
                            InventoryEntry entry=ReadOnlyFiles.Inspect(child,rel,attrs);
                            entries.Add(entry);
                            if(entry.Kind=="Directory") pending.Push(child);
                        } catch(Exception ex) {
                            if(!ReadOnlyFiles.Expected(ex)) throw;
                            errors.Add(new InventoryDiagnostic{RelativePath=rel,Message=ex.Message});
                        }
                    }
                    if(!ConsistencyComparison.SameMetadata(folderBefore,folderLease.Metadata(relative,true)))
                        throw new IOException("Directory metadata changed during enumeration.");
                    }
                } catch(Exception ex) {
                    if(!ReadOnlyFiles.Expected(ex)) throw;
                    errors.Add(new InventoryDiagnostic{RelativePath=relative,Message=ex.Message});
                }
            }
            entries.Sort(delegate(InventoryEntry a,InventoryEntry b){return StringComparer.Ordinal.Compare(a.RelativePath,b.RelativePath);});
            Dictionary<string,string> seen=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            foreach(InventoryEntry entry in entries) {
                string previous;
                if(seen.TryGetValue(entry.RelativePath,out previous))
                    errors.Add(new InventoryDiagnostic{RelativePath=entry.RelativePath,Message="Case-insensitive collision with "+previous});
                else seen.Add(entry.RelativePath,entry.RelativePath);
            }
            return new InventoryResult{Root=root,RootIdentity=rootIdentity,Status=errors.Count==0?"Observed":"Partial",Entries=entries.ToArray(),Diagnostics=errors.ToArray()};
        }
    }
}
