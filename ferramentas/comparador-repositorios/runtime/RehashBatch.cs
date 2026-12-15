// Bounded native revalidation; no PowerShell runspace or captured contents.
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
namespace CentralBC.Comparator {
    public sealed class RehashRequest {
        public InventoryResult Inventory {get;private set;}
        public InventoryEntry Metadata {get;private set;}
        public string Side {get;private set;}
        public string ExpectedSha256 {get;private set;}
        public RehashRequest(InventoryResult inventory,InventoryEntry metadata,string side,string sha256) {
            if(inventory==null||metadata==null||metadata.Kind!="File"||
               (side!="A"&&side!="B")||String.IsNullOrEmpty(sha256)||
               String.IsNullOrEmpty(metadata.RelativePath)||Path.IsPathRooted(metadata.RelativePath))
                throw new ArgumentException("Observed file identity required.");
            Inventory=inventory;Metadata=metadata;Side=side;ExpectedSha256=sha256;
        }
    }
    public sealed class RehashChange {
        public string side {get;internal set;}
        public string path {get;internal set;}
        public string status {get;internal set;}
        public string diagnostic {get;internal set;}
        public string expectedSha256 {get;internal set;}
        public string observedSha256 {get;internal set;}
    }
    public static class RehashBatch {
        public static RehashChange[] Check(RehashRequest[] requests,int workers,CancellationToken token) {
            if(requests==null||requests.Length>128||workers<1||workers>8)throw new ArgumentException("Invalid rehash batch.");
            var results=new RehashChange[requests.Length];
            Action<int> check=delegate(int i) {
                if(token.IsCancellationRequested)return;
                var item=requests[i];
                var fresh=ReadOnlyFiles.Read(Path.Combine(item.Inventory.Root,item.Metadata.RelativePath),0,false,
                    item.Inventory.Root,item.Inventory.RootIdentity,token);
                if(fresh.Status!="Observed"||!String.Equals(fresh.Sha256,item.ExpectedSha256,StringComparison.Ordinal)||
                   !ConsistencyComparison.SameMetadata(item.Metadata,fresh.ObservedMetadata)) {
                    results[i]=new RehashChange{side=item.Side,path=item.Metadata.RelativePath,status=fresh.Status,
                        diagnostic=fresh.Diagnostic,expectedSha256=item.ExpectedSha256,observedSha256=fresh.Sha256};
                }
            };
            if(workers==1) {for(int i=0;i<requests.Length;i++)check(i);}
            else Parallel.For(0,requests.Length,new ParallelOptions{MaxDegreeOfParallelism=workers},check);
            return results;
        }
    }
}
