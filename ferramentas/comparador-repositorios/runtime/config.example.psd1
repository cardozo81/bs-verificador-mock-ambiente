@{
    MaxEntries = 100000
    MaxCaptureBytes = 33554432
    MaxLines = 100000
    MaxCells = 4000000
    # Upper bound, adapted to CPU/free physical RAM. 1 forces sequential.
    MaxWorkers = 4
    # Optional; absent keeps 64 MiB RAM or 1 GiB physical temporary file.
    # TemporaryFile compresses large evidence records losslessly when smaller.
    # MaxEvidenceBytes = 67108864
}
