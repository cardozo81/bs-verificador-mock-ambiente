// Native projection of the same secure DOM and known literal history vocabulary.
// No semantic inference, normalization, latest-record or mock filter.
using System;
using System.Collections.Specialized;
using System.Collections.Generic;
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
        private static readonly object[] EmptyAttributes=new object[0];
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
                var node=UniqueChild(entry,"Node",token);
                var parent=UniqueChild(node,"Parent",token);
                bool recognized=entry.HasAttribute("Prop")&&node!=null;
                if(!recognized)partial=true;
                records.Add(Map("index",i,"status",recognized?"RecognizedFields":"UnrecognizedShape",
                    "property",Attribute(entry,"Prop"),"user",Attribute(entry,"User"),"timestampLiteral",Attribute(entry,"Timestamp"),
                    "newValue",Attribute(entry,"NewStr"),"nodeName",Attribute(node,"Name"),"nodeType",Attribute(node,"Type"),
                    "parentName",Attribute(parent,"Name"),"attributes",Attributes(entry,token),"nodeAttributes",Attributes(node,token),
                    "parentAttributes",Attributes(parent,token)));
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
