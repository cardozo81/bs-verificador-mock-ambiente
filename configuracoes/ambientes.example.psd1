@{
    environments = @{
        DEV = @{
            baseDirectory = 'C:\Skye\DEV'
            definitions = @('definitions')
            resources = @('resources')
        }
        UAT = @{
            baseDirectory = 'D:\Skye\UAT'
            definitions = @('definitions\API')
            resources = @('E:\Resources\UAT')
        }
        SIT = @{ baseDirectory = 'C:\Skye\SIT'; definitions = @('definitions'); resources = @('resources') }
        HF = @{ baseDirectory = 'C:\Skye\HF'; definitions = @('definitions'); resources = @('resources') }
        OUTRO = @{ definitions = @('F:\Skye\definitions') }
    }
}
