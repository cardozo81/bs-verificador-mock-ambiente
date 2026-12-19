// Native projection of the same secure DOM and known literal history vocabulary.
// No semantic inference, normalization, latest-record or mock filter.
using System;
using System.Collections.Specialized;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Xml;
using System.IO;
namespace CentralBC.Comparator {
    public static class HistoryObservation {
        private static string Attribute(XmlElement e,string name) {
            return e!=null&&e.HasAttribute(name)?e.GetAttribute(name):null;
        }
        private static XmlElement UniqueChild(XmlElement e,string name,CancellationToken token,out bool ambiguous) {
            ambiguous=false;
            XmlElement found=null;
            if(e==null)return null;
            for(XmlNode n=e.FirstChild;n!=null;n=n.NextSibling) {
                token.ThrowIfCancellationRequested();
                var child=n as XmlElement;
                if(child==null||!String.Equals(child.LocalName,name,StringComparison.Ordinal))continue;
                if(found!=null){ambiguous=true;return null;}
                found=child;
            }
            return found;
        }
        // Explicit wire maps avoid CLR reflection/adapters when converting to JSON
        // in both Windows PowerShell 5.1 and PowerShell 7. Keep scalar nulls,
        // empty strings and zero-length arrays distinct.
        private static OrderedDictionary Map(params object[] pairs) {
            var result=new OrderedDictionary(pairs.Length/2,StringComparer.Ordinal);
            for(int i=0;i<pairs.Length;i+=2)result.Add((string)pairs[i],pairs[i+1]);
            return result;
        }
        private static readonly object[] EmptyAttributes=new object[0];
        // The hot per-entry projection does not allocate a 26-element params
        // array. Keep the existing wire key sequence and scalar types.
        private static OrderedDictionary Record(int index,string status,string property,string user,string timestamp,string newValue,
            string nodeName,string nodeType,string parentName,object[] attributes,object[] nodeAttributes,object[] parentAttributes){
            var fields=new OrderedDictionary(12,StringComparer.Ordinal);
            fields.Add("index",index);fields.Add("status",status);fields.Add("property",property);fields.Add("user",user);
            fields.Add("timestampLiteral",timestamp);fields.Add("newValue",newValue);fields.Add("nodeName",nodeName);
            fields.Add("nodeType",nodeType);fields.Add("parentName",parentName);fields.Add("attributes",attributes);
            fields.Add("nodeAttributes",nodeAttributes);fields.Add("parentAttributes",parentAttributes);
            return fields;
        }
        private static object[] Attributes(XmlElement e,CancellationToken token) {
            if(e==null||e.Attributes.Count==0)return EmptyAttributes;
            var result=new object[e.Attributes.Count];
            for(int i=0;i<result.Length;i++) {
                token.ThrowIfCancellationRequested();
                XmlAttribute a=e.Attributes[i];
                var fields=new OrderedDictionary(3,StringComparer.Ordinal);
                fields.Add("name",a.Name);fields.Add("namespaceUri",a.NamespaceURI);fields.Add("value",a.Value);
                result[i]=fields;
            }
            return result;
        }
        // Retain only relevant open elements, not a DOM or subtree copies.
        private sealed class Frame {
            public int Depth,Index,NodeCount,ParentCount;
            public string Role,Prop,User,Timestamp,NewStr,Name,Type;
            public object[] Attributes;
            public Frame Node,Parent;
        }
        private static Frame ReadFrame(XmlReader reader,string role,CancellationToken token) {
            var f=new Frame{Depth=reader.Depth,Role=role,Prop=reader.GetAttribute("Prop"),
                User=reader.GetAttribute("User"),Timestamp=reader.GetAttribute("Timestamp"),NewStr=reader.GetAttribute("NewStr"),
                Name=reader.GetAttribute("Name"),Type=reader.GetAttribute("Type"),Attributes=EmptyAttributes};
            if(reader.AttributeCount>0) {
                f.Attributes=new object[reader.AttributeCount];
                for(int i=0;i<f.Attributes.Length;i++){
                    token.ThrowIfCancellationRequested();reader.MoveToAttribute(i);
                    var fields=new OrderedDictionary(3,StringComparer.Ordinal);
                    fields.Add("name",reader.Name);fields.Add("namespaceUri",reader.NamespaceURI);fields.Add("value",reader.Value);
                    f.Attributes[i]=fields;
                }
                reader.MoveToElement();
            }
            return f;
        }
        private static void Finish(Frame f,List<object> records,ref bool partial) {
            if(f.Role!="Entry")return;
            Frame node=f.NodeCount==1?f.Node:null;
            Frame parent=node!=null&&node.ParentCount==1?node.Parent:null;
            bool recognized=f.Prop!=null&&node!=null&&node.ParentCount<=1;
            if(!recognized)partial=true;
            records[f.Index-1]=Record(f.Index,recognized?"RecognizedFields":"UnrecognizedShape",
                f.Prop,f.User,f.Timestamp,f.NewStr,node==null?null:node.Name,node==null?null:node.Type,parent==null?null:parent.Name,
                f.Attributes,node==null?EmptyAttributes:node.Attributes,parent==null?EmptyAttributes:parent.Attributes);
        }
        public static OrderedDictionary ObserveCaptured(byte[] bytes,int maxRecords,long maxCharacters,CancellationToken token) {
            if(bytes==null||maxRecords<1||maxRecords>100000||maxCharacters<1)throw new ArgumentException("Invalid history observation parameters.");
            token.ThrowIfCancellationRequested();
            var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=maxCharacters};
            var records=new List<object>(Math.Min(maxRecords,1024));
            var open=new Stack<Frame>();
            int count=0;bool partial=false;
            using(var input=new MemoryStream(bytes,false))
            using(var reader=XmlReader.Create(input,settings)){
                while(reader.Read()){
                    token.ThrowIfCancellationRequested();
                    if(reader.NodeType==XmlNodeType.Element){
                        Frame f=null;Frame owner=open.Count>0&&open.Peek().Depth==reader.Depth-1?open.Peek():null;
                        if(owner!=null&&owner.Role=="Entry"&&reader.LocalName=="Node"){
                            owner.NodeCount++;
                            if(owner.NodeCount==1){f=ReadFrame(reader,"Node",token);owner.Node=f;}
                            else owner.Node=null;
                        }else if(owner!=null&&owner.Role=="Node"&&reader.LocalName=="Parent"){
                            owner.ParentCount++;
                            if(owner.ParentCount==1){f=ReadFrame(reader,"Parent",token);owner.Parent=f;}
                            else owner.Parent=null;
                        }
                        if(reader.LocalName=="Entry"){
                            count++;
                            if(count<=maxRecords){f=ReadFrame(reader,"Entry",token);f.Index=count;records.Add(null);}
                        }
                        if(f!=null){
                            if(reader.IsEmptyElement)Finish(f,records,ref partial);
                            else open.Push(f);
                        }
                    }else if(reader.NodeType==XmlNodeType.EndElement&&open.Count>0&&open.Peek().Depth==reader.Depth){
                        Finish(open.Pop(),records,ref partial);
                    }
                }
            }
            token.ThrowIfCancellationRequested();
            if(count>maxRecords)throw new InvalidOperationException(String.Format(CultureInfo.InvariantCulture,
                "MaxHistoryRecords: History record limit exceeded. Observed={0}; Limit={1}.",count,maxRecords));
            if(count==0)return Map("status","PartialKnownFields","records",EmptyAttributes,
                "diagnostic","Valid XML without recognized Entry records; no proprietary semantics inferred.");
            return Map("status",partial?"PartialKnownFields":"ObservedKnownFields","records",records.ToArray(),
                "diagnostic","Literal attributes only; complete proprietary semantics and variants not certified.");
        }
        public static OrderedDictionary Observe(XmlDocument document,int maxRecords,CancellationToken token) {
            if(document==null||maxRecords<1||maxRecords>100000)throw new ArgumentException("Invalid history observation parameters.");
            token.ThrowIfCancellationRequested();
            // Native depth-first document order, equivalent to the old local-name XPath.
            // Do not materialize an unbounded XPath result or recurse through deep XML.
            var records=new List<object>(Math.Min(maxRecords,1024));
            bool partial=false;
            int i=0;
            for(XmlNode current=document.FirstChild;current!=null;) {
                token.ThrowIfCancellationRequested();
                var entry=current as XmlElement;
                // Traverse element descendants only, matching XPath's element axis.
                XmlNode next=current is XmlElement?current.FirstChild:null;
                if(next==null) {
                    XmlNode cursor=current;
                    while(cursor!=null && cursor!=document && cursor.NextSibling==null)cursor=cursor.ParentNode;
                    next=cursor==null||cursor==document?null:cursor.NextSibling;
                }
                current=next;
                if(entry==null||!String.Equals(entry.LocalName,"Entry",StringComparison.Ordinal))continue;
                i++;
                if(i>maxRecords)continue; // Count exactly; never allocate records beyond the limit.
                bool nodeAmbiguous,parentAmbiguous;
                var node=UniqueChild(entry,"Node",token,out nodeAmbiguous);
                var parent=UniqueChild(node,"Parent",token,out parentAmbiguous);
                bool recognized=entry.HasAttribute("Prop")&&node!=null&&!nodeAmbiguous&&!parentAmbiguous;
                if(!recognized)partial=true;
                records.Add(Record(i,recognized?"RecognizedFields":"UnrecognizedShape",
                    Attribute(entry,"Prop"),Attribute(entry,"User"),Attribute(entry,"Timestamp"),Attribute(entry,"NewStr"),
                    Attribute(node,"Name"),Attribute(node,"Type"),Attribute(parent,"Name"),Attributes(entry,token),Attributes(node,token),
                    Attributes(parent,token)));
            }
            if(i==0)return Map("status","PartialKnownFields","records",new object[0],
                "diagnostic","Valid XML without recognized Entry records; no proprietary semantics inferred.");
            if(i>maxRecords)throw new InvalidOperationException(String.Format(CultureInfo.InvariantCulture,
                "MaxHistoryRecords: History record limit exceeded. Observed={0}; Limit={1}.",i,maxRecords));
            return Map("status",partial?"PartialKnownFields":"ObservedKnownFields","records",records.ToArray(),
                "diagnostic","Literal attributes only; complete proprietary semantics and variants not certified.");
        }
    }
}
