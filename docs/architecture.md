# Arquitetura e engenharia reversa

## Visão geral

O projeto é um utilitário local, orientado a execução, para Windows. A aplicação é implementada em `runtime/verificar-mock.ps1`, recebe configuração de `runtime/config.json`, lê arquivos ZIP de definitions Skye e produz relatórios HTML independentes por ambiente.

Não há aplicação web, API, serviço residente, banco de dados, pipeline de build ou dependências externas declaradas. O HTML é uma saída estática; a interação de pesquisa e filtros ocorre em JavaScript embutido no próprio relatório.

## Estrutura atual

```text
bs-verificador-mock-ambiente/
├── README.md                           # uso e visão geral para operadores
├── AGENTS.md                           # instruções compartilhadas para agentes
├── CLAUDE.md                           # ponto de entrada das instruções para Claude
├── .gitignore                          # evita versionar relatórios HTML gerados
├── .github/
│   └── copilot-instructions.md         # instruções para GitHub Copilot
├── .claude/
│   └── skills/
│       └── skye-mock-definition-audit/
│           └── SKILL.md                # procedimento especializado de auditoria
├── docs/
│   ├── architecture.md                 # este documento
│   ├── business-rules.md               # regras de negócio derivadas do código
│   └── ai-agent-guide.md               # escopo, restrições e fluxo para agentes
└── runtime/                            # aplicação executável e estado local de execução
    ├── verificar-mock.ps1              # entrada, análise e geração do relatório
    ├── relatorio-v2.ps1                # renderização V2 dos resultados em memória
    ├── relatorio-v2.template.html      # interface V2 autônoma (HTML/CSS/JS)
    ├── config.json                     # configuração local do atributo e ambientes
    └── relatorios/
        └── <AMBIENTE>/
            └── relatorio-mock-*.html   # saída gerada; não é fonte da aplicação
```

O diretório `runtime/` isola os arquivos necessários para executar a aplicação e as saídas geradas. O script resolve `config.json` e `relatorios/` relativamente à sua própria pasta; por isso, os arquivos de runtime e a pasta de relatórios permanecem juntos. Documentação e instruções para agentes ficam na raiz.

## Componentes e responsabilidades

| Componente | Responsabilidade |
|---|---|
| Parâmetros globais | Resolve o diretório do script, `runtime/config.json` e relógios de execução. |
| Validação de valores | Verifica números não negativos, valores de mock permitidos e explicações para valores inválidos. |
| Leitura ZIP/XML | Abre ZIPs em modo leitura, carrega XML com DTD proibido e resolve o atributo/default value. |
| Auditoria de histórico | Consulta `Editor/History.log` apenas para atributos presentes e com valor não vazio. |
| Descoberta de HTTPInvokers | Localiza delegates `HTTPInvokerServiceDelegate`, extrai serviço/brick e determina a relação com o atributo. |
| Análise por ZIP | Valida a definition, agrega erros, status do mock, localização do atributo e HTTPInvokers. |
| Contabilização | Calcula totais por ambiente e diretório a partir dos resultados analisados. |
| Renderização HTML | Gera exclusivamente o HTML V2 a partir dos resultados da análise em memória. |
| Entrada interativa | Valida config, solicita ambiente, varre diretórios, salva relatório, abre navegador e define exit code. |

O motor permanece no script principal. A única camada de apresentação é a V2, isolada em `relatorio-v2.ps1` e `relatorio-v2.template.html`; não há módulos externos ou camadas compiladas.

## Fluxo de dados

```mermaid
flowchart TD
    A[Iniciar runtime/verificar-mock.ps1] --> B[Ler runtime/config.json]
    B --> C[Validar atributo e ambientes]
    C --> D[Selecionar ambiente]
    D --> E[Normalizar e deduplicar diretórios]
    E --> F[Enumerar ZIPs no nível imediato]
    F --> G[Abrir Definition_*.xml]
    G --> H[Validar raiz Product e nome]
    H --> I[Verificar attributeName na raiz e em bricks internas]
    H --> J[Resolver default value]
    H --> K[Descobrir HTTPInvokers e relação com o atributo]
    J --> L[Consultar History.log se o valor não estiver vazio]
    I --> M[Agregar resultado da definition]
    K --> M
    L --> M
    M --> N[Contabilizar e renderizar HTML]
    N --> O[Salvar relatório V2 em runtime/relatorios/<AMBIENTE>/]
    O --> P[Abrir relatório V2 no navegador]
```

## Entradas, saídas e limites

### Entradas

- `runtime/config.json`, UTF-8, com `attributeName` e um objeto `environments`.
- Para o ambiente selecionado, uma lista de diretórios absolutos.
- Arquivos `.zip` diretamente dentro desses diretórios; não há busca recursiva.
- Cada ZIP precisa conter exatamente uma `Definition_*.xml` na raiz.
- XML da definition e, opcionalmente, `Editor/History.log`.

### Saídas

- Um HTML V2 por execução em `runtime/relatorios/<AMBIENTE>/`, com nome `relatorio-mock-<AMBIENTE>-<data-hora>-v2.html` (sufixo numérico em caso de colisão). É aberto automaticamente, sem sobrescrever relatórios anteriores.
- Saída e avisos no PowerShell.
- Exit code `0` para término sem erros de leitura/diretório, `1` para falhas fatais de configuração/execução e `2` para erros de leitura/diretório coletados durante a varredura.

O exit code atual não representa todos os erros de configuração apresentados no HTML: erros críticos de HTTPInvoker e localização do atributo fora da root são contabilizados/renderizados, mas não fazem parte do cálculo final de `$hasErrors`. Não interprete exit code `0` como prova de que todas as definições estão aderentes.

## Tecnologias e compatibilidade

- Windows PowerShell 5.1 ou PowerShell 7+.
- .NET `System.IO.Compression` para ZIP.
- `System.Xml` para XML; o parser proíbe DTD e desativa resolução externa.
- HTML/CSS/JavaScript gerados pelo próprio PowerShell.
- Sem módulos ou pacotes de terceiros instalados pelo projeto.

## Pontos de extensão e acoplamento

- `runtime/verificar-mock.ps1` contém as regras e o processamento; a V2, única apresentação, usa os resultados já coletados por meio de `runtime/relatorio-v2.ps1` e `runtime/relatorio-v2.template.html`. Mudanças devem ser pequenas e localizadas.
- O nome do produto raiz deriva do nome do ZIP e participa da validação XML e da identificação da referência `<produto>.<attributeName>->`.
- O script, `config.json` e `relatorios/` dependem de permanecerem juntos em `runtime/`; mover apenas um deles quebra os caminhos relativos.
- `runtime/relatorios/` é saída de execução, não entrada nem fonte de verdade.
- Não há suíte automatizada. Validações atuais devem usar parse do PowerShell 5.1 e fixtures ZIP isoladas.

## Estado e lacunas observadas

- A implementação é uma aplicação monolítica de arquivo único; não há camadas de domínio com tipos próprios ou interfaces de dependência.
- Não há testes versionados ou amostras sintéticas no projeto.
- O arquivo `runtime/config.json` atual contém caminhos absolutos específicos da máquina.
- Os relatórios podem expor caminhos absolutos e nomes de usuário/histórico; não devem ser publicados sem revisão.
- A classificação “sem erro crítico” indica que o código não atribuiu um erro crítico segundo as regras atuais. HTTPInvokers não relacionados ao `attributeName` não passam pela validação estrita da sintaxe condicional.
