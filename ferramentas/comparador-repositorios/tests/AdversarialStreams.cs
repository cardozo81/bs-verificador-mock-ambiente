// Engineering fixtures only. Never compiled into the product runtime.
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
namespace CentralBC.Comparator.Tests {
    public sealed class CancelOnIoStream : MemoryStream {
        private readonly CancellationTokenSource source;
        private readonly bool onRead,onWrite;
        public int Reads { get; private set; }
        public int Writes { get; private set; }
        public CancelOnIoStream(CancellationTokenSource source,bool onRead,bool onWrite) {
            this.source=source;this.onRead=onRead;this.onWrite=onWrite;
        }
        public override int Read(byte[] buffer,int offset,int count) {
            int n=base.Read(buffer,offset,count);
            Reads++;
            if(onRead&&n>0)source.Cancel();
            return n;
        }
        public override void Write(byte[] buffer,int offset,int count) {
            base.Write(buffer,offset,count);
            Writes++;
            if(onWrite&&count>0)source.Cancel();
        }
    }
    public static class ConcurrentEvidenceProbe {
        public static void ReadAll(CentralBC.Comparator.IndexedEvidenceStore store,string[] expected) {
            Parallel.For(0,128,i=>{
                int id=i%expected.Length+1;
                if(!String.Equals(store.Read(id),expected[id-1],StringComparison.Ordinal))
                    throw new IOException("Concurrent evidence read mismatch.");
            });
        }
    }
}
