# Issue #4 — base experimental do Comparador de Repositórios

Estado: início da Onda 01, não disponível para homologação. Baseline de origem c955280ebe91fce58e6adc2cd7896aad73c5fe3c. Somente feat/comparador-repositorios.

## Contratos e isolamento

O leitor compartilhado de Definitions oferece Read-BcDefinitionPackage (aceita Archive já aberto), Copy-BcEntryToMemory, Test-BcInternalPath, Get-BcPackageEntry, Read-BcDefinitionXmlEntry e Read-BcComplementaryBytes. O motor de utilização conserva perfil legado de XML e histórico DefaultValue; endpoints conserva 32 MiB e Product estrito. O comparador não deve aplicar EMC nem regras de utilização. O histórico Editor/History.log é comprovado; a nomenclatura/formato de comentários externos ainda não foi comprovada em amostras reais. Não alterar o leitor até demonstrar necessidade; preferir extensão aditiva para leitura limitada sobre a mesma instância de Archive.

## Experimento executável

runtime/ExactText.cs implementa um candidato nativo .NET de diff por linhas com LCS exata, prefixo/sufixo comuns, comparação ordinal e reconstrução de ambos os lados. Linha inclui terminador CRLF/LF/CR original, sem linha fictícia após terminador final. O resultado Complete significa apenas reconstrução do par textual fornecido, não comparação integral de arquivos/repositórios. Empates determinísticos favorecem remoção na matriz, sem alegação de identidade semântica. Matriz limitada (máximo configurável de 16 milhões de células, cerca de 64 MB apenas para inteiros); limite excedido resulta Inconclusive sem script parcial. O custo quadrático em regiões divergentes torna obrigatório avaliar Myers ou outra alternativa escalável; este código é baseline para medir precisão e desempenho, não decisão definitiva.

Decodificação estrita UTF-8, UTF-16/32 com BOM; UTF-8 sem BOM é política explícita, não prova de codificação. Verifica round-trip dos bytes sem BOM e rejeita controles não suportados. Ainda falta política de declaração XML/codepages autorizadas, diagnóstico de codificação, reconhecimento explícito de .skye e detecção de natureza textual no consumidor. Hash, BOM, representação e texto são dimensões separadas. Não há CLI operacional nem acesso a A/B nesta etapa.

## Políticas a certificar

Identidade ordinal por caminho relativo completo; colisões case-insensitive e diferenças de grafia devem permanecer explícitas até validação da semântica do volume Windows. Ausência só sob cobertura comprovada. Não seguir reparse points, validar ancestrais, rejeitar sobreposição insegura de escrita, tratar concorrência como limitação observável. Capturar hash e diff do mesmo conteúdo. Não declarar snapshot atômico. Arquivos auxiliares segmentados vs SQLite: medir memória, disco e consultas com massa sintética antes da escolha. WPF nativo vs híbrido e provisionamento portátil continuam candidatos, sem dependência externa adotada.

## Validação

Test-ExactText.ps1 contém casos conhecidos e 500 casos pseudoaleatórios de reconstrução, limites e codificações. Rodar em Windows PowerShell 5.1 e 7; regressão do leitor/mocks separada. Nenhum teste de runtime ou benchmark executado na sessão de autoria; não confundir presença de testes com aprovação.

## Segunda etapa experimental da base

ReadOnlyFiles.cs implementa descoberta incremental read-only, pastas vazias e ocultos, limites e diagnóstico de reparse points (inclusive ancestrais), captura opcional limitada e SHA-256 streaming dos mesmos bytes. Não há gravação pelo componente. A política provisória limita a caminhos de unidade local Windows; UNC, caminhos de dispositivo, ADS e segmentos ambíguos são rejeitados. Alias de volume, nomes 8.3, validação por handle, corridas maliciosas e revalidação final ainda exigem trabalho. Limites e memória são experimentais. A lista textual inclui .skye explicitamente, sem depender de extensão genérica.

Pairing.cs fornece planejamento nominal provisório e evidência por par, com colisões de caixa e descendentes ambíguos, conflitos de tipo, ausência não afirmada com inventário parcial, SHA-256 de ambos os lados e diff externo .skye. Não publica resultado consolidado: a política de ausência e estabilidade precisa de revalidação final. ZIP divergente ainda não recebe classificação interna; arquivos não identificados como texto ficam somente com evidência binária. A etapa de produção deve resolver política de codificação, identificação de textos sem extensão, limites por execução, leitura segura por handle, cancelamento, persistência e todos os critérios restantes. Test-Pairing.ps1 e Test-ReadOnlyFiles.ps1 acrescentam fixtures; consultar CI do HEAD para o resultado efetivo.

## Revisão arquitetural posterior

Consultar [arquitetura modular e GRT](comparador-repositorios-arquitetura.md) para as decisões vigentes. As descrições de Pairing.cs e identificação textual acima representam o protótipo anterior à separação de responsabilidades. O arquivo .skye esperado fica na raiz; suporte genérico continua. O novo GRT planeja o uso de recursos portáteis locais, ainda sem provisionamento/ativação certificados.

## Onda 9 — quarto lote: continuidade SST, precisão e apresentação

O gate corretivo 49665140095 do SHA 933eea61277f074d77c5819169f257cdb14a54dd passou nos três jobs obrigatórios (5.1, 7 e Portal); benchmarks longos foram dispensados. O quarto lote candidato estende SST BIFF8 com Continue e mudanças de compressão durante caracteres, valida marcadores DIFAT, limite do diretório e tamanho v4; inclui fixture XLS gerada pelo LibreOffice Calc 25.2.3.2 (dados artificiais, hash fixo), mini FAT e ciclo inválido. XLSX projeta atributos de linhas/colunas e XF direto aplicado, além do índice e da tabela literal. Não resolve dependências indiretas de estilos, comentários modernos, fórmulas compartilhadas/matriciais ou cache textual BIFF. A aba Planilhas filtra condição junto à pesquisa e planilha, sem alterar evidências. MaxPackageRows abrange também os novos campos; padrões não mudaram. Gate do novo HEAD e validação prática ainda obrigatórios; não há ganho de desempenho medido.

## Onda 9 — lote de preparação da homologação: cobertura e precisão

Gate 49667737967 aprovado no SHA 8e2f567a87a455eea965375dc732d55607d5b723 (5.1, 7 e Portal). Novo lote: XML válido de histórico sem Entry mantém PartialKnownFields com XML literal integral; parse, decodificação e limites continuam bloqueantes. XLS BIFF8 projeta cache de fórmula textual/booleano/erro/vazio e registros literais de grupos compartilhados/matriciais sem expandir fórmulas. XLSX verifica endereços no grid, acrescenta hashes de registros explicitamente referenciados pelo XF (font/fill/border/base XF e numFmt), sem inferir renderização, e XML literal de comentários modernos via relacionamento interno. Hashes de partes e diferença binária permanecem independentes. Testes direcionados incluem cache/grupos BIFF, ausência de cache, referências de estilo com índice igual, fórmulas, shared/inline strings, propriedades de linhas/colunas, comentários clássicos/modernos, endereço inválido e XLS/XLSX dentro de ZIP. MaxPackageRows continua limitando campos de cada lado e diferenças; defaults preservados. Não há interpretação de tema, rich text, identidade de autores modernos, expansão de fórmulas, nem certificação de todas as variantes CFB/DIFAT. Novo gate obrigatório antes de liberar homologação prática controlada; homologação integral depende de aceite do operador e amostra real.
