# Candidate for capacity homologation, not a RAM or completion guarantee.
# Use temporary-file storage outside both repositories. Start with 4 workers.
# Keep the local config.psd1; copy only after review and a successful gate.
@{
    MaxEntries = 100000
    MaxCaptureBytes = 134217728
    MaxLines = 1000000
    MaxCells = 32000000
    MaxNestedZipDepth = 6
    MaxZipEntries = 10000
    MaxZipEntryBytes = 268435456
    MaxZipTotalBytes = 1073741824
    MaxXmlBytes = 268435456
    MaxXmlCharacters = 134217728
    MaxHistoryXmlCharacters = 268435456
    MaxXmlNodes = 1000000
    MaxHistoryRecords = 100000
    MaxPackageRows = 1000000
    MaxWorkers = 4
    SerializationMode = 'Workers'
    IsolationMode = 'InProcess'
    MaxEvidenceBytes = 8589934592
    MaxExportBytes = 8589934592
    MaxExportEntries = 1000000
}
