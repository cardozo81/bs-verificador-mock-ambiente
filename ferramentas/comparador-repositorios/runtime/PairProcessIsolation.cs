// Optional pinned-runtime child transport. No source tree writes or compilation.
using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace CentralBC.Comparator {
    public sealed class IsolatedPairContext {
        public InventoryResult A {get;internal set;}
        public InventoryResult B {get;internal set;}
        public PairItem Item {get;internal set;}
    }
    public static class PairProcessIsolation {
        // Bind the child to the original ordinal metadata, not just a basename.
        public static string Fingerprint(InventoryEntry entry){
            if(entry==null||entry.Kind!="File"||!entry.Size.HasValue||String.IsNullOrEmpty(entry.PhysicalIdentity))
                throw new ArgumentException("Exact inventoried file required.");
            using(var stream=new MemoryStream())
            using(var w=new BinaryWriter(stream,new UTF8Encoding(false,true),true))
            using(var sha=SHA256.Create()){
                w.Write(entry.RelativePath);w.Write(entry.Kind);w.Write(entry.Size.Value);
                w.Write(entry.LastWriteUtc.Ticks);w.Write(entry.CreationUtc.Ticks);
                w.Write((int)entry.Attributes);w.Write(entry.PhysicalIdentity);w.Write(entry.LinkCount);
                w.Flush();return BitConverter.ToString(sha.ComputeHash(stream.ToArray())).Replace("-","").ToLowerInvariant();
            }
        }
        private static InventoryResult OpenSide(string root,string identity,string relative,string expected){
            root=ReadOnlyFiles.LocalPath(root);
            if(String.IsNullOrEmpty(identity)||String.IsNullOrEmpty(relative)||Path.IsPathRooted(relative)||
               Array.Exists(relative.Split('\\'),delegate(string s){return s.Length==0||s=="."||s=="..";})||
               relative.IndexOf('/')>=0)throw new ArgumentException("Exact isolated source identity required.");
            string path=ReadOnlyFiles.LocalPath(Path.Combine(root,relative));
            using(var lease=WindowsPathLease.Open(path,false,true)){
                lease.RequireAncestor(root,identity);
                var entry=lease.Metadata(relative,false);
                if(!String.Equals(Fingerprint(entry),expected,StringComparison.Ordinal))
                    throw new IOException("Isolated source metadata differs from initial inventory.");
                return new InventoryResult{Root=root,RootIdentity=identity,Status="Observed",Entries=new[]{entry},Diagnostics=new InventoryDiagnostic[0]};
            }
        }
        public static IsolatedPairContext OpenPair(string rootA,string identityA,string rootB,string identityB,string relative,string fingerprintA,string fingerprintB){
            if(!ContentPolicy.IsZipCandidate(relative))throw new ArgumentException("ZIP pair required.");
            var a=OpenSide(rootA,identityA,relative,fingerprintA);
            var b=OpenSide(rootB,identityB,relative,fingerprintB);
            var plan=Pairing.Plan(a,b);
            if(plan.Length!=1||plan[0].Condition!="PairedFile")throw new IOException("Isolated pair identity mismatch.");
            return new IsolatedPairContext{A=a,B=b,Item=plan[0]};
        }
        // A kill-on-close job prevents an orphan child retaining source leases
        // when the coordinator is terminated. Fail closed if assignment fails.
        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimit {
            public long PerProcessUserTimeLimit,PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize,MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass,SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct IoCounters {public ulong ReadOperationCount,WriteOperationCount,OtherOperationCount,ReadTransferCount,WriteTransferCount,OtherTransferCount;}
        [StructLayout(LayoutKind.Sequential)]
        private struct ExtendedLimit {
            public BasicLimit BasicLimitInformation;
            public IoCounters IoInfo;
            public UIntPtr ProcessMemoryLimit,JobMemoryLimit,PeakProcessMemoryUsed,PeakJobMemoryUsed;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        private static extern SafeFileHandle CreateJobObject(IntPtr attributes,string name);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetInformationJobObject(SafeFileHandle job,int infoClass,ref ExtendedLimit info,uint length);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool AssignProcessToJobObject(SafeFileHandle job,IntPtr process);
        private static SafeFileHandle MakeJob(){
            var job=CreateJobObject(IntPtr.Zero,null);
            if(job==null||job.IsInvalid){if(job!=null)job.Dispose();throw new IOException("Isolated job creation failed.");}
            var limits=new ExtendedLimit();limits.BasicLimitInformation.LimitFlags=0x2000; // KILL_ON_JOB_CLOSE
            if(!SetInformationJobObject(job,9,ref limits,(uint)Marshal.SizeOf(typeof(ExtendedLimit)))){
                job.Dispose();throw new IOException("Isolated job policy failed.");
            }
            return job;
        }
        private static void DrainErrors(Stream stream){
            var buffer=new byte[4096];long count=0;int n;
            while((n=stream.Read(buffer,0,buffer.Length))>0){
                count+=n;if(count>65536)throw new IOException("Isolated child diagnostic output limit exceeded.");
            }
        }
        private static void Stop(Process process,bool started){
            if(!started)return;
            try{if(!process.HasExited)process.Kill();}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
            try{process.WaitForExit(5000);}catch(InvalidOperationException){}
        }
        public static EvidenceJsonSpool.ReceivedTransport Run(string executable,string encodedCommand,Stream target,int timeoutSeconds,CancellationToken token){
            if(timeoutSeconds<1||timeoutSeconds>86400)throw new ArgumentOutOfRangeException("timeoutSeconds");
            if(String.IsNullOrEmpty(executable)||String.IsNullOrEmpty(encodedCommand)||encodedCommand.Length>28000)
                throw new ArgumentException("Invalid isolated command.");
            bool started=false,transferred=false;Task<EvidenceJsonSpool.ReceivedTransport> read=null;Task errors=null;
            EvidenceJsonSpool.ReceivedTransport result=null;
            SafeFileHandle job=null;
            using(var process=new Process()){
                try{
                    token.ThrowIfCancellationRequested();job=MakeJob();
                    process.StartInfo=new ProcessStartInfo(executable,"-NoProfile -NonInteractive -EncodedCommand "+encodedCommand){
                        UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true
                    };
                    if(!process.Start())throw new IOException("Isolated child start failed.");
                    started=true;
                    if(!AssignProcessToJobObject(job,process.Handle))throw new IOException("Isolated child job assignment failed.");
                    Stream stdout=process.StandardOutput.BaseStream,stderr=process.StandardError.BaseStream,owned=target;
                    read=Task.Factory.StartNew(delegate{return EvidenceJsonSpool.ReadTransport(stdout,owned,EvidenceJsonSpool.MaxLogicalRecordBytes,token);},
                        CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
                    target=null;
                    errors=Task.Factory.StartNew(delegate{DrainErrors(stderr);},CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
                    var clock=Stopwatch.StartNew();
                    while(!process.HasExited||!read.IsCompleted||!errors.IsCompleted){
                        token.ThrowIfCancellationRequested();
                        if(clock.Elapsed.TotalSeconds>=timeoutSeconds)throw new TimeoutException("Isolated ZIP child timed out.");
                        if(errors.IsFaulted)throw new IOException("Isolated child diagnostic transport failed.");
                        // A malformed header may stop the reader while the
                        // child is still writing. Do not wait indefinitely.
                        if(read.IsFaulted&&!process.HasExited&&!process.WaitForExit(250))
                            throw new IOException("Isolated child evidence transport failed.",read.Exception);
                        Thread.Sleep(25);
                    }
                    token.ThrowIfCancellationRequested();
                    if(process.ExitCode==91)throw new OutOfMemoryException("Isolated ZIP child reported managed memory exhaustion.");
                    if(process.ExitCode!=0)throw new IOException("Isolated ZIP child failed; exit="+process.ExitCode+".");
                    errors.GetAwaiter().GetResult();result=read.GetAwaiter().GetResult();
                    transferred=true;return result;
                }finally{
                    if(job!=null)job.Dispose();
                    Stop(process,started);
                    if(!transferred){
                        if(result!=null)result.Dispose();
                        if(read!=null){
                            try{if(read.Wait(5000)&&read.Status==TaskStatus.RanToCompletion)read.Result.Dispose();}catch(AggregateException){}
                            // A still-blocked read owns the target; dispose it
                            // once that task returns, without exposing evidence.
                            if(!read.IsCompleted)read.ContinueWith(delegate(Task<EvidenceJsonSpool.ReceivedTransport> t){if(t.Status==TaskStatus.RanToCompletion)t.Result.Dispose();else if(t.IsFaulted){GC.KeepAlive(t.Exception);}},TaskScheduler.Default);
                        }
                    }
                    if(target!=null)target.Dispose();
                }
            }
        }
    }
}
