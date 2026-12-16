# Referências do manual

Material organizacional de referência, versão de 26/11/2026, utilizado para os passos de configuração e controles. Capturas e nomes internos não foram incorporados ao repositório público. As ilustrações HTML são diagramas representativos: root / Properties, Text-id, String, Hidden field, Default value vazio/ALL/1, Service > URL e seus três trechos, conforme imagens fornecidas. O controle operacional foi generalizado; confirmar o fluxo interno vigente. Não publicar capturas reais sem revisão/autorização.

Para as regras verificadas: docs/business-rules.md e motor.ps1. O manual usa 0/1/ALL como convenção, não como conjunto completo aceito pelo motor. A expressão do material continha a grafia rawVaue; o motor exige rawValue. O resultado esperado no BC requer teste funcional. Nenhuma afirmação de validação em runtime foi feita.

## Referências públicas complementares (consultadas em 09/12/2026)

- https://wiremock.org/docs/stubbing/ — respostas simuladas; conceito complementar, sem dependência.
- https://wiremock.org/docs/request-matching/ — correspondência de requisições; não define sintaxe do BC.
- https://www.w3.org/WAI/WCAG22/Understanding/content-on-hover-or-focus.html — referência de acessibilidade; não certifica conformidade integral.
- https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/import-powershelldatafile — importação de dados PSD1.

## Sintaxe preservada

O modelo parametrizado do arquivo mock.html, fornecido junto às imagens, foi reintegrado ao manual. O Word apresenta rawVaue na primeira referência; o HTML de referência já usa rawValue nas duas. A expressão original é preservada em múltiplas linhas como no HTML de referência, com variante em uma linha para cópia, mantendo os três identificadores brick_definition, endpoint_mock e endpoint_original e a condição inicial 0. Exemplos concretos são adicionais e não substituem o modelo original.
 A tabela contextual explica cada operador, referência, literal, ramo, resolvedor e delimitador. A captura real não permite ler integralmente o ramo original; sua chave não foi inferida.

A legenda distingue termos nativos, identificadores substituíveis e nomes descritivos em português. Mock = nome_atributo_mock (nome padrão do atributo de controle); endpoint_original = endpoint_destino (nome da variável no YAML de properties que fornece o valor associado ao endpoint real). As legendas não substituem os tokens nativos. A URL de mock e as propriedades de destino devem ser conferidas no ambiente autorizado.

Os exemplos didáticos usam endpoint_simulado (rota mockada) e endpoint_destino (nome da variável no YAML de properties associada ao destino real), alinhados às legendas. O comando original permanece intacto.

Esclarecimento do responsável: o argumento entre colchetes no segundo SkyeConfigurationProperty é o nome da variável definida no arquivo YAML de properties; não é a URL nem o valor da variável. A composição com Basic ocorre sobre os valores resolvidos. Não foi fornecida a estrutura integral do YAML; não inventar chaves de agrupamento, valores ou caminhos de arquivo.

## Padrão técnico aprovado

A seção [Padrão aprovado do manual](index.html#padrao-aprovado) e as [regras de negócio](../../docs/business-rules.md#padrão-técnico-aprovado--evolução-da-auditoria-de-mocks) consolidam D07, D10 e D22 da revisão de 15/12/2026: inteiros lexicais não negativos, ALL literal, ordem do IF e comentários com múltiplos blocos JSON/JSONC e valores Skye reconhecidos. Os exemplos de configuração operacional anteriores permanecem orientativos, sem acrescentar critérios de auditoria. A auditoria aplica o validador lexical e a ordem do IF. O classificador de comentários existe, mas a estrutura de armazenamento precisa de evidência para associá-los aos HTTPInvokers; até lá, os comentários de invokers relacionados são indeterminados. Formas Skye não reconhecidas não são executadas.

O diagnóstico local `runtime/diagnosticar-comentario.ps1` compara duas exportações controladas com marcador sintético e informa apenas candidatos e metadados estruturais. A evidência de associação ainda precisa ser confirmada; não trate um resultado candidato como prova da propriedade de comentário.

A seção [Explorar os comentários no relatório](index.html#explorar-comentarios) descreve os filtros por classificação, indicadores, badges, linhas numeradas, pesquisa integral, paginação, cópia e navegação por bloco. A interface usa o intervalo do motor para destacar o bloco completo; não afirma conhecer a posição exata de um erro sintático nem substitui a comprovação da origem real.

O [layout de consulta](index.html#layout-consulta) apresenta o nome divergente como desvio leve explícito, filtros principais e complementares, tags removíveis e quantidades de atributos exibidos/total, mantendo o histórico exclusivo do Default value. O controle Comentário original informa a classificação na própria linha expansível.


A associação estrutural de comentários é genérica: o elemento XML de origem possui filho direto UUID, relacionado ao atributo Uuid de Comments/Comment em Editor/Comments.xml; o texto vem de Content. Não depende do nome, modelType, tipo de Definition ou tipo de atributo. O índice é criado uma vez por ZIP aberto, com leitura segura de até 32 MiB descomprimidos e DTD proibida. UUID duplicado, ausente ou inválido, registro duplicado, arquivo ausente/ilegível/ambíguo ou esquema não comprovado não permitem presumir ausência; somente índice completo e UUID único sem registro correspondente caracterizam comentário ausente. Conteúdo presente vazio é distinguido de ausência. A validação JSON de mock é independente da associação; comentário comprovado pode ser exibido mesmo quando a regra não se aplica, inclusive no atributo de controle. Os dois atalhos Comentários críticos usam a mesma aparência dos demais botões de filtro; a severidade permanece nas tags de resultado.
