// Native projection of the same secure DOM and known literal history vocabulary.
// No semantic inference, normalization, latest-record or mock filter.
using System;
using System.Collections.Specialized;
using System.Globalization;
using System.Threading;
using System.Xml;
namespace CentralBC.Comparator {
    public static class HistoryObservation {
        private static string Attribute(XmlElement e,string name) {
            return e!=null&&e.HasAttribute(name)?e.GetAttribute(name):null;
        }
        private static XmlElement UniqueChild(XmlElement e,string name,CancellationToken token) {
            XmlElement found=null;
            if(e==null)return null;
            for(XmlNode n=e.FirstChild;n!=null;n=n.NextSibling) {
                token.ThrowIfCancellationRequested();
                var child=n as XmlElement;
                if(child==null||!String.Equals(child.LocalName,name,StringComparison.Ordinal))continue;
                if(found!=null)return null;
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
        private static object[] Attributes(XmlElement e,CancellationToken token) {
            if(e==null)return new object[0];
            var result=new object[e.Attributes.Count];
            for(int i=0;i<result.Length;i++) {
                token.ThrowIfCancellationRequested();
                XmlAttribute a=e.Attributes[i];
                result[i]=Map("name",a.Name,"namespaceUri",a.NamespaceURI,"value",a.Value);
            }
            return result;
        }
        public static OrderedDictionary Observe(XmlDocument document,int maxRecords,CancellationToken token) {
            if(document==null||maxRecords<1||maxRecords>100000)throw new ArgumentException("Invalid history observation parameters.");
            token.ThrowIfCancellationRequested();
            // Exactly the old XPath vocabulary/order; do not flatten or infer unknown fields.
            XmlNodeList nodes=document.SelectNodes("//*[local-name()='Entry']");
            int count=nodes.Count;
            if(count==0)return Map("status","PartialKnownFields","records",new object[0],
                "diagnostic","Valid XML without recognized Entry records; no proprietary semantics inferred.");
            if(count>maxRecords)throw new InvalidOperationException(String.Format(CultureInfo.InvariantCulture,
                "MaxHistoryRecords: History record limit exceeded. Observed={0}; Limit={1}.",count,maxRecords));
            var records=new object[count];
            bool partial=false;
            int i=0;
            foreach(XmlElement entry in nodes) {
                token.ThrowIfCancellationRequested();
                var node=UniqueChild(entry,"Node",token);
                var parent=UniqueChild(node,"Parent",token);
                bool recognized=entry.HasAttribute("Prop")&&node!=null;
                if(!recognized)partial=true;
                records[i]=Map("index",i+1,"status",recognized?"RecognizedFields":"UnrecognizedShape",
                    "property",Attribute(entry,"Prop"),"user",Attribute(entry,"User"),"timestampLiteral",Attribute(entry,"Timestamp"),
                    "newValue",Attribute(entry,"NewStr"),"nodeName",Attribute(node,"Name"),"nodeType",Attribute(node,"Type"),
                    "parentName",Attribute(parent,"Name"),"attributes",Attributes(entry,token),"nodeAttributes",Attributes(node,token),
                    "parentAttributes",Attributes(parent,token));
                i++;
            }
            return Map("status",partial?"PartialKnownFields":"ObservedKnownFields","records",records,
                "diagnostic","Literal attributes only; complete proprietary semantics and variants not certified.");
        }
    }
}
