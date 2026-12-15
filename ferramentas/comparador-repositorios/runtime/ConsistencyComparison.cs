// Pure metadata observation comparison; not an atomic snapshot guarantee.
using System;
namespace CentralBC.Comparator {
    public static class ConsistencyComparison {
        public static bool SameMetadata(InventoryEntry a,InventoryEntry b) {
            return a!=null && b!=null && a.Kind==b.Kind && a.Size==b.Size && a.Attributes==b.Attributes &&
                a.LastWriteUtc==b.LastWriteUtc && a.CreationUtc==b.CreationUtc;
        }
    }
}
