[CmdletBinding()]
param()
Start-Process -FilePath (Join-Path $PSScriptRoot 'index.html')
