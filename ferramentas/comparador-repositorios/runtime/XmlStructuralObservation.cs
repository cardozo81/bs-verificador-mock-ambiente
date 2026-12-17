// Native structural observation of the DOM already obtained by the secure reader.
// No XML parsing, I/O, business-type filters or inferred semantic alignment.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Xml;
namespace CentralBC.Comparator {
    public sealed class XmlObservedNode {
        public string nodeType {get;internal set;}
        public string name {get;internal set;}
        public string namespaceUri {get;internal set;}
        public string value {get;internal set;}
    }
    public sealed class XmlObservedDifference {
        public string position {get;internal set;}
        public string condition {get;internal set;}
        public XmlObservedNode A {get;internal set;}
        public XmlObservedNode B {get;internal set;}
    }
    public sealed class XmlInventoryRecord {
        public string position {get;internal set;}
        public XmlObservedNode node {get;internal set;}
    }
    // Conservative retained-evidence accounting, separate from parser
    // cardinality/character limits. Not a measurement of process heap.
    internal sealed class XmlRetainedBudget {
        private readonly long limit;
        public long Used {get;private set;}
        public XmlRetainedBudget(long limit){if(limit<1||limit>536870912L)throw new ArgumentOutOfRangeException("limit");this.limit=limit;}
        private static long StringCost(string value){return value==null?0:24L+2L*value.Length;}
        public void Charge(long overhead,string a=null,string b=null,string c=null,string d=null,string e=null,string f=null){
            long cost=overhead+StringCost(a)+StringCost(b)+StringCost(c)+StringCost(d)+StringCost(e)+StringCost(f);
            if(cost>limit-Used)throw new InvalidOperationException("MaxCompactXmlEvidenceBytes: retained XML evidence budget exceeded. Observed at least="+(Used+cost)+"; Limit="+limit+".");
            Used+=cost;
        }
    }
    // One contiguous value-type index, not a graph of inventory/node objects.
    // Canonical rows are materialized only when a bounded page is requested.
    public sealed class XmlInventoryPages {
        private struct Entry {public string Position,Type,Name,Namespace,Value;}
        private readonly List<Entry> entries;
        private readonly XmlRetainedBudget budget;
        // Bounded ordinal pool; never use process-global String.Intern.
        // Shared short names/values are retained once per inventory.
        private Dictionary<string,string> atoms=new Dictionary<string,string>(StringComparer.Ordinal);
        private bool sealedIndex;
        public int Count {get{return entries.Count;}}
        public long EstimatedBytes {get{return budget.Used;}}
        internal XmlInventoryPages(int count,XmlRetainedBudget budget){
            if(count<1||count>2000000)throw new ArgumentOutOfRangeException("count");
            this.budget=budget;
            // Charge the actual reserved value-type slots conservatively up front.
            budget.Charge(48L*count);
            entries=new List<Entry>(count);
        }
        private string Atom(string value){
            if(value==null)return null;
            if(value.Length>64){budget.Charge(0,value);return value;}
            string existing;
            if(atoms.TryGetValue(value,out existing))return existing;
            if(atoms.Count>=32768){budget.Charge(0,value);return value;}
            // Include conservative dictionary growth/slot overhead.
            budget.Charge(96,value);atoms.Add(value,value);return value;
        }
        internal void Add(string position,XmlObservedNode node){
            if(node==null)throw new ArgumentNullException("node");
            Add(position,node.nodeType,node.name,node.namespaceUri,node.value);
        }
        internal void Add(string position,string type,string name,string ns,string value){
            if(sealedIndex||entries.Count==entries.Capacity)throw new InvalidOperationException("Compact XML inventory cardinality invariant failed.");
            budget.Charge(0,position);
            entries.Add(new Entry{Position=position,Type=Atom(type),Name=Atom(name),Namespace=Atom(ns),Value=Atom(value)});
        }
        internal void Seal(int expected,CancellationToken token){
            if(sealedIndex||entries.Count!=expected)throw new InvalidOperationException("Compact XML inventory cardinality invariant failed.");
            int comparisons=0;
            entries.Sort(delegate(Entry a,Entry b){
                if((++comparisons&4095)==0)token.ThrowIfCancellationRequested();
                return StringComparer.Ordinal.Compare(a.Position,b.Position);
            });
            for(int i=1;i<entries.Count;i++){
                if((i&4095)==0)token.ThrowIfCancellationRequested();
                if(StringComparer.Ordinal.Compare(entries[i-1].Position,entries[i].Position)>=0)throw new InvalidOperationException("Compact XML inventory position invariant failed.");
            }
            token.ThrowIfCancellationRequested();atoms=null;sealedIndex=true;
        }
        public XmlInventoryRecord[] ReadPage(int offset,int limit,CancellationToken token){
            if(!sealedIndex)throw new InvalidOperationException("Compact XML inventory not established.");
            if(offset<0||offset>Count||limit<1||limit>500)throw new ArgumentOutOfRangeException();
            var page=new XmlInventoryRecord[Math.Min(limit,Count-offset)];
            for(int i=0;i<page.Length;i++){
                token.ThrowIfCancellationRequested();Entry e=entries[offset+i];
                page[i]=new XmlInventoryRecord{position=e.Position,node=new XmlObservedNode{nodeType=e.Type,name=e.Name,namespaceUri=e.Namespace,value=e.Value}};
            }
            return page;
        }
    }
    public sealed class XmlObservedComment {
        public string position {get;internal set;}
        public string value {get;internal set;}
    }
    public sealed class UuidOccurrence {
        public string position {get;internal set;}
        public string ownerPosition {get;internal set;}
        public string name {get;internal set;}
        public string namespaceUri {get;internal set;}
        public string value {get;internal set;}
        public string kind {get;internal set;}
        public int declarationCount {get;internal set;}
        public string uniqueDeclarationPosition {get;internal set;}
        public string resolution {get;internal set;}
    }
    public sealed class DefinitionInventory {
        public string status {get;internal set;}
        public string rootName {get;internal set;}
        public int nodeCount {get;internal set;}
        public int elementCount {get;internal set;}
        public int attributeCount {get;internal set;}
        public int commentCount {get;internal set;}
        public UuidOccurrence[] uuidDeclarations {get;internal set;}
        public UuidOccurrence[] uuidReferences {get;internal set;}
        public string limitation {get;internal set;}
    }
    public sealed class XmlObservedTree {
        public Dictionary<string,XmlObservedNode> Nodes {get;internal set;}
        public XmlInventoryRecord[] Records {get;internal set;}
        public XmlInventoryPages Pages {get;internal set;}
        public long RetainedEstimateBytes {get;internal set;}
        public XmlObservedComment[] Comments {get;internal set;}
        public DefinitionInventory Inventory {get;internal set;}
    }
    public sealed class XmlDocumentComparison {
        public XmlObservedDifference[] Differences {get;internal set;}
        public XmlObservedComment[] CommentsA {get;internal set;}
        public XmlObservedComment[] CommentsB {get;internal set;}
        public long RetainedEstimateBytes {get;internal set;}
    }
    public sealed class XmlNodeProfile {
        public long Nodes {get;internal set;}
        public long Elements {get;internal set;}
        public long Attributes {get;internal set;}
        public long Comments {get;internal set;}
        public long TextUnits {get;internal set;}
        public int MaxDepth {get;internal set;}
        internal string Describe(string suffix){
            return "Nodes"+suffix+"="+Nodes+"; Elements"+suffix+"="+Elements+
                "; Attributes"+suffix+"="+Attributes+"; Comments"+suffix+"="+Comments+
                "; TextUnits"+suffix+"="+TextUnits+"; Depth"+suffix+"="+MaxDepth;
        }
    }
    public static class XmlStructuralObservation {
        // Cardinality preflight over the secured DOM: no paths, records,
        // UUID strings or comment arrays are allocated. Counts include the
        // document node and attributes exactly as the inventory motor does.
        private static void ProfileNode(XmlNode node,int depth,int maxDepth,XmlNodeProfile profile,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(depth>maxDepth)throw new InvalidOperationException("XML structure depth limit exceeded (fixed safety limit "+maxDepth+").");
            profile.Nodes++;profile.MaxDepth=Math.Max(profile.MaxDepth,depth);
            switch(node.NodeType){
                case XmlNodeType.Element:
                    profile.Elements++;profile.Attributes+=node.Attributes.Count;profile.Nodes+=node.Attributes.Count;break;
                case XmlNodeType.Comment:profile.Comments++;break;
                case XmlNodeType.Text:case XmlNodeType.CDATA:case XmlNodeType.Whitespace:case XmlNodeType.SignificantWhitespace:
                    profile.TextUnits++;break;
            }
            for(XmlNode child=node.FirstChild;child!=null;child=child.NextSibling)ProfileNode(child,depth+1,maxDepth,profile,token);
        }
        public static XmlNodeProfile Profile(XmlDocument document,int maxDepth,CancellationToken token){
            if(document==null||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML profiling parameters.");
            var result=new XmlNodeProfile();ProfileNode(document,0,maxDepth,result,token);return result;
        }
        private static void CheckProfile(XmlNodeProfile profile,int maxNodes){
            if(profile.Nodes>maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed="+profile.Nodes+"; Limit="+maxNodes+"; "+profile.Describe("")+".");
        }
        private static XmlObservedNode Record(XmlNode n) {
            return new XmlObservedNode{nodeType=n.NodeType.ToString(),name=n.Name,namespaceUri=n.NamespaceURI,value=n.Value};
        }
        private static string Number(int n) {return n.ToString(CultureInfo.InvariantCulture);}
        private static bool NamedUuid(string name) {
            return name.EndsWith("UUID",StringComparison.OrdinalIgnoreCase);
        }
        private static void AddUuid(List<UuidOccurrence> list,XmlNode n,string path,string owner,string value) {
            if(!NamedUuid(n.LocalName))return;
            list.Add(new UuidOccurrence{position=path,ownerPosition=owner,name=n.Name,namespaceUri=n.NamespaceURI,
                value=value,kind=String.Equals(n.LocalName,"UUID",StringComparison.OrdinalIgnoreCase)?"DeclarationCandidate":"ReferenceCandidate"});
        }
        private static bool ScalarElement(XmlNode node) {
            // Do not flatten nested markup into an invented reference.
            foreach(XmlNode child in node.ChildNodes)
                if(child.NodeType!=XmlNodeType.Text && child.NodeType!=XmlNodeType.CDATA &&
                   child.NodeType!=XmlNodeType.Whitespace && child.NodeType!=XmlNodeType.SignificantWhitespace)return false;
            return true;
        }
        private static void Visit(XmlNode node,string path,string owner,int depth,int maxNodes,int maxDepth,
            bool inventory,Dictionary<string,XmlObservedNode> nodes,List<XmlInventoryRecord> records,List<XmlObservedComment> comments,
            List<UuidOccurrence> occurrences,DefinitionInventory summary,CancellationToken token) {
            token.ThrowIfCancellationRequested();
            if(depth>maxDepth)throw new InvalidOperationException("XML structure depth limit exceeded (fixed safety limit "+maxDepth+").");
            if(summary.nodeCount>=maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
            summary.nodeCount++;
            if(nodes!=null)nodes.Add(path,Record(node));
            else if(records!=null)records.Add(new XmlInventoryRecord{position=path,node=Record(node)});
            if(node.NodeType==XmlNodeType.Comment)comments.Add(new XmlObservedComment{position=path,value=node.Value});
            if(node.NodeType==XmlNodeType.Element) {
                summary.elementCount++;
                if(inventory&&NamedUuid(node.LocalName)&&ScalarElement(node))
                    AddUuid(occurrences,node,path,owner,node.InnerText);
                foreach(XmlAttribute attr in node.Attributes) {
                    if(summary.nodeCount>=maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
                    summary.nodeCount++;summary.attributeCount++;
                    bool candidate=inventory&&attr.NamespaceURI!="http://www.w3.org/2000/xmlns/"&&NamedUuid(attr.LocalName);
                    // Summary-only traversal need not allocate positions for non-UUID attributes.
                    if(nodes!=null||records!=null||candidate){
                        string key=path+"@"+Number(attr.NamespaceURI.Length)+":"+attr.NamespaceURI+":"+attr.LocalName;
                        if(nodes!=null)nodes.Add(key,Record(attr));
                        else if(records!=null)records.Add(new XmlInventoryRecord{position=key,node=Record(attr)});
                        if(candidate)AddUuid(occurrences,attr,key,path,attr.Value);
                    }
                }
            }
            int i=0;
            // Linked-list traversal avoids indexed ChildNodes enumeration cost.
            for(XmlNode child=node.FirstChild;child!=null;child=child.NextSibling)
                Visit(child,path+Number(++i)+"/",path,depth+1,maxNodes,maxDepth,inventory,nodes,records,comments,occurrences,summary,token);
        }
        public static XmlObservedTree Observe(XmlDocument document,int maxNodes,int maxDepth,bool inventory,CancellationToken token) {
            return ObserveCore(document,maxNodes,maxDepth,inventory,true,false,token);
        }
        public static XmlObservedTree ObserveSummary(XmlDocument document,int maxNodes,int maxDepth,CancellationToken token) {
            return ObserveCore(document,maxNodes,maxDepth,true,false,false,token);
        }
        // Package inventory needs the complete ordinal wire records, not a second lookup table.
        public static XmlObservedTree ObserveRecords(XmlDocument document,int maxNodes,int maxDepth,CancellationToken token) {
            return ObserveCore(document,maxNodes,maxDepth,true,false,true,token);
        }
        private static XmlObservedTree ObserveCore(XmlDocument document,int maxNodes,int maxDepth,bool inventory,bool retainNodes,bool retainRecords,CancellationToken token) {
            if(document==null||maxNodes<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML observation parameters.");
            // Reject oversized inventories before materializing a large graph.
            // The exact count, unlike the former limit+1, supports diagnosis.
            var profile=Profile(document,maxDepth,token);CheckProfile(profile,maxNodes);
            int capacity=checked((int)profile.Nodes);
            var nodes=retainNodes?new Dictionary<string,XmlObservedNode>(capacity,StringComparer.Ordinal):null;
            var records=retainRecords?new List<XmlInventoryRecord>(capacity):null;
            var comments=new List<XmlObservedComment>();
            var occurrences=new List<UuidOccurrence>();
            var summary=new DefinitionInventory{status="ObservedLiteralInventory",rootName=document.DocumentElement==null?null:document.DocumentElement.Name,
                limitation="UUID-named scalar fields only; declaration/reference candidates by field name and ordinal literal value, not semantic validation or file pairing."};
            Visit(document,"/",null,0,maxNodes,maxDepth,inventory,nodes,records,comments,occurrences,summary,token);
            comments.Sort(delegate(XmlObservedComment x,XmlObservedComment y){return StringComparer.Ordinal.Compare(x.position,y.position);});
            summary.commentCount=comments.Count;
            if(inventory) {
                ResolveUuidOccurrences(occurrences,summary,token);
            }
            XmlInventoryRecord[] ordered=null;
            if(records!=null){
                records.Sort(delegate(XmlInventoryRecord a,XmlInventoryRecord b){return StringComparer.Ordinal.Compare(a.position,b.position);});
                token.ThrowIfCancellationRequested();ordered=records.ToArray();
            }
            return new XmlObservedTree{Nodes=nodes,Records=ordered,Comments=comments.ToArray(),Inventory=inventory?summary:null};
        }
        // Shared literal resolution for DOM and secure streaming inventory.
        internal static void ResolveUuidOccurrences(List<UuidOccurrence> occurrences,DefinitionInventory summary,CancellationToken token){
                var declarations=new List<UuidOccurrence>();var references=new List<UuidOccurrence>();
                var counts=new Dictionary<string,int>(StringComparer.Ordinal);
                var first=new Dictionary<string,string>(StringComparer.Ordinal);
                foreach(var item in occurrences) {
                    token.ThrowIfCancellationRequested();
                    if(item.kind=="DeclarationCandidate") {
                        declarations.Add(item);
                        if(!String.IsNullOrWhiteSpace(item.value)){int n;counts.TryGetValue(item.value,out n);counts[item.value]=n+1;if(n==0)first.Add(item.value,item.position);}
                    }else references.Add(item);
                }
                foreach(var item in occurrences) {
                    token.ThrowIfCancellationRequested();
                    int n=0;
                    if(!String.IsNullOrWhiteSpace(item.value))counts.TryGetValue(item.value,out n);
                    item.declarationCount=n;
                    if(n==1)item.uniqueDeclarationPosition=first[item.value];
                    item.resolution=String.IsNullOrWhiteSpace(item.value)?"Empty":n==0?"Missing":n==1?"Unique":"Ambiguous";
                }
                Comparison<UuidOccurrence> order=delegate(UuidOccurrence a,UuidOccurrence b){return StringComparer.Ordinal.Compare(a.position,b.position);};
                declarations.Sort(order);references.Sort(order);
                summary.uuidDeclarations=declarations.ToArray();summary.uuidReferences=references.ToArray();
        }
        // Positional traversal of already secured DOMs. Match children by the
        // exact same ordinal positions and attributes by expanded name as Observe.
        // Only actual differences and comments are retained, not two full maps.
        private static void CountNode(XmlNode node,string path,int depth,int maxNodes,int maxDepth,
            ref int count,List<XmlObservedComment> comments,CancellationToken token) {
            if(node==null)return;
            token.ThrowIfCancellationRequested();
            if(depth>maxDepth)throw new InvalidOperationException("XML structure depth limit exceeded (fixed safety limit "+maxDepth+").");
            if(count>=maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
            count++;
            if(node.NodeType==XmlNodeType.Comment)comments.Add(new XmlObservedComment{position=path,value=node.Value});
        }
        private static void CompareNode(XmlNode a,XmlNode b,string path,List<XmlObservedDifference> differences) {
            if(a==null && b==null)return;
            if(a!=null && b!=null && a.NodeType==b.NodeType && a.Name==b.Name &&
                a.NamespaceURI==b.NamespaceURI && String.Equals(a.Value,b.Value,StringComparison.Ordinal))return;
            differences.Add(new XmlObservedDifference{position=path,condition=a==null?"OnlyB":b==null?"OnlyA":"Different",
                A=a==null?null:Record(a),B=b==null?null:Record(b)});
        }
        private static string AttributePosition(string path,XmlNode attr) {
            return path+"@"+Number(attr.NamespaceURI.Length)+":"+attr.NamespaceURI+":"+attr.LocalName;
        }
        private static Dictionary<string,XmlAttribute> AttributeIndex(XmlAttributeCollection attrs,int maxNodes,int count,CancellationToken token) {
            if(attrs==null)return null;
            if(attrs.Count>maxNodes-count)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
            if(attrs.Count<32)return null;
            var index=new Dictionary<string,XmlAttribute>(attrs.Count,StringComparer.Ordinal);
            foreach(XmlAttribute attr in attrs){token.ThrowIfCancellationRequested();index.Add(AttributePosition("",attr),attr);}
            return index;
        }
        private static XmlNode FindAttribute(XmlAttributeCollection attrs,Dictionary<string,XmlAttribute> index,XmlAttribute attr) {
            if(attrs==null)return null;
            if(index==null)return attrs.GetNamedItem(attr.LocalName,attr.NamespaceURI);
            XmlAttribute found;return index.TryGetValue(AttributePosition("",attr),out found)?found:null;
        }
        private static void VisitPair(XmlNode a,XmlNode b,string path,int depth,int maxNodes,int maxDepth,
            ref int countA,ref int countB,List<XmlObservedComment> commentsA,List<XmlObservedComment> commentsB,
            List<XmlObservedDifference> differences,CancellationToken token) {
            CountNode(a,path,depth,maxNodes,maxDepth,ref countA,commentsA,token);
            CountNode(b,path,depth,maxNodes,maxDepth,ref countB,commentsB,token);
            CompareNode(a,b,path,differences);
            XmlAttributeCollection attrsA=a!=null&&a.NodeType==XmlNodeType.Element?a.Attributes:null;
            XmlAttributeCollection attrsB=b!=null&&b.NodeType==XmlNodeType.Element?b.Attributes:null;
            var indexA=AttributeIndex(attrsA,maxNodes,countA,token);
            var indexB=AttributeIndex(attrsB,maxNodes,countB,token);
            if(attrsA!=null)foreach(XmlAttribute attr in attrsA) {
                string key=AttributePosition(path,attr);
                XmlNode other=FindAttribute(attrsB,indexB,attr);
                CountNode(attr,key,depth,maxNodes,maxDepth,ref countA,commentsA,token);
                CountNode(other,key,depth,maxNodes,maxDepth,ref countB,commentsB,token);
                CompareNode(attr,other,key,differences);
            }
            if(attrsB!=null)foreach(XmlAttribute attr in attrsB) {
                token.ThrowIfCancellationRequested();
                if(FindAttribute(attrsA,indexA,attr)!=null)continue;
                string key=AttributePosition(path,attr);
                CountNode(attr,key,depth,maxNodes,maxDepth,ref countB,commentsB,token);
                CompareNode(null,attr,key,differences);
            }
            XmlNode x=a==null?null:a.FirstChild,y=b==null?null:b.FirstChild;
            int i=0;
            while(x!=null||y!=null) {
                VisitPair(x,y,path+Number(++i)+"/",depth+1,maxNodes,maxDepth,ref countA,ref countB,commentsA,commentsB,differences,token);
                if(x!=null)x=x.NextSibling;
                if(y!=null)y=y.NextSibling;
            }
        }
        public static XmlDocumentComparison CompareDocuments(XmlDocument a,XmlDocument b,int maxNodes,int maxDepth,CancellationToken token) {
            if(a==null||b==null||maxNodes<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML observation parameters.");
            var profileA=Profile(a,maxDepth,token);var profileB=Object.ReferenceEquals(a,b)?profileA:Profile(b,maxDepth,token);
            if(profileA.Nodes>maxNodes||profileB.Nodes>maxNodes)
                throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed="+Math.Max(profileA.Nodes,profileB.Nodes)+
                    "; Limit="+maxNodes+"; "+profileA.Describe("A")+"; "+profileB.Describe("B")+"; BlockingSide="+
                    (profileA.Nodes>maxNodes?(profileB.Nodes>maxNodes?"A/B":"A"):"B")+".");
            int countA=0,countB=0;
            var commentsA=new List<XmlObservedComment>();var commentsB=new List<XmlObservedComment>();
            var differences=new List<XmlObservedDifference>();
            VisitPair(a,b,"/",0,maxNodes,maxDepth,ref countA,ref countB,commentsA,commentsB,differences,token);
            differences.Sort(delegate(XmlObservedDifference x,XmlObservedDifference y){return StringComparer.Ordinal.Compare(x.position,y.position);});
            Comparison<XmlObservedComment> order=delegate(XmlObservedComment x,XmlObservedComment y){return StringComparer.Ordinal.Compare(x.position,y.position);};
            commentsA.Sort(order);commentsB.Sort(order);
            token.ThrowIfCancellationRequested();
            return new XmlDocumentComparison{Differences=differences.ToArray(),CommentsA=commentsA.ToArray(),CommentsB=commentsB.ToArray()};
        }
        private static bool Equal(XmlObservedNode a,XmlObservedNode b) {
            return a.nodeType==b.nodeType && a.name==b.name && a.namespaceUri==b.namespaceUri &&
                String.Equals(a.value,b.value,StringComparison.Ordinal);
        }
        public static XmlInventoryRecord[] InventoryNodes(XmlObservedTree tree,CancellationToken token) {
            if(tree==null)throw new ArgumentNullException("tree");
            token.ThrowIfCancellationRequested();
            if(tree.Records!=null)return tree.Records;
            if(tree.Pages!=null)throw new InvalidOperationException("Paged inventory requires the canonical spool reader.");
            var keys=new List<string>(tree.Nodes.Keys);keys.Sort(StringComparer.Ordinal);
            var records=new XmlInventoryRecord[keys.Count];
            for(int i=0;i<keys.Count;i++){token.ThrowIfCancellationRequested();string key=keys[i];records[i]=new XmlInventoryRecord{position=key,node=tree.Nodes[key]};}
            return records;
        }
        public static XmlObservedDifference[] Compare(XmlObservedTree a,XmlObservedTree b,CancellationToken token) {
            if(a==null||b==null)throw new ArgumentNullException("tree");
            if(Object.ReferenceEquals(a,b))return new XmlObservedDifference[0];
            // Only sort actual changes, not the union of every observed position.
            var result=new List<XmlObservedDifference>();
            foreach(var pair in a.Nodes) {
                token.ThrowIfCancellationRequested();
                XmlObservedNode y;
                if(!b.Nodes.TryGetValue(pair.Key,out y))result.Add(new XmlObservedDifference{position=pair.Key,condition="OnlyA",A=pair.Value});
                else if(!Equal(pair.Value,y))result.Add(new XmlObservedDifference{position=pair.Key,condition="Different",A=pair.Value,B=y});
            }
            foreach(var pair in b.Nodes) {
                token.ThrowIfCancellationRequested();
                if(!a.Nodes.ContainsKey(pair.Key))result.Add(new XmlObservedDifference{position=pair.Key,condition="OnlyB",B=pair.Value});
            }
            result.Sort(delegate(XmlObservedDifference x,XmlObservedDifference y){return StringComparer.Ordinal.Compare(x.position,y.position);});
            token.ThrowIfCancellationRequested();
            return result.ToArray();
        }
    }
}
