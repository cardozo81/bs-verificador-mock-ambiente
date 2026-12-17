// Secure incremental positional comparison over previously captured bytes.
using System;
using System.IO;
using System.Xml;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Text;
namespace CentralBC.Comparator {
    public sealed class XmlRootAttribute {
        public string name {get;internal set;}
        public string namespaceUri {get;internal set;}
        public string value {get;internal set;}
    }
    public sealed class XmlDefinitionHeader {
        public string RootName {get;internal set;}
        public string RootLocalName {get;internal set;}
        public XmlRootAttribute[] Attributes {get;internal set;}
        public XmlNodeProfile Profile {get;internal set;}
    }
    public static class StreamingXmlComparison {
        private sealed class Cursor {
            public readonly XmlReader Reader;
            public readonly List<XmlObservedComment> Comments=new List<XmlObservedComment>();
            public bool Has;
            private readonly int maxNodes,maxDepth;
            private readonly CancellationToken token;
            private readonly XmlRetainedBudget budget;
            private int count=1; // document at "/"
            public Cursor(XmlReader r,int n,int d,CancellationToken t,XmlRetainedBudget budget=null){Reader=r;maxNodes=n;maxDepth=d;token=t;this.budget=budget;}
            private void AddComment(string path,string value){
                if(budget!=null)budget.Charge(64,path,value);
                Comments.Add(new XmlObservedComment{position=path,value=value});
            }
            public void Advance(){token.ThrowIfCancellationRequested();Has=Reader.Read();token.ThrowIfCancellationRequested();}
            private void Count(int depth){
                token.ThrowIfCancellationRequested();
                if(depth>maxDepth)throw new InvalidOperationException("XML structure depth limit exceeded (fixed safety limit "+maxDepth+").");
                if(count>=maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
                count++;
            }
            private void RecordFields(out string name,out string value){
                name=Reader.Name;value=Reader.Value;
                switch(Reader.NodeType){
                    case XmlNodeType.Element: value=null;break;
                    case XmlNodeType.Attribute: break;
                    case XmlNodeType.Text: name="#text";break;
                    case XmlNodeType.CDATA: name="#cdata-section";break;
                    case XmlNodeType.Whitespace: name="#whitespace";break;
                    case XmlNodeType.SignificantWhitespace: name="#significant-whitespace";break;
                    case XmlNodeType.Comment: name="#comment";break;
                    case XmlNodeType.ProcessingInstruction: break;
                    case XmlNodeType.XmlDeclaration:
                        var doc=new XmlDocument();doc.XmlResolver=null;
                        value=doc.CreateXmlDeclaration(Reader.GetAttribute("version"),Reader.GetAttribute("encoding"),Reader.GetAttribute("standalone")).Value;
                        break;
                    default:throw new NotSupportedException("XML node requires the existing DOM observation.");
                }
            }
            private XmlObservedNode Record(){
                string name,value;RecordFields(out name,out value);
                return new XmlObservedNode{nodeType=Reader.NodeType.ToString(),name=name,namespaceUri=Reader.NamespaceURI,value=value};
            }
            private void AddPageRecord(XmlInventoryPages pages,string path){
                string name,value;RecordFields(out name,out value);
                pages.Add(path,Reader.NodeType.ToString(),name,Reader.NamespaceURI,value);
            }
            public XmlObservedNode Node(string path,int depth){
                Count(depth);var n=Record();
                if(Reader.NodeType==XmlNodeType.Comment)AddComment(path,n.value);
                return n;
            }
            public Dictionary<string,XmlObservedNode> Attributes(string path,int depth){
                if(Reader.NodeType!=XmlNodeType.Element||Reader.AttributeCount==0)return null;
                if(Reader.AttributeCount>maxNodes-count)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed at least="+((long)maxNodes+1)+"; Limit="+maxNodes+".");
                var result=new Dictionary<string,XmlObservedNode>(Reader.AttributeCount,StringComparer.Ordinal);
                for(int i=0;i<Reader.AttributeCount;i++){
                    Reader.MoveToAttribute(i);Count(depth);string ns=Reader.NamespaceURI;
                    result.Add(path+"@"+ns.Length.ToString(CultureInfo.InvariantCulture)+":"+ns+":"+Reader.LocalName,Record());
                }
                Reader.MoveToElement();return result;
            }
            // Equal supported nodes need no heap record. Declarations retain
            // the canonical DOM projection; comments retain literal evidence.
            public bool CountEqualNode(Cursor other,string path,int depth){
                XmlNodeType type=Reader.NodeType;
                if(type!=other.Reader.NodeType||Reader.Name!=other.Reader.Name||Reader.NamespaceURI!=other.Reader.NamespaceURI)return false;
                switch(type){
                    case XmlNodeType.Element: break;
                    case XmlNodeType.Text: case XmlNodeType.CDATA: case XmlNodeType.Whitespace:
                    case XmlNodeType.SignificantWhitespace: case XmlNodeType.Comment: case XmlNodeType.ProcessingInstruction:
                        if(!String.Equals(Reader.Value,other.Reader.Value,StringComparison.Ordinal))return false;
                        break;
                    default:return false;
                }
                Count(depth);other.Count(depth);
                if(type==XmlNodeType.Comment){
                    string value=Reader.Value;
                    AddComment(path,value);
                    other.AddComment(path,value);
                }
                return true;
            }
            // Same ordered attributes can be proved without path strings,
            // dictionaries or records. Reordered/different attributes use the
            // original expanded-name comparison. Both readers are restored.
            public bool CountEqualAttributes(Cursor other,int depth){
                int a=Reader.NodeType==XmlNodeType.Element?Reader.AttributeCount:0;
                int b=other.Reader.NodeType==XmlNodeType.Element?other.Reader.AttributeCount:0;
                if(a!=b)return false;
                if(a==0)return true;
                try{
                    for(int i=0;i<a;i++){
                        token.ThrowIfCancellationRequested();
                        Reader.MoveToAttribute(i);other.Reader.MoveToAttribute(i);
                        if(Reader.Name!=other.Reader.Name||Reader.NamespaceURI!=other.Reader.NamespaceURI||
                           !String.Equals(Reader.Value,other.Reader.Value,StringComparison.Ordinal))return false;
                    }
                    for(int i=0;i<a;i++){Count(depth);other.Count(depth);}
                    return true;
                }finally{Reader.MoveToElement();other.Reader.MoveToElement();}
            }
            public XmlObservedNode InventoryNode(string path,int depth,bool retain,XmlInventoryPages pages){
                Count(depth);
                if(Reader.NodeType==XmlNodeType.Comment)AddComment(path,Reader.Value);
                if(pages!=null){AddPageRecord(pages,path);return null;}
                if(retain)return Record();
                switch(Reader.NodeType){
                    case XmlNodeType.Element:case XmlNodeType.Text:case XmlNodeType.CDATA:case XmlNodeType.Whitespace:
                    case XmlNodeType.SignificantWhitespace:case XmlNodeType.Comment:case XmlNodeType.ProcessingInstruction:
                    case XmlNodeType.XmlDeclaration:return null;
                    default:throw new NotSupportedException("XML node requires the existing DOM observation.");
                }
            }
            public void InventoryAttributes(string path,int depth,List<XmlInventoryRecord> records,XmlInventoryPages pages,List<UuidOccurrence> occurrences,DefinitionInventory summary){
                if(Reader.NodeType!=XmlNodeType.Element)return;
                int count=Reader.AttributeCount;
                for(int i=0;i<count;i++){
                    token.ThrowIfCancellationRequested();Reader.MoveToAttribute(i);Count(depth);
                    summary.nodeCount++;summary.attributeCount++;
                    bool uuid=Reader.NamespaceURI!="http://www.w3.org/2000/xmlns/"&&IsUuid(Reader.LocalName);
                    if(records==null&&pages==null&&!uuid)continue;
                    string ns=Reader.NamespaceURI,key=path+"@"+ns.Length.ToString(CultureInfo.InvariantCulture)+":"+ns+":"+Reader.LocalName;
                    if(records!=null)records.Add(new XmlInventoryRecord{position=key,node=Record()});
                    if(pages!=null)AddPageRecord(pages,key);
                    if(uuid)AddOccurrence(occurrences,Reader.LocalName,Reader.Name,ns,key,path,Reader.Value,budget);
                }
                Reader.MoveToElement();
            }
            public bool AtChild(int depth){return Has&&Reader.Depth==depth&&Reader.NodeType!=XmlNodeType.EndElement;}
        }
        private static void Difference(string path,XmlObservedNode a,XmlObservedNode b,List<XmlObservedDifference> result,int maxDifferences,XmlRetainedBudget budget){
            if(a!=null&&b!=null&&a.nodeType==b.nodeType&&a.name==b.name&&a.namespaceUri==b.namespaceUri&&String.Equals(a.value,b.value,StringComparison.Ordinal))return;
            if(result.Count>=maxDifferences)throw new InvalidOperationException("MaxPackageRows: main XML structural difference budget exceeded. Observed at least="+((long)maxDifferences+1)+"; Limit="+maxDifferences+".");
            if(budget!=null){
                budget.Charge(80,path);
                if(a!=null)budget.Charge(56,a.nodeType,a.name,a.namespaceUri,a.value);
                if(b!=null)budget.Charge(56,b.nodeType,b.name,b.namespaceUri,b.value);
            }
            result.Add(new XmlObservedDifference{position=path,condition=a==null?"OnlyB":b==null?"OnlyA":"Different",A=a,B=b});
        }
        private static void Visit(Cursor a,Cursor b,bool hasA,bool hasB,string path,int depth,List<XmlObservedDifference> result,int maxDifferences,XmlRetainedBudget budget,CancellationToken token){
            token.ThrowIfCancellationRequested();
            if(!(hasA&&hasB&&a.CountEqualNode(b,path,depth)))
                Difference(path,hasA?a.Node(path,depth):null,hasB?b.Node(path,depth):null,result,maxDifferences,budget);
            bool equalAttributes=hasA&&hasB&&a.CountEqualAttributes(b,depth);
            var attrsA=hasA&&!equalAttributes?a.Attributes(path,depth):null;
            var attrsB=hasB&&!equalAttributes?b.Attributes(path,depth):null;
            if(attrsA!=null)foreach(var attr in attrsA){
                token.ThrowIfCancellationRequested();XmlObservedNode other=null;
                if(attrsB!=null)attrsB.TryGetValue(attr.Key,out other);
                Difference(attr.Key,attr.Value,other,result,maxDifferences,budget);
            }
            if(attrsB!=null)foreach(var attr in attrsB){
                token.ThrowIfCancellationRequested();
                if(attrsA==null||!attrsA.ContainsKey(attr.Key))Difference(attr.Key,null,attr.Value,result,maxDifferences,budget);
            }
            bool childrenA=hasA&&a.Reader.NodeType==XmlNodeType.Element&&!a.Reader.IsEmptyElement;
            bool childrenB=hasB&&b.Reader.NodeType==XmlNodeType.Element&&!b.Reader.IsEmptyElement;
            if(hasA)a.Advance();if(hasB)b.Advance();int i=0;
            while((childrenA&&a.AtChild(depth))||(childrenB&&b.AtChild(depth)))
                Visit(a,b,childrenA&&a.AtChild(depth),childrenB&&b.AtChild(depth),path+(++i).ToString(CultureInfo.InvariantCulture)+"/",depth+1,result,maxDifferences,budget,token);
            if(childrenA){
                if(!a.Has||a.Reader.NodeType!=XmlNodeType.EndElement||a.Reader.Depth!=depth-1)throw new XmlException("Unexpected end of XML element.");
                a.Advance();
            }
            if(childrenB){
                if(!b.Has||b.Reader.NodeType!=XmlNodeType.EndElement||b.Reader.Depth!=depth-1)throw new XmlException("Unexpected end of XML element.");
                b.Advance();
            }
        }
        // Diagnostic-only cardinality observation from already captured bytes.
        // Does not allocate a DOM, positional paths, comments or inventory.
        public static XmlNodeProfile ProfileCaptured(byte[] bytes,long maxCharacters,int maxDepth,CancellationToken token){
            if(bytes==null||maxCharacters<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML profiling parameters.");
            token.ThrowIfCancellationRequested();
            return Profile(bytes,maxCharacters,maxDepth,token);
        }
        private static XmlNodeProfile Profile(byte[] bytes,long maxCharacters,int maxDepth,CancellationToken token){
            return ProfileCore(bytes,maxCharacters,maxDepth,token,null);
        }
        public static XmlDefinitionHeader ReadDefinitionHeader(byte[] bytes,long maxCharacters,int maxDepth,CancellationToken token){
            if(bytes==null||maxCharacters<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML profiling parameters.");
            var header=new XmlDefinitionHeader();
            header.Profile=ProfileCore(bytes,maxCharacters,maxDepth,token,header);
            return header;
        }
        private static XmlNodeProfile ProfileCore(byte[] bytes,long maxCharacters,int maxDepth,CancellationToken token,XmlDefinitionHeader header){
            var result=new XmlNodeProfile{Nodes=1};
            var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=maxCharacters};
            using(var stream=new MemoryStream(bytes,false))
            using(var reader=XmlReader.Create(stream,settings)){
                while(reader.Read()){
                    token.ThrowIfCancellationRequested();
                    if(reader.NodeType==XmlNodeType.EndElement)continue;
                    int depth=reader.Depth+1;
                    if(depth>maxDepth)throw new InvalidOperationException("XML structure depth limit exceeded (fixed safety limit "+maxDepth+").");
                    result.MaxDepth=Math.Max(result.MaxDepth,depth);result.Nodes++;
                    if(header!=null&&reader.NodeType==XmlNodeType.Element&&reader.Depth==0){
                        header.RootName=reader.Name;header.RootLocalName=reader.LocalName;
                        var attributes=new XmlRootAttribute[reader.AttributeCount];
                        for(int i=0;i<attributes.Length;i++){
                            token.ThrowIfCancellationRequested();reader.MoveToAttribute(i);
                            attributes[i]=new XmlRootAttribute{name=reader.Name,namespaceUri=reader.NamespaceURI,value=reader.Value};
                        }
                        reader.MoveToElement();header.Attributes=attributes;
                    }
                    switch(reader.NodeType){
                        case XmlNodeType.Element:result.Elements++;result.Attributes+=reader.AttributeCount;result.Nodes+=reader.AttributeCount;break;
                        case XmlNodeType.Comment:result.Comments++;break;
                        case XmlNodeType.Text:case XmlNodeType.CDATA:case XmlNodeType.Whitespace:case XmlNodeType.SignificantWhitespace:result.TextUnits++;break;
                    }
                }
            }
            return result;
        }
        private static bool IsUuid(string local){return local.EndsWith("UUID",StringComparison.OrdinalIgnoreCase);}
        private static void AddOccurrence(List<UuidOccurrence> list,string local,string name,string ns,string path,string owner,string value,XmlRetainedBudget budget){
            if(!IsUuid(local))return;
            // Include resolution dictionaries and sorted output arrays.
            if(budget!=null)budget.Charge(256,path,owner,name,ns,value);
            list.Add(new UuidOccurrence{position=path,ownerPosition=owner,name=name,namespaceUri=ns,value=value,
                kind=String.Equals(local,"UUID",StringComparison.OrdinalIgnoreCase)?"DeclarationCandidate":"ReferenceCandidate"});
        }
        private static void InventoryVisit(Cursor cursor,string path,string owner,int depth,List<XmlInventoryRecord> records,XmlInventoryPages pages,
            List<UuidOccurrence> occurrences,DefinitionInventory summary,XmlRetainedBudget budget,CancellationToken token){
            token.ThrowIfCancellationRequested();
            var reader=cursor.Reader;
            XmlNodeType type=reader.NodeType;
            string local=reader.LocalName,name=reader.Name,ns=reader.NamespaceURI;
            XmlObservedNode node=cursor.InventoryNode(path,depth,records!=null,pages);
            summary.nodeCount++;
            if(records!=null)records.Add(new XmlInventoryRecord{position=path,node=node});
            bool candidate=type==XmlNodeType.Element&&IsUuid(local),scalar=true;
            bool children=type==XmlNodeType.Element&&!reader.IsEmptyElement;
            StringBuilder value=candidate?new StringBuilder():null;
            if(type==XmlNodeType.Element){
                summary.elementCount++;
                cursor.InventoryAttributes(path,depth,records,pages,occurrences,summary);
            }
            cursor.Advance();int i=0;
            while(children&&cursor.AtChild(depth)){
                if(candidate&&scalar){
                    switch(reader.NodeType){
                        case XmlNodeType.Text:case XmlNodeType.CDATA:case XmlNodeType.Whitespace:case XmlNodeType.SignificantWhitespace:
                            value.Append(reader.Value);break;
                        default:scalar=false;value=null;break;
                    }
                }
                InventoryVisit(cursor,path+(++i).ToString(CultureInfo.InvariantCulture)+"/",path,depth+1,records,pages,occurrences,summary,budget,token);
            }
            if(children){
                if(!cursor.Has||reader.NodeType!=XmlNodeType.EndElement||reader.Depth!=depth-1)throw new XmlException("Unexpected end of XML element.");
                cursor.Advance();
            }
            if(candidate&&scalar)AddOccurrence(occurrences,local,name,ns,path,owner,value.ToString(),budget);
        }
        // Exact positional inventory without constructing an XmlDocument.
        // The independent header pass establishes complete cardinality first.
        // Retain only canonical evidence, and optionally omit all node records
        // when B can be reconstructed from A and an exact positional delta.
        public static XmlObservedTree ObserveInventoryCaptured(byte[] bytes,long maxCharacters,int maxNodes,int maxDepth,bool retainRecords,CancellationToken token){
            return ObserveInventoryCore(bytes,maxCharacters,maxNodes,maxDepth,retainRecords,null,token);
        }
        public static XmlObservedTree ObserveInventoryPagedCaptured(byte[] bytes,long maxCharacters,int maxNodes,int maxDepth,bool retainRecords,long maxRetainedBytes,CancellationToken token){
            if(maxNodes>2000000)throw new ArgumentOutOfRangeException("maxNodes");
            return ObserveInventoryCore(bytes,maxCharacters,maxNodes,maxDepth,retainRecords,new XmlRetainedBudget(maxRetainedBytes),token);
        }
        private static XmlObservedTree ObserveInventoryCore(byte[] bytes,long maxCharacters,int maxNodes,int maxDepth,bool retainRecords,XmlRetainedBudget budget,CancellationToken token){
            if(bytes==null||maxCharacters<1||maxNodes<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML observation parameters.");
            var header=ReadDefinitionHeader(bytes,maxCharacters,maxDepth,token);
            var profile=header.Profile;
            if(profile.Nodes>maxNodes)throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed="+profile.Nodes+"; Limit="+maxNodes+"; "+profile.Describe("")+".");
            var summary=new DefinitionInventory{status="ObservedLiteralInventory",rootName=header.RootName,nodeCount=1,
                limitation="UUID-named scalar fields only; declaration/reference candidates by field name and ordinal literal value, not semantic validation or file pairing."};
            var records=retainRecords&&budget==null?new List<XmlInventoryRecord>((int)profile.Nodes):null;
            var pages=retainRecords&&budget!=null?new XmlInventoryPages((int)profile.Nodes,budget):null;
            var root=new XmlObservedNode{nodeType="Document",name="#document",namespaceUri="",value=null};
            if(records!=null)records.Add(new XmlInventoryRecord{position="/",node=root});
            if(pages!=null)pages.Add("/",root);
            var occurrences=new List<UuidOccurrence>();
            var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=maxCharacters};
            using(var stream=new MemoryStream(bytes,false))
            using(var reader=XmlReader.Create(stream,settings)){
                var cursor=new Cursor(reader,maxNodes,maxDepth,token,budget);cursor.Advance();int i=0;
                while(cursor.Has)InventoryVisit(cursor,"/"+(++i).ToString(CultureInfo.InvariantCulture)+"/","/",1,records,pages,occurrences,summary,budget,token);
                summary.commentCount=cursor.Comments.Count;
                if(summary.nodeCount!=profile.Nodes||summary.elementCount!=profile.Elements||summary.attributeCount!=profile.Attributes||summary.commentCount!=profile.Comments)
                    throw new InvalidOperationException("Streaming inventory cardinality invariant failed.");
                XmlStructuralObservation.ResolveUuidOccurrences(occurrences,summary,token);
                cursor.Comments.Sort(delegate(XmlObservedComment a,XmlObservedComment b){return StringComparer.Ordinal.Compare(a.position,b.position);});
                if(records!=null)records.Sort(delegate(XmlInventoryRecord a,XmlInventoryRecord b){return StringComparer.Ordinal.Compare(a.position,b.position);});
                token.ThrowIfCancellationRequested();
                if(pages!=null)pages.Seal(summary.nodeCount,token);
                return new XmlObservedTree{Records=records==null?null:records.ToArray(),Pages=pages,RetainedEstimateBytes=budget==null?0:budget.Used,Comments=cursor.Comments.ToArray(),Inventory=summary};
            }
        }
        public static XmlDocumentComparison Compare(byte[] a,byte[] b,long maxCharacters,int maxNodes,int maxDepth,CancellationToken token){
            return CompareWithBudget(a,b,maxCharacters,maxNodes,maxDepth,Int32.MaxValue,null,token);
        }
        public static XmlDocumentComparison CompareBounded(byte[] a,byte[] b,long maxCharacters,int maxNodes,int maxDepth,int maxDifferences,long maxRetainedBytes,CancellationToken token){
            if(maxNodes>2000000||maxDifferences<0||maxDifferences>1000000)throw new ArgumentOutOfRangeException();
            return CompareWithBudget(a,b,maxCharacters,maxNodes,maxDepth,maxDifferences,new XmlRetainedBudget(maxRetainedBytes),token);
        }
        private static XmlDocumentComparison CompareWithBudget(byte[] a,byte[] b,long maxCharacters,int maxNodes,int maxDepth,int maxDifferences,XmlRetainedBudget budget,CancellationToken token){
            try{return CompareCore(a,b,maxCharacters,maxNodes,maxDepth,maxDifferences,budget,token);}
            catch(InvalidOperationException ex){
                if(!ex.Message.StartsWith("MaxXmlNodes: XML structure limit exceeded",StringComparison.Ordinal))throw;
                // Count over the already verified bytes, with the same secure
                // parser and no allocation of structural records or paths.
                var pa=Profile(a,maxCharacters,maxDepth,token);
                var pb=Object.ReferenceEquals(a,b)?pa:Profile(b,maxCharacters,maxDepth,token);
                if(pa.Nodes<=maxNodes&&pb.Nodes<=maxNodes)throw;
                throw new InvalidOperationException("MaxXmlNodes: XML structure limit exceeded. Observed="+Math.Max(pa.Nodes,pb.Nodes)+
                    "; Limit="+maxNodes+"; "+pa.Describe("A")+"; "+pb.Describe("B")+"; BlockingSide="+
                    (pa.Nodes>maxNodes?(pb.Nodes>maxNodes?"A/B":"A"):"B")+".");
            }
        }
        private static XmlDocumentComparison CompareCore(byte[] a,byte[] b,long maxCharacters,int maxNodes,int maxDepth,int maxDifferences,XmlRetainedBudget budget,CancellationToken token){
            if(a==null||b==null||maxCharacters<1||maxNodes<1||maxDepth<0||maxDepth>128)throw new ArgumentException("Invalid XML observation parameters.");
            token.ThrowIfCancellationRequested();
            var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=maxCharacters};
            using(var sa=new MemoryStream(a,false))
            using(var sb=new MemoryStream(b,false))
            using(var ra=XmlReader.Create(sa,settings))
            using(var rb=XmlReader.Create(sb,settings)){
                var x=new Cursor(ra,maxNodes,maxDepth,token,budget);var y=new Cursor(rb,maxNodes,maxDepth,token,budget);
                var result=new List<XmlObservedDifference>();x.Advance();y.Advance();int i=0;
                while(x.Has||y.Has)Visit(x,y,x.Has,y.Has,"/"+(++i).ToString(CultureInfo.InvariantCulture)+"/",1,result,maxDifferences,budget,token);
                result.Sort(delegate(XmlObservedDifference u,XmlObservedDifference v){return StringComparer.Ordinal.Compare(u.position,v.position);});
                Comparison<XmlObservedComment> order=delegate(XmlObservedComment u,XmlObservedComment v){return StringComparer.Ordinal.Compare(u.position,v.position);};
                x.Comments.Sort(order);y.Comments.Sort(order);token.ThrowIfCancellationRequested();
                return new XmlDocumentComparison{Differences=result.ToArray(),CommentsA=x.Comments.ToArray(),CommentsB=y.Comments.ToArray(),RetainedEstimateBytes=budget==null?0:budget.Used};
            }
        }
    }
}
