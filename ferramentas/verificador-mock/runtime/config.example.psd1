@{
    attributeName = 'Mock'
    # Identificador literal de nomenclatura do motor de endpoints (independente de attributeName).
    mockIdentifier = 'mock'
    # Opcional: teto do Editor/History.log em MiB descomprimidos (1 a 512). Padrao: 128.
    # O parametro -HistoryMaxMiB prevalece nesta execucao; nao altera outros limites.
    historyMaxMiB = 128
    # Opcional: substitui integralmente definitions do ambiente, sem alterar o inventario.
    # directoryOverrides = @{ UAT = @{ definitions = @('D:\Auditorias\UAT\definitions') } }
}
