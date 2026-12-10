# Contrato estrutural v1 — implementação inicial

Componente interno em `compartilhado/definitions/leitor-definition.ps1`, sem regras de auditoria. Read-BcDefinitionPackage retorna source, package (inventário e XML principal), definition (metadados literais), document e diagnostics. Get-BcDefinitionNodes consulta XPath sob demanda, preservando elementos, atributos, hierarquia e referências originais; não interpreta semântica desconhecida. Read-BcComplementaryBytes lê uma entrada exata sob demanda, com limite efetivo de bytes; ausência retorna null, ambiguidades geram erro. Não extrai ao disco. O documento interno não deve ser serializado no HTML.

A seleção do XML mantém o padrão Definition_*.xml na raiz. DTD proibido, resolver nulo, limite padrão de 32 MiB e de caracteres. Os parâmetros do leitor permitem futura política compatível com o consumidor legado; limites efetivos de descompressão do XML e diagnóstico de caminhos ainda devem ser revisados antes da integração. Os chamadores continuam responsáveis pela autorização da raiz e proteção de reparse points. Sem cache persistente.

Estado: infraestrutura inicial, não integrada nem certificada. A política de identidade e elegibilidade será aplicada na Onda 02.
