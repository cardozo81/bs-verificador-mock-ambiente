// Experimental run-scoped store; no paths, database provider or network.
// Caller supplies a fresh readable/writable/seekable stream. No reopen/cache.
using System;
using System.IO;
using System.Text;
using System.Security.Cryptography;
using System.Collections.Generic;
namespace CentralBC.Comparator {
    public sealed class EvidenceIndexRow {
        public int Id { get; internal set; }
        public string Path { get; internal set; }
        public string AlternatePath { get; internal set; }
        public string Category { get; internal set; }
        public string ContentKind { get; internal set; }
        public bool Incomplete { get; internal set; }
        public long? SizeA { get; internal set; }
        public long? SizeB { get; internal set; }
        public bool HasDirectory { get; internal set; }
        internal long Offset;
        internal int Length;
        internal byte[] PayloadHash;
    }
    public sealed class IndexedEvidenceStore : IDisposable {
        private readonly Stream stream;
        private readonly object gate=new object();
        private readonly long maxBytes;
        private readonly int maxRecords;
        private readonly List<EvidenceIndexRow> rows=new List<EvidenceIndexRow>();
        private readonly Dictionary<string,int> counts=new Dictionary<string,int>(StringComparer.Ordinal);
        private static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        private bool sealedStore,disposed,faulted;
        private long expectedLength;
        // Length is derived from successful appends, not from an untrusted backing stream.
        private void VerifyLength() {
            if(stream.Length!=expectedLength) throw new IOException("Evidence stream length mismatch.");
        }
        public IndexedEvidenceStore(Stream backing,long maxBytes,int maxRecords) {
            if(backing==null||!backing.CanRead||!backing.CanWrite||!backing.CanSeek||backing.Length!=0)
                throw new ArgumentException("Fresh empty seekable stream required.");
            if(maxBytes<1||maxRecords<1||maxRecords>1000000) throw new ArgumentOutOfRangeException("limits");
            stream=backing;this.maxBytes=maxBytes;this.maxRecords=maxRecords;
        }
        private void Check(bool read) {
            if(disposed) throw new ObjectDisposedException("IndexedEvidenceStore");
            if(faulted) throw new InvalidOperationException("Store faulted.");
            if(read!=sealedStore) throw new InvalidOperationException(read?"Evidence not sealed.":"Evidence already sealed.");
        }
        public int Count { get { lock(gate) { return rows.Count; } } }
        public long PayloadBytes { get { lock(gate) { return stream.Length; } } }
        public bool IsSealed { get { lock(gate) { return sealedStore&&!disposed&&!faulted; } } }
        public void Append(string path,string alternatePath,string category,bool incomplete,string json) {
            Append(path,alternatePath,category,null,incomplete,json);
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json) {
            Append(path,alternatePath,category,contentKind,incomplete,json,null,null,contentKind=="Directory"||category=="Directory");
        }
        public void Append(string path,string alternatePath,string category,string contentKind,bool incomplete,string json,long? sizeA,long? sizeB,bool hasDirectory) {
            lock(gate) {
                Check(false);
                try {
                    if(String.IsNullOrEmpty(path)||String.IsNullOrEmpty(category)||String.IsNullOrEmpty(json))
                        throw new ArgumentException("Index identity, category and payload required.");
                    if(rows.Count>=maxRecords) throw new IOException("Evidence record limit exceeded.");
                    int length=Utf8.GetByteCount(json);
                    VerifyLength();
                    long offset=expectedLength;
                    if(length>maxBytes-offset) throw new IOException("Evidence byte limit exceeded.");
                    byte[] bytes=Utf8.GetBytes(json);
                    byte[] hash;using(var sha=SHA256.Create())hash=sha.ComputeHash(bytes);
                    stream.Position=offset;stream.Write(bytes,0,bytes.Length);
                    expectedLength=offset+length;
                    rows.Add(new EvidenceIndexRow{Id=rows.Count+1,Path=path,AlternatePath=alternatePath,
                        Category=category,ContentKind=contentKind,Incomplete=incomplete,SizeA=sizeA,SizeB=sizeB,HasDirectory=hasDirectory,Offset=offset,Length=length,PayloadHash=hash});
                    int count;counts.TryGetValue(category,out count);counts[category]=count+1;
                } catch { faulted=true;throw; }
            }
        }
        public void Seal(int expectedCount) {
            lock(gate) {
                Check(false);
                if(expectedCount!=rows.Count) { faulted=true;throw new IOException("Evidence count mismatch."); }
                try { stream.Flush();VerifyLength();sealedStore=true; } catch { faulted=true;throw; }
            }
        }
        public Dictionary<string,int> Counts() {
            lock(gate) {
                Check(true);return new Dictionary<string,int>(counts,StringComparer.Ordinal);
            }
        }
        // Directory totals count index rows, not bytes; an ambiguous row is counted
        // once even if both paths fall under the same directory.
        private static bool Under(string path,string directory) {
            if(path==null)return false;
            if(directory.Length==0)return true;
            return path.StartsWith(directory+"\\",StringComparison.Ordinal);
        }
        public Dictionary<string,int> DirectoryCounts(string directory) {
            lock(gate) {
                Check(true);
                if(directory==null)directory="";
                if(directory.StartsWith("\\",StringComparison.Ordinal)||directory.EndsWith("\\",StringComparison.Ordinal)||
                    directory.IndexOf('/')>=0)throw new ArgumentException("Relative directory required.");
                if(directory.Length>0)foreach(string part in directory.Split('\\'))
                    if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
                var result=new Dictionary<string,int>(StringComparer.Ordinal);
                foreach(var row in rows) {
                    if(!Under(row.Path,directory)&&!Under(row.AlternatePath,directory))continue;
                    int count;result.TryGetValue(row.Category,out count);result[row.Category]=count+1;
                }
                return result;
            }
        }
        private static bool DirectChild(string path,string directory) {
            if(!Under(path,directory))return false;
            int start=directory.Length==0?0:directory.Length+1;
            return path.IndexOf('\\',start)<0;
        }
        public int DirectoryChildCount(string directory) {
            lock(gate) {
                Check(true);if(directory==null)directory="";
                int count=0;foreach(var row in rows)if(DirectChild(row.Path,directory))count++;
                return count;
            }
        }
        // Children of a real directory prefix; no invented folders or case folding.
        public EvidenceIndexRow[] DirectoryPage(string directory,int offset,int limit) {
            lock(gate) {
                Check(true);
                if(directory==null)directory="";
                if(offset<0||limit<1||limit>500)throw new ArgumentOutOfRangeException("page");
                if(directory.IndexOf('/')>=0||directory.IndexOf(':')>=0)throw new ArgumentException("Relative directory required.");
                if(directory.Length>0)foreach(string part in directory.Split('\\'))
                    if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
                var result=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!DirectChild(row.Path,directory))continue;
                    if(offset>0){offset--;continue;}
                    result.Add(row);if(result.Count==limit)break;
                }
                return result.ToArray();
            }
        }
        // Folder-only children for the lazy tree. No filesystem consultation.
        public int DirectoryFolderCount(string directory) {
            lock(gate) {
                Check(true);ValidateDirectory(directory);
                int count=0;
                foreach(var row in rows)
                    if(row.HasDirectory&&DirectChild(row.Path,directory))count++;
                return count;
            }
        }
        private static void ValidateDirectory(string directory) {
            if(directory==null)throw new ArgumentNullException("directory");
            if(directory.IndexOf('/')>=0||directory.IndexOf(':')>=0)throw new ArgumentException("Relative directory required.");
            if(directory.Length>0)foreach(string part in directory.Split('\\'))
                if(part.Length==0||part=="."||part=="..")throw new ArgumentException("Relative directory required.");
        }
        public EvidenceIndexRow[] DirectoryFolderPage(string directory,int offset,int limit) {
            lock(gate) {
                Check(true);ValidateDirectory(directory);
                if(offset<0||limit<1||limit>500)throw new ArgumentOutOfRangeException("page");
                var result=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!row.HasDirectory||!DirectChild(row.Path,directory))continue;
                    if(offset>0){offset--;continue;}
                    result.Add(row);if(result.Count==limit)break;
                }
                return result.ToArray();
            }
        }
        public int MatchCount(string category,string query,string contentKind,bool incompleteOnly) {
            lock(gate) {
                Check(true);int count=0;
                foreach(var row in rows) if(Matches(row,category,query,contentKind,incompleteOnly)) count++;
                return count;
            }
        }
        private static bool Matches(EvidenceIndexRow row,string category,string query,string contentKind,bool incompleteOnly) {
            if(!String.IsNullOrEmpty(category)&&!String.Equals(category,row.Category,StringComparison.Ordinal)) return false;
            if(!String.IsNullOrEmpty(contentKind)&&!String.Equals(contentKind,row.ContentKind,StringComparison.Ordinal)) return false;
            if(incompleteOnly&&!row.Incomplete) return false;
            return String.IsNullOrEmpty(query)||row.Path.IndexOf(query,StringComparison.OrdinalIgnoreCase)>=0||
                (row.AlternatePath!=null&&row.AlternatePath.IndexOf(query,StringComparison.OrdinalIgnoreCase)>=0);
        }
        // Search is display-only case-insensitive substring; comparison identity stays ordinal.
        // Offset is applied after filtering, no materialization of all matching payloads.
        public EvidenceIndexRow[] Page(string category,string query,bool incompleteOnly,int offset,int limit) {
            return Page(category,query,null,incompleteOnly,offset,limit);
        }
        public EvidenceIndexRow[] Page(string category,string query,string contentKind,bool incompleteOnly,int offset,int limit) {
            lock(gate) {
                Check(true);
                if(offset<0||limit<1||limit>500) throw new ArgumentOutOfRangeException("page");
                var found=new List<EvidenceIndexRow>();
                foreach(var row in rows) {
                    if(!Matches(row,category,query,contentKind,incompleteOnly))continue;
                    if(offset>0) { offset--;continue; }
                    found.Add(row);if(found.Count==limit) break;
                }
                return found.ToArray();
            }
        }
        public string Read(int id) {
            lock(gate) {
                Check(true);
                if(id<1||id>rows.Count) throw new ArgumentOutOfRangeException("id");
                try {
                    VerifyLength();
                    var row=rows[id-1];
                    byte[] bytes=new byte[row.Length];stream.Position=row.Offset;
                    int read=0;
                    while(read<bytes.Length) {
                        int n=stream.Read(bytes,read,bytes.Length-read);
                        if(n<=0) throw new IOException("Incomplete evidence stream.");
                        read+=n;
                    }
                    byte[] actual;using(var sha=SHA256.Create())actual=sha.ComputeHash(bytes);
                    int difference=0;
                    for(int i=0;i<actual.Length;i++)difference|=actual[i]^row.PayloadHash[i];
                    if(difference!=0)throw new IOException("Evidence payload hash mismatch.");
                    return Utf8.GetString(bytes);
                } catch { faulted=true;throw; }
            }
        }
        public void Dispose() {
            lock(gate) {
                if(disposed)return;
                disposed=true;rows.Clear();counts.Clear();stream.Dispose();
            }
        }
    }
}
