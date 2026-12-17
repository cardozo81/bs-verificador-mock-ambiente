@{
    MaxEntries = 100000
    MaxCaptureBytes = 67108864      # maximum 256 MiB
    MaxLines = 250000              # maximum 1000000
    MaxCells = 8000000             # maximum 32000000
    # Independent analysis budgets; bytes are binary units (1 MiB = 1048576).
    # Defaults below are effective without a local config. Increase only a diagnosed limit.
    MaxNestedZipDepth = 3            # nested ZIP levels below the root, maximum 6
    MaxZipEntries = 2000            # maximum 10000 cumulative members per side
    MaxZipEntryBytes = 67108864      # maximum 256 MiB per member
    MaxZipTotalBytes = 268435456     # maximum 1 GiB cumulative expanded bytes per side (includes OPC XML rereads)
    MaxXmlBytes = 67108864           # maximum 256 MiB per XML/history
    MaxXmlCharacters = 67108864      # maximum 134217728 characters
    # Optional: history streaming only; absent inherits MaxXmlCharacters. DOM fallback keeps the smaller budget.
    # MaxHistoryXmlCharacters = 268435456 # maximum 268435456 characters
    MaxXmlNodes = 250000             # maximum 1000000 structural nodes
    MaxHistoryRecords = 50000        # maximum 100000 per side
    MaxPackageRows = 400000          # maximum 1000000 internal diff rows; also workbook fields per side (including row/column, applied XF and explicit style references) and differences
    # Upper bound, adapted to CPU/free physical RAM. 1 forces sequential.
    MaxWorkers = 4
    # Coordinator is the conservative default. Workers is an optional measured alternative.
    SerializationMode = 'Coordinator'
    # Optional isolated ZIP producer: requires pinned runtime and temporary workspace.
    # InProcess remains the default; IsolatedZip isolates every paired ZIP.
    # RetryZip keeps normal ZIP processing and retries once in a fresh child on managed OOM.
    IsolationMode = 'InProcess'
    # Independent budget for all exported JSON/HTML/CSV, after expansion.
    MaxExportBytes = 1073741824    # 1 GiB default, up to 8 GiB
    # Dense Zip563 CI needed ~1.19 GiB expanded despite ~54 MiB compressed.
    # For a similarly dense voluntary export, 4294967296 (4 GiB) is a tested budget, not a requirement for comparison.
    MaxExportEntries = 100000     # up to 1000000 generated ZIP entries
    # Optional; absent keeps 64 MiB RAM or 1 GiB physical temporary file.
    # TemporaryFile compresses large evidence records losslessly when smaller.
    # MaxEvidenceBytes = 1073741824 # disk mode; RAM requires <= 268435456
}
