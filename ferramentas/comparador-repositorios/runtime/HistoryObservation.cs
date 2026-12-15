// Native projection of the same secure DOM and known literal history vocabulary.
// No semantic inference, normalization, latest-record or mock filter.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Xml;
namespace CentralBC.Comparator {
    public sealed class HistoryLiteralAttribute {
        public string name {get;internal set;}
        public string namespaceUri {get;internal set;}
        public string value {get;internal set;}
    }
    public sealed class HistoryRecord {
        public int index {get;internal set;}
        public string status {get;internal set;}
        public string property {get;internal set;}
        public string user {get;internal set;}
        public string timestampLiteral {get;internal set;}
        public string newValue {get;internal set;}
        public string nodeName {get;internal set;}
        public string nodeType {get;internal set;}
        public string parentName {get;internal set;}
        public HistoryLiteralAttribute[] attributes {get;internal set;}
        public HistoryLiteralAttribute[] nodeAttributes {get;internal set;}
        public HistoryLiteralAttribute[] parentAttributes {get;internal set;}
    }
    public sealed class HistoryObservationResult {
        public string status {get;internal set;}
        public HistoryRecord[] records {get;internal set;}
        public string diagnostic {get;internal set;}
    }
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
        private static HistoryLiteralAttribute[] Attributes(XmlElement e,CancellationToken token) {
            if(e==null)return new HistoryLiteralAttribute[0];
            var result=new HistoryLiteralAttribute[e.Attributes.Count];
            for(int i=0;i<result.Length;i++) {
                token.ThrowIfCancellationRequested();
                XmlAttribute a=e.Attributes[i];
                result[i]=new HistoryLiteralAttribute{name=a.Name,namespaceUri=a.NamespaceURI,value=a.Value};
            }
            return result;
        }
        public static HistoryObservationResult Observe(XmlDocument document,int maxRecords,CancellationToken token) {
            if(document==null||maxRecords<1||maxRecords>100000)throw new ArgumentException("Invalid history observation parameters.");
            token.ThrowIfCancellationRequested();
            // Exactly the old XPath vocabulary/order; do not flatten or infer unknown fields.
            XmlNodeList nodes=document.SelectNodes("//*[local-name()='Entry']");
            int count=nodes.Count;
            if(count==0)throw new InvalidOperationException("No Entry records recognized by the existing history vocabulary.");
            if(count>maxRecords)throw new InvalidOperationException(String.Format(CultureInfo.InvariantCulture,
                "MaxHistoryRecords: History record limit exceeded. Observed={0}; Limit={1}.",count,maxRecords));
            var records=new HistoryRecord[count];
            bool partial=false;
            int i=0;
            foreach(XmlElement entry in nodes) {
                token.ThrowIfCancellationRequested();
                var node=UniqueChild(entry,"Node",token);
                var parent=UniqueChild(node,"Parent",token);
                bool recognized=entry.HasAttribute("Prop")&&node!=null;
                if(!recognized)partial=true;
                records[i]=new HistoryRecord{index=i+1,status=recognized?"RecognizedFields":"UnrecognizedShape",
                    property=Attribute(entry,"Prop"),user=Attribute(entry,"User"),timestampLiteral=Attribute(entry,"Timestamp"),
                    newValue=Attribute(entry,"NewStr"),nodeName=Attribute(node,"Name"),nodeType=Attribute(node,"Type"),
                    parentName=Attribute(parent,"Name"),attributes=Attributes(entry,token),nodeAttributes=Attributes(node,token),
                    parentAttributes=Attributes(parent,token)};
                i++;
            }
            return new HistoryObservationResult{status=partial?"PartialKnownFields":"ObservedKnownFields",records=records,
                diagnostic="Literal attributes only; complete proprietary semantics and variants not certified."};
        }
    }
}
