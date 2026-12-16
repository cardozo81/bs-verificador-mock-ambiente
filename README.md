# Central de Padrões Técnicos BC

A Central BC reúne documentação técnica e ferramentas locais para trabalhar com exportações do Business Canvas (Skye). A análise é estática, não modifica as fontes e não executa serviços, fórmulas ou código encontrado nos arquivos.

| Ferramenta | Finalidade |
|---|---|
| Auditoria de Mocks — Utilização | Verificar atributos de controle e HTTPInvokers. |
| Auditoria de Mocks — Configuração de endpoints | Verificar finalidade, nomenclatura, rotas e localização de APIs e RESTEndpoints. |
| Comparador de Repositórios | Comparar dois diretórios por caminho relativo, integridade binária e evidências de conteúdo, com interface gráfica e exportação offline. |

## Requisitos

Windows, Windows PowerShell 5.1 ou PowerShell 7+, Git e navegador. O uso normal não exige servidor, Node.js, npm, Excel instalado ou módulos externos.

## Instalação e execução

No PowerShell, obtenha uma cópia autorizada do repositório:

```powershell
git clone https://github.com/cardozo81/bs-verificador-mock-ambiente.git
Set-Location .\bs-verificador-mock-ambiente
Invoke-Item .\index.html
```

Nos checkouts que incluem o menu, execute `.\iniciar.cmd` para abrir o portal ou selecionar uma ferramenta. A execução direta também está documentada. Para auditoria, prepare o inventário local a partir de configuracoes/ambientes.example.psd1, sem sobrescrever configurações existentes. O comparador seleciona os diretórios A/B diretamente; sua configuração de limites é opcional.

A branch `main` é a referência de instalação. Antes da integração autorizada, o comparador e o menu estão disponíveis na branch `feat/comparador-repositorios`. Para o comparador, consulte a Issue #4 e selecione o checkout correspondente ao SHA liberado. A homologação técnica não constitui autorização de uso em produção.

## Documentação

Abra o portal local com `Invoke-Item .\index.html` ou pelo menu, quando disponível. Os links abaixo apontam para os arquivos; use o navegador local para a navegação interativa.

| Recurso | Conteúdo |
|---|---|
| [Instalação e atualização](instalacao/index.html) | Preparação, configurações locais e atualização segura. |
| [Ambientes e diretórios](configuracoes/index.html) | Inventário e validação das origens da auditoria. |
| [Auditoria de Mocks](ferramentas/verificador-mock/index.html) | Execução, escopos e relatórios. |
| [Utilização de mocks](manuais/utilizacao-mocks/index.html) | Padrões de configuração e controle. |
| [Configuração de endpoints](manuais/configuracao-endpoints-mock/index.html) | Regras EMC e diagnóstico. |
| [Comparador de Repositórios](ferramentas/comparador-repositorios/index.html) | Inicialização, requisitos e acesso às evidências. |
| [Manual do comparador](manuais/comparador-repositorios/index.html) | Operação, formatos, filtros, exportação e limites. |
| [Glossário](glossario/index.html) | Terminologia técnica. |

## Atualização

Faça backup das configurações e relatórios locais, confira git status e atualize a branch autorizada com fast-forward. Não descarte alterações locais nem substitua os PSD1 efetivos pelos modelos. Siga o [procedimento de instalação e atualização](instalacao/index.html).

## Desenvolvimento e segurança

Consulte a [arquitetura](docs/architecture.md), [regras de negócio](docs/business-rules.md), [contratos dos motores](docs/contrato-motores.md), [arquitetura do comparador](docs/comparador-repositorios-arquitetura.md) e [critérios de aceite](ferramentas/comparador-repositorios/criterios-aceite.md). Testes automatizados usam fixtures sintéticas. Histórico de implementação, certificação e decisões de entrega ficam nas issues do GitHub.

Não versione arquivos de origem, configurações locais, relatórios, exportações ou dados internos. Ausência de achados não demonstra conformidade integral; análise estática não substitui validação funcional.
