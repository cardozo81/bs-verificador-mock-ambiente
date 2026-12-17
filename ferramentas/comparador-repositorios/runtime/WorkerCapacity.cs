// Windows physical-memory observation for conservative bounded admission.
// A failed observation permits only one worker; this is not a RAM guarantee.
using System;
using System.Runtime.InteropServices;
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
        public static long AvailablePhysicalBytes() {
            try {
                var m=new MemoryStatus();m.Length=(uint)Marshal.SizeOf(typeof(MemoryStatus));
                if(!GlobalMemoryStatusEx(ref m))return -1;
                return m.AvailPhys>long.MaxValue?long.MaxValue:(long)m.AvailPhys;
            }catch(DllNotFoundException){return -1;}catch(EntryPointNotFoundException){return -1;}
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
                    return Math.Max(768*MiB,8L*complexBasis+512*MiB);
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
        public static bool CanAdmit(long pendingBytes,long nextBytes,long availableBytes) {
            if(pendingBytes<0||nextBytes<=0)throw new ArgumentOutOfRangeException();
            if(pendingBytes==0)return true; // at least one task, subject to existing engine limits
            return availableBytes>=1024L*1024*1024 && pendingBytes<=availableBytes-1024L*1024*1024 &&
                nextBytes<=availableBytes-1024L*1024*1024-pendingBytes;
        }
        public static int Recommend(int requested,int maxCaptureBytes) {
            if(requested<1||requested>8||maxCaptureBytes<1)throw new ArgumentOutOfRangeException();
            if(requested==1)return 1;
            long available=AvailablePhysicalBytes();
            // Reserve 1 GiB for process/OS/store, estimate at least 768 MiB per
            // concurrent task including decompression/DOM/diff object expansion.
            long perWorker=Math.Max(768L*1024*1024,8L*maxCaptureBytes+512L*1024*1024);
            long byRam=Math.Max(1,(available-1024L*1024*1024)/perWorker);
            return (int)Math.Min(Math.Min(requested,Math.Max(1,Environment.ProcessorCount-1)),byRam);
        }
    }
}
