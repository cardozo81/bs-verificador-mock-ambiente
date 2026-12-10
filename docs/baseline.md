# Baseline estática da migração

Referência: f088e18861d5c25d94ea2291c1854aa6d5893e6b. O motor foi extraído do trecho entre Get-HtmlEncoded e o bloco principal try, sem alterar as funções. O layout da antiga V2 foi movido; somente a resolução do template mudou naquela migração. Nenhuma execução PowerShell ou BC foi realizada neste ambiente. Comparar fixtures e payloads com o commit acima antes de aprovar a migração.

Invariantes: root Product com nome ordinal igual ao ZIP; atributo único na root, ocorrências internas críticas; valor vazio inativo e não vazio ativo (mesmo inválido); ALL maiúsculo e número não negativo; validação IF restrita aos relacionados; histórico auxiliar; relatório primário único; exit code 0 não certifica ausência de críticos. Ver docs/business-rules.md.

A configuração de caminhos nova usa PSD1 literal; o JSON antigo é lido somente via entrada legada. Não editar relatórios antigos. Os arquivos locais foram retirados do tracking desta branch; faça backup antes da atualização. O histórico Git não foi reescrito.

## Fase 2

Origem 72fd9690e0bebbcea3b51d11ba613c0b9d732ca8; main c3c07cdf28be22a37917abcbb0412b3381f98a1c. Blobs protegidos: utilizacao/motor.ps1 afdcf3863eeb5295d8e57e574dcecd331e36990b; utilizacao/auditoria.ps1 c8597ece94f4dcfd3213cafc88c5bcd11404286f. Desenvolvimento exclusivo em estudo/auditoria-configuracao-endpoints-mock. CI do motor independente aprovada em 48536704770; integração e relatório aprovados no workflow 48537952417 (commit d404d80cfa7be1ee00e152f380d35d7584096f1f), com os três jobs concluídos com sucesso. Esta evidência não certifica commits posteriores.
