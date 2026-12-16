# Comparador de Repositórios — fundamentos e contratos

O comparador é um módulo independente da Auditoria de Mocks. O contrato é comparação nominal de dois diretórios locais, sem modificar fontes, executar conteúdo ou inferir precedência.

- Identidade: caminho relativo integral e ordinal; exclusivos somente com cobertura estabelecida.
- Integridade: bytes e SHA-256 observados na execução atual; revalidação, sem snapshot atômico.
- Evidência: ExactText.cs é o algoritmo oficial; texto original, terminadores, encoding e reconstrução preservados. Limites resultam em diagnóstico, não igualdade inferida.
- Definitions: leitor compartilhado seguro, identidade física e lógica separadas, XML original e estrutura, histórico e comentários reconhecidos. Sem regras negociais EMC ou de utilização.
- Excel: evidência binária e projeção especializada limitada de XLS/XLSX; conteúdo, cache, estrutura e pendências separados, sem recálculo.
- Persistência: uma sessão vigente, RAM ou arquivo temporário protegido, nenhum cache entre comparações.
- Interface e exportação: WPF e HTML offline consomem evidência capturada; ZIP com manifesto verificável e TXT voluntário. A/B permanecem intactos.

A [arquitetura vigente](comparador-repositorios-arquitetura.md) detalha componentes, cobertura, quotas e decisões de recursos. Consulte o [roteiro de homologação](../ferramentas/comparador-repositorios/roteiro-homologacao.md) e a [matriz de aceite](../ferramentas/comparador-repositorios/criterios-aceite.md). A evolução histórica e os resultados de cada entrega são registrados na Issue #4; versões anteriores continuam no histórico Git.
