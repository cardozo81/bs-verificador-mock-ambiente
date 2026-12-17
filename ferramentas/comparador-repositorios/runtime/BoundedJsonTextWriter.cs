// No JSON library reference. Host serializer writes through a bounded TextWriter.
using System;
using System.IO;
using System.Text;
using System.Globalization;
using System.Threading;
namespace CentralBC.Comparator {
    public sealed class BoundedJsonTextWriter : TextWriter {
        private readonly StringBuilder text=new StringBuilder();
        private readonly int maximum;
        private readonly CancellationToken token;
        public bool LimitExceeded {get;private set;}
        public BoundedJsonTextWriter(int maximum,CancellationToken token) : base(CultureInfo.InvariantCulture){
            if(maximum<0||maximum>16777216)throw new ArgumentOutOfRangeException("maximum");
            this.maximum=maximum;this.token=token;
        }
        public override Encoding Encoding {get{return System.Text.Encoding.UTF8;}}
        private void Reserve(int count){
            token.ThrowIfCancellationRequested();
            if(count>maximum-text.Length){LimitExceeded=true;throw new InvalidOperationException("Native JSON fragment character budget exceeded.");}
        }
        public override void Write(char value){Reserve(1);text.Append(value);}
        public override void Write(string value){if(value!=null){Reserve(value.Length);text.Append(value);}}
        public override void Write(char[] buffer,int index,int count){
            if(buffer==null||index<0||count<0||index>buffer.Length-count)throw new ArgumentException("Invalid character range.");
            Reserve(count);text.Append(buffer,index,count);
        }
        public override string ToString(){token.ThrowIfCancellationRequested();return text.ToString();}
    }
}
