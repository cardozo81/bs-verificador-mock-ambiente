# Shared native compiler reference policy for development, CI and pinned builds.
# PowerShell 7 supplies its own reference assembly set; do not override it.
function Get-BcRuntimeCompilerOptions {
    if($PSVersionTable.PSEdition -ceq 'Desktop'){
        return @{ReferencedAssemblies=@('System.dll','System.Core.dll','System.Xml.dll')}
    }
    return @{}
}
