@{
    environments = @{
        DEV = @{
            baseDirectory = 'C:\Skye\DEV'
            definitions = @('definition')
            resources = @('resources')
        }
        UAT = @{
            baseDirectory = 'D:\Skye\UAT'
            definitions = @('definition\Product', 'definition\Generic')
            resources = @('E:\Resources\UAT')
        }
        SIT = @{ baseDirectory = 'C:\Skye\SIT'; definitions = @('definition'); resources = @('resources') }
        HF = @{ baseDirectory = 'C:\Skye\HF'; definitions = @('definition'); resources = @('resources') }
        OUTRO = @{ definitions = @('F:\Skye\definition') }
    }
}
