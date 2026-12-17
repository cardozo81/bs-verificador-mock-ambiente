// Windows physical-memory observation for conservative bounded admission.
// A failed observation permits only one worker; this is not a RAM guarantee.
using System;
using System.Runtime.InteropServices;
using System.Diagnostics;
using System.Threading;
namespace CentralBC.Comparator {
    // Scope is one observation. Count executing plan-item bodies, not queued tasks.
    public sealed class WorkerActivity {
        private int active,peak;
        public int Active {get{return Volatile.Read(ref active);}}
        public int Peak {get{return Volatile.Read(ref peak);}}
        public void Enter(){
            int n=Interlocked.Increment(ref active);
            int old;
            do{old=Peak;if(n<=old)return;}while(Interlocked.CompareExchange(ref peak,n,old)!=old);
        }
        public void Exit(){Interlocked.Decrement(ref active);}
    }
    // Learned ETA by category and captured/source size bucket. Only estimates;
    // an unobserved or singly observed remaining bucket has low confidence.
    // This state never participates in evidence or memory admission.
    public sealed class PairProgressEstimate {
        private readonly int[] groups;
        private readonly int[] remaining=new int[48],samples=new int[48];
        private readonly double[] elapsed=new double[48];
        private double totalWork;
        private int completed;
        public PairProgressEstimate(PairItem[] plan) {
            groups=new int[plan.Length];
            for(int i=0;i<plan.Length;i++){groups[i]=Group(plan[i]);remaining[groups[i]]++;}
        }
        private static int Group(PairItem item) {
            int kind=0;long bytes=0;
            foreach(var side in new[]{item.A,item.B})foreach(var e in side){
                if(e.Kind!="File")continue;
                bytes+=Math.Max(0,e.Size.GetValueOrDefault());
                string p=e.RelativePath;
                int k=ContentPolicy.IsZipCandidate(p)||p.EndsWith(".xls",StringComparison.OrdinalIgnoreCase)||p.EndsWith(".xlsx",StringComparison.OrdinalIgnoreCase)?5:
                    ContentPolicy.IsXmlCandidate(p)?4:ContentPolicy.IsTextCandidate(p)||ContentPolicy.IsExtensionlessCandidate(p)?3:2;
                // Exclusive ZIP/Office/text previews have different cost from
                // paired analyses and from simple binary presence observations.
                if(item.Condition=="OnlyA"||item.Condition=="OnlyB")k+=6;
                else if(item.Condition!="PairedFile")k=1;
                kind=Math.Max(kind,k);
            }
            int size=bytes<=65536?0:bytes<=1048576?1:bytes<=16777216?2:3;
            return kind*4+size;
        }
        public void Record(int ordinal,double itemMs) {
            if(ordinal!=completed||ordinal>=groups.Length||Double.IsNaN(itemMs)||Double.IsInfinity(itemMs)||itemMs<0)
                throw new ArgumentException("Invalid ordinal progress sample.");
            int g=groups[ordinal];remaining[g]--;samples[g]++;
            double ms=Math.Max(0.01,itemMs);
            elapsed[g]+=ms;totalWork+=ms;completed++;
        }
        public int UntrainedRemaining {
            get {int n=0;for(int g=0;g<remaining.Length;g++)if(samples[g]<2)n+=remaining[g];return n;}
        }
        public double EstimateRemainingMs(double wallMs,int workerLimit) {
            if(completed==groups.Length)return 0;
            if(completed<20||wallMs<10000||workerLimit<1||UntrainedRemaining>0)return -1;
            double work=0;
            for(int g=0;g<remaining.Length;g++)if(remaining[g]>0)work+=remaining[g]*elapsed[g]/samples[g];
            // Observed service work per wall time accounts for parallelism and
            // consumer overhead; clamp to the worker limit, not CPU theory.
            double throughput=Math.Min(workerLimit,Math.Max(0.001,totalWork/wallMs));
            return work/throughput;
        }
    }
    // These are process-wide point samples, not per-worker allocations.
    public sealed class ComparisonMemorySample {
        public long availablePhysicalBytes {get;internal set;}
        public long availableCommitBytes {get;internal set;}
        public long privateBytes {get;internal set;}
        public long workingSetBytes {get;internal set;}
        public long managedBytes {get;internal set;}
    }
    public static class WorkerCapacity {
        [StructLayout(LayoutKind.Sequential)]
        private struct MemoryStatus {
            public uint Length, MemoryLoad;
            public ulong TotalPhys, AvailPhys, TotalPageFile, AvailPageFile,
                         TotalVirtual, AvailVirtual, AvailExtendedVirtual;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
        private static bool TryMemoryStatus(out MemoryStatus m){
            m=new MemoryStatus();m.Length=(uint)Marshal.SizeOf(typeof(MemoryStatus));
            try{return GlobalMemoryStatusEx(ref m);}
            catch(DllNotFoundException){return false;}catch(EntryPointNotFoundException){return false;}
        }
        private static long Bounded(ulong bytes){return bytes>long.MaxValue?long.MaxValue:(long)bytes;}
        public static long AvailablePhysicalBytes(){
            MemoryStatus m;return TryMemoryStatus(out m)?Bounded(m.AvailPhys):-1;
        }
        // Windows reports available commit separately from free physical RAM.
        // Use the smaller headroom for admitting additional concurrent work.
        public static long AdmissionAvailableBytes(){
            MemoryStatus m;
            return TryMemoryStatus(out m)?Math.Min(Bounded(m.AvailPhys),Bounded(m.AvailPageFile)):-1;
        }
        public static ComparisonMemorySample SampleMemory(){
            var sample=new ComparisonMemorySample{availablePhysicalBytes=-1,availableCommitBytes=-1,privateBytes=-1,workingSetBytes=-1,managedBytes=-1};
            MemoryStatus m;
            if(TryMemoryStatus(out m)){sample.availablePhysicalBytes=Bounded(m.AvailPhys);sample.availableCommitBytes=Bounded(m.AvailPageFile);}
            try{
                using(var process=Process.GetCurrentProcess()){
                    sample.privateBytes=process.PrivateMemorySize64;
                    sample.workingSetBytes=process.WorkingSet64;
                }
                sample.managedBytes=GC.GetTotalMemory(false);
            }catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}catch(NotSupportedException){}
            return sample;
        }
        public static long EstimatePairBytes(PairItem item,int maxCaptureBytes,int maxLines,long maxCells,int complexBasis) {
            // Compressed size cannot safely predict ZIP/Office expansion.
            const long MiB=1024L*1024;
            long[] sizes=new long[2]; bool text=false,xml=false;
            var sides=new[]{item.A,item.B};
            for(int i=0;i<2;i++) foreach(var e in sides[i]) {
                if(e.Kind!="File")continue;
                string path=e.RelativePath;
                // A bounded exclusive ZIP preview can still allocate a DOM and inventories.
                if((item.Condition=="OnlyA"||item.Condition=="OnlyB")&&(ContentPolicy.IsZipCandidate(path)||path.EndsWith(".xls",StringComparison.OrdinalIgnoreCase)||path.EndsWith(".xlsx",StringComparison.OrdinalIgnoreCase))&&e.Size.GetValueOrDefault()<=Math.Min(maxCaptureBytes,8388608))
                    return 1536*MiB;
                if(item.Condition=="PairedFile" && (ContentPolicy.IsZipCandidate(path)||
                   path.EndsWith(".xls",StringComparison.OrdinalIgnoreCase)||path.EndsWith(".xlsx",StringComparison.OrdinalIgnoreCase)))
                    {
                        // If an inventoried side exceeds capture, deep paired analysis cannot
                        // establish complete captures. Reserve both possible buffers anyway;
                        // a changed source fails consistency, not a second unbounded capture.
                        bool overLimit=false;
                        foreach(var side in sides)foreach(var candidate in side)
                            if(candidate.Kind=="File"&&candidate.Size.HasValue&&candidate.Size.Value>maxCaptureBytes)overLimit=true;
                        if(overLimit)return Math.Max(768*MiB,512*MiB+2L*maxCaptureBytes);
                        return Math.Max(768*MiB,8L*complexBasis+512*MiB);
                    }
                if(item.Condition=="PairedFile"&&ContentPolicy.IsXmlCandidate(path))xml=true;
                if(ContentPolicy.IsTextCandidate(path)||ContentPolicy.IsExtensionlessCandidate(path)) {
                    text=true;
                    long cap=item.Condition=="PairedFile"?maxCaptureBytes:Math.Min(maxCaptureBytes,8388608);
                    long size=e.Size.GetValueOrDefault();
                    if(size>=0 && size<=cap)sizes[i]=Math.Max(sizes[i],size);
                }
            }
            if(!text||item.Condition=="TypeConflict")return 768*MiB;
            long lineCap=item.Condition=="PairedFile"?maxLines:Math.Min(maxLines,50000);
            long a=Math.Min(sizes[0],lineCap),b=Math.Min(sizes[1],lineCap);
            long work=item.Condition=="PairedFile"?Math.Min(maxCells,(a+1)*(b+1)):0;
            // Conservative allowances for decoded bytes, line/JSON objects and
            // work/trace; estimates are not a measured peak or hard RAM guarantee.
            long estimate=Math.Max(768*MiB,512*MiB+16*(sizes[0]+sizes[1])+512*(a+b)+32*work);
            if(xml) {
                // Standalone XML cannot expand arbitrary entities. Unlike ZIP
                // the captured byte count informs an additional conservative
                // DOM/attribute/difference allowance, with the former complex
                // reservation retained as the upper bound of this adjustment.
                long previous=Math.Max(768*MiB,8L*complexBasis+512*MiB);
                estimate=Math.Min(previous,estimate+128*(sizes[0]+sizes[1]));
            }
            return estimate;
        }
        // A single bounded capture can be prepared before admitting a deep
        // package task. Never infer expansion from compressed file size.
        public static long PackagePreparationBytes(PairItem item,int maxCaptureBytes){
            const long MiB=1024L*1024;
            if(item==null||item.Condition!="PairedFile"||item.A.Length!=1||item.B.Length!=1)return 0;
            string path=item.A[0].RelativePath;
            if(!ContentPolicy.IsZipCandidate(path)&&!path.EndsWith(".xlsx",StringComparison.OrdinalIgnoreCase))return 0;
            long a=item.A[0].Size.GetValueOrDefault(-1),b=item.B[0].Size.GetValueOrDefault(-1);
            // The caller admits the complete capture reserve before reading.
            long limit=Math.Min(maxCaptureBytes,64*MiB);
            if(a<0||b<0||a>limit||b>limit)return 0;
            return 768*MiB+2*(a+b);
        }
        // Called only on the exact stable captures subsequently consumed by
        // the worker. The classic directory validation supplies bounded
        // declared expansion, not proof of member content/integrity.
        public static long ProfileCapturedPackage(CapturedPair captured,long previous,int maxEntries,int maxEntryBytes,long maxTotalBytes,long maxCells,CancellationToken token){
            const long MiB=1024L*1024;
            token.ThrowIfCancellationRequested();
            if(captured==null||captured.Evidence==null||captured.Left==null||captured.Right==null||
               captured.Evidence.BinaryStatus=="Inconclusive"||captured.Left.Bytes==null||captured.Right.Bytes==null)return previous;
            long source=captured.Left.Bytes.LongLength+captured.Right.Bytes.LongLength;
            if(captured.Evidence.BinaryStatus=="Equal")return Math.Min(previous,768*MiB+2*source);
            if(captured.Evidence.BinaryStatus!="Different")return previous;
            try{
                long expanded=0,entries=0;
                foreach(var bytes in new[]{captured.Left.Bytes,captured.Right.Bytes}){
                    var records=ZipIntegrity.Inspect(bytes,maxEntries,maxEntryBytes,maxTotalBytes,token);
                    entries+=records.Length;
                    foreach(var r in records){
                        token.ThrowIfCancellationRequested();
                        // A nested archive/Office member can have independent
                        // expansion; retain the full original reservation.
                        if(ContentPolicy.IsZipCandidate(r.Name)||r.Name.EndsWith(".xlsx",StringComparison.OrdinalIgnoreCase)||
                           r.Name.EndsWith(".xls",StringComparison.OrdinalIgnoreCase))return previous;
                        expanded+=r.Length;
                    }
                }
                // Explicit allowances for source buffers, decoded/structural
                // objects, positional paths, JSON and worst configured diff
                // trace. Still an admission estimate, never a hard RAM bound.
                long estimate=512*MiB+4*source+512*expanded+4096*entries+32*maxCells;
                return Math.Min(previous,Math.Max(768*MiB,estimate));
            }catch(System.IO.InvalidDataException){return previous;}
             catch(ArgumentException){return previous;}
             catch(OverflowException){return previous;}
        }
        // A completed spool retains its index and envelope, not the analysis graph.
        // Keep the existing light-task floor and live RAM admission.
        public static long CompletedSpoolReservation(long original,EvidenceJsonSpool spool){
            if(original<=0)throw new ArgumentOutOfRangeException("original");
            if(spool==null)return original;
            return Math.Min(original,768L*1024*1024+spool.EstimateIndexRetentionBytes());
        }
        public static bool CanAdmit(long pendingBytes,long nextBytes,long availableBytes) {
            if(pendingBytes<0||nextBytes<=0)throw new ArgumentOutOfRangeException();
            if(pendingBytes==0)return true; // at least one task, subject to existing engine limits
            return availableBytes>=1024L*1024*1024 && pendingBytes<=availableBytes-1024L*1024*1024 &&
                nextBytes<=availableBytes-1024L*1024*1024-pendingBytes;
        }
        public static int Recommend(int requested,int maxCaptureBytes) {
            if(requested<1||requested>8||maxCaptureBytes<1)throw new ArgumentOutOfRangeException();
            if(requested==1)return 1;
            long available=AdmissionAvailableBytes();
            // Reserve 1 GiB for process/OS/store, estimate at least 768 MiB per
            // concurrent task including decompression/DOM/diff object expansion.
            long perWorker=Math.Max(768L*1024*1024,8L*maxCaptureBytes+512L*1024*1024);
            long byRam=Math.Max(1,(available-1024L*1024*1024)/perWorker);
            return (int)Math.Min(Math.Min(requested,Math.Max(1,Environment.ProcessorCount-1)),byRam);
        }
    }
}
