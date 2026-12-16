@{
    MaxEntries = 100000
    MaxCaptureBytes = 33554432
    MaxLines = 100000
    MaxCells = 4000000
    # Independent analysis budgets; bytes are binary units (1 MiB = 1048576).
    # Defaults unchanged; increase only a limit identified in diagnostics.
    # Real homologation profile (only replace the corresponding existing keys if needed):
    # MaxLines = 250000; MaxCells = 8000000; MaxXmlNodes = 250000; MaxHistoryRecords = 50000
    # These are starting values, not guarantees. MaxPackageRows may also require adjustment.
    MaxNestedZipDepth = 3            # nested ZIP levels below the root, maximum 6
    MaxZipEntries = 2000            # maximum 10000 cumulative members per side
    MaxZipEntryBytes = 33554432      # maximum 128 MiB per member
    MaxZipTotalBytes = 134217728     # maximum 512 MiB cumulative expanded bytes per side (includes OPC XML rereads)
    MaxXmlBytes = 33554432           # maximum 128 MiB per XML/history
    MaxXmlCharacters = 33554432      # maximum 67108864 characters
    MaxXmlNodes = 100000             # maximum 500000 structural nodes
    MaxHistoryRecords = 20000        # maximum 100000 per side
    MaxPackageRows = 200000          # maximum 1000000 internal diff rows; also workbook fields per side (including row/column, applied XF and explicit style references) and differences
    # Upper bound, adapted to CPU/free physical RAM. 1 forces sequential.
    MaxWorkers = 4
    # Coordinator is the conservative default. Workers is an optional measured alternative.
    SerializationMode = 'Coordinator'
    # Independent budget for all exported JSON/HTML/CSV, after expansion.
    MaxExportBytes = 1073741824    # 1 GiB default, up to 8 GiB
    # Dense Zip563 CI needed ~1.19 GiB expanded despite ~54 MiB compressed.
    # For a similarly dense voluntary export, 4294967296 (4 GiB) is a tested budget, not a requirement for comparison.
    MaxExportEntries = 100000     # up to 1000000 generated ZIP entries
    # Optional; absent keeps 64 MiB RAM or 1 GiB physical temporary file.
    # TemporaryFile compresses large evidence records losslessly when smaller.
    # MaxEvidenceBytes = 1073741824 # disk mode; RAM requires <= 268435456
}
