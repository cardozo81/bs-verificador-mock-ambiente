Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $PSScriptRoot '..\..\..\..\..\compartilhado\definitions\leitor-definition.ps1')
. (Join-Path $PSScriptRoot 'motor.ps1')
. (Join-Path $PSScriptRoot '..\..\descoberta.ps1')
. (Join-Path $PSScriptRoot '..\..\..\..\..\compartilhado\configuracao\caminhos.ps1')

function Invoke-MockEndpointAudit {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$EnvironmentName,[Parameter(Mandatory)][string[]]$Directories,[string]$MockIdentifier='Mock')
    if ([string]::IsNullOrWhiteSpace($MockIdentifier)) { throw 'mockIdentifier must not be empty.' }
    $start=[DateTimeOffset]::Now
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $roots=@(foreach ($directory in $Directories) {
        if (-not (Test-AbsoluteWindowsPath $directory)) { throw "Expected absolute directory: $directory" }
        [IO.Path]::GetFullPath($directory)
    })
    $discovered=Get-AuditDirectories -Roots $roots -Recursive
    $warnings=@($discovered.Warnings)
    $errors=@()
    $folders=@()
    $definitions=@()
    $zipCount=0
    $analyzedDirectories=0
    foreach ($root in $roots) {
        if (Test-EndpointApiDirectory $root) { $warnings += "Limited scope: root inside API; siblings outside root are not checked: $root" }
    }
    foreach ($directory in $discovered.Paths) {
        $folder=[ordered]@{ path=$directory; definitions=@(); error='' }
        try {
            if ($discovered.Errors.ContainsKey($directory)) { throw $discovered.Errors[$directory] }
            $files=@(Get-ChildItem -LiteralPath $directory -File -Force -ErrorAction Stop | Where-Object { $_.Extension -ieq '.zip' } | Sort-Object FullName)
            $analyzedDirectories++
            $zipCount += $files.Count
            foreach ($file in $files) {
                if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    $errors += [ordered]@{ path=$file.FullName; message='ZIP reparse point skipped.' }
                    continue
                }
                $definition=Get-EndpointDefinitionResult $file.FullName $MockIdentifier
                $folder.definitions += $definition
                $definitions += $definition
                if ($definition.error) { $errors += [ordered]@{ path=$file.FullName; message=$definition.error } }
            }
        } catch {
            $folder.error=$_.Exception.Message
            $errors += [ordered]@{ path=$directory; message=$folder.error }
        }
        $folders += $folder
    }
    $endpoints=@(foreach ($definition in $definitions) { foreach ($endpoint in $definition.endpoints) { $endpoint } })
    $findings=@(foreach ($definition in $definitions) { foreach ($finding in $definition.findings) { $finding }; foreach ($endpoint in $definition.endpoints) { foreach ($finding in $endpoint.findings) { $finding } } })
    $partial=($errors.Count -gt 0 -or @($definitions | Where-Object { $_.status -eq 'Parcial' }).Count -gt 0)
    $status=if ($partial) { 'Parcial' } elseif ($endpoints.Count -eq 0) { 'SemDados' } else { 'Concluido' }
    $timer.Stop()
    [ordered]@{
        contractVersion=1; engine='endpoints'; scope='Endpoints'; environment=$EnvironmentName; mockIdentifier=$MockIdentifier
        executionStatus=$status; discovery='Recursiva'; start=$start.ToString('o'); finish=([DateTimeOffset]::Now).ToString('o'); duration=$timer.Elapsed.ToString()
        coverage=[ordered]@{ discoveredDirectories=@($discovered.Paths).Count; analyzedDirectories=$analyzedDirectories; partial=$partial; configuredRoots=$roots }
        warnings=$warnings; errors=$errors; directoryErrors=@($folders | Where-Object { $_.error }).Count; folders=$folders
        counts=[ordered]@{
            zipsFound=$zipCount; definitionsRead=@($definitions | Where-Object { $_.read }).Count
            apisIdentified=@($definitions | Where-Object { $_.modelType -ieq 'api' }).Count
            eligibleDefinitions=@($definitions | Where-Object { $_.eligible }).Count
            nonEligibleDefinitions=@($definitions | Where-Object { $_.read -and -not $_.eligible }).Count
            auditedDefinitions=@($definitions | Where-Object { $_.eligible -and $_.endpoints.Count -gt 0 }).Count
            conventionalApis=@($definitions | Where-Object { $_.purpose -eq 'ApiConvencional' }).Count
            declaredMocks=@($definitions | Where-Object { $_.purpose -eq 'MockDeclarado' }).Count
            possibleInconsistencies=@($definitions | Where-Object { $_.purpose -eq 'PossivelInconsistencia' }).Count
            undeterminedPurpose=@($definitions | Where-Object { $_.purpose -eq 'Indeterminada' }).Count
            notApplicablePurpose=@($definitions | Where-Object { $_.purpose -eq 'NaoAplicavel' }).Count
            mockEndpoints=@($endpoints | Where-Object { $_.mockRulesApplicable }).Count
            notApplicableEndpoints=@($endpoints | Where-Object { $_.classification -eq 'NaoAplicavel' }).Count
            structuralDiagnostics=@(foreach ($definition in $definitions) { foreach ($warning in $definition.warnings) { if ($warning -like 'EMC-008:*') { $warning } } }).Count
            endpointsAnalyzed=$endpoints.Count
            endpointsFound=$endpoints.Count
            commentCritical=@($endpoints | Where-Object { $_.commentClassification -eq 'Critico' }).Count
            commentMinor=@($endpoints | Where-Object { $_.commentClassification -eq 'DesvioLeve' }).Count
            commentUnknown=@($endpoints | Where-Object { $_.commentClassification -eq 'Indeterminado' }).Count
            commentAdherent=@($endpoints | Where-Object { $_.commentClassification -eq 'Aderente' }).Count
            commentNotApplicable=@($endpoints | Where-Object { $_.commentClassification -eq 'NaoAplicavel' }).Count
            mockCritical=@($endpoints | Where-Object { $_.mockClassification -eq 'Critico' }).Count
            mockMinor=@($endpoints | Where-Object { $_.mockClassification -eq 'DesvioLeve' }).Count
            mockUnknown=@($endpoints | Where-Object { $_.mockClassification -eq 'Indeterminado' }).Count
            mockAdherent=@($endpoints | Where-Object { $_.mockClassification -eq 'Aderente' }).Count
            mockNotApplicable=@($endpoints | Where-Object { $_.mockClassification -eq 'NaoAplicavel' }).Count
            adherentEndpoints=@($endpoints | Where-Object { $_.classification -eq 'Aderente' }).Count
            minorEndpoints=@($endpoints | Where-Object { $_.classification -eq 'DesvioLeve' }).Count
            criticalEndpoints=@($endpoints | Where-Object { $_.classification -eq 'Critico' }).Count
            undeterminedEndpoints=@($endpoints | Where-Object { $_.classification -eq 'Indeterminado' }).Count
            minorFindings=@($findings | Where-Object { $_.classification -eq 'DesvioLeve' }).Count
            criticalFindings=@($findings | Where-Object { $_.classification -eq 'Critico' }).Count
            scopeErrors=@($findings | Where-Object { $_.rule -eq 'EMC-007' }).Count
            readErrors=@($definitions | Where-Object { $_.error }).Count + ($zipCount-$definitions.Count)
        }
    }
}
