# Central de Engenharia e Qualidade BC

**Central BC** — Plataforma modular de apoio à engenharia e à garantia da qualidade técnica das soluções desenvolvidas no Business Canvas (Skye), fundamentada em análises determinísticas, padrões técnicos e evidências verificáveis.

**Objetivo:** Promover a qualidade, a conformidade, a consistência e a integridade dos artefatos e configurações ao longo do desenvolvimento, homologação, promoção entre ambientes e implantação em produção, identificando divergências, desvios e riscos antes de afetarem o cliente final.

A Central BC reúne documentação técnica, padrões e ferramentas modulares de análise, auditoria, comparação e validação determinística de artefatos e configurações do Business Canvas. É independente de clientes e segmentos empresariais. Os motores não dependem de inteligência artificial; as análises são estáticas, preservam as fontes e não executam serviços, fórmulas ou código encontrado nos arquivos. Os limites de cobertura e as evidências devem ser explícitos; a ferramenta não substitui homologação funcional.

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
git clone https://github.com/cardozo81/central-bc.git
Set-Location .\central-bc
Invoke-Item .\index.html
```

Execute `.\iniciar.cmd` para abrir o portal ou selecionar uma ferramenta. A execução direta também está documentada. Para auditoria, prepare o inventário local a partir de configuracoes/ambientes.example.psd1, sem sobrescrever configurações existentes. O comparador seleciona os diretórios A/B diretamente; sua configuração de limites é opcional.

A branch `main` é a referência de instalação e atualização. Utilize as ferramentas disponíveis na versão instalada. Para validar uma versão ainda não integrada, consulte as instruções na issue correspondente. A homologação técnica não constitui autorização de uso em produção.

## Documentação

Abra o portal local com `Invoke-Item .\index.html` ou pelo menu. Os links abaixo apontam para os arquivos; use o navegador local para a navegação interativa.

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

Os manuais de utilização e de configuração de endpoints distinguem o padrão técnico aprovado das verificações efetivamente disponíveis na versão instalada. Consulte as [regras aprovadas](docs/business-rules.md#padrão-técnico-aprovado--evolução-da-auditoria-de-mocks); a documentação do padrão não certifica a implementação automática. Os comentários dos atributos são associados pelo UUID em Editor/Comments.xml e consultáveis no relatório. Para investigar associações não reconhecidas, consulte o [diagnóstico local de marcador](manuais/utilizacao-mocks/index.html#diagnostico-origem-comentario); ele identifica candidatos em exportações controladas, sem alterar os ZIPs.

## Relatório oficial da Auditoria de Mocks

Por decisão de 16/12/2026, o layout redesenhado é o relatório oficial e a única saída HTML da Auditoria de Mocks, em todos os escopos (Utilizacao, Endpoints e Ambos), inclusive na entrada de compatibilidade `-Legacy`. Cada execução que produz relatório gera exclusivamente o arquivo autossuficiente `auditoria-mocks-redesign-<AMBIENTE>-<DATA>.html` na pasta de saída correspondente; o relatório abre automaticamente, salvo com `-NoOpen`. O sufixo técnico `redesign` no nome identifica o layout, não uma versão experimental. A geração do layout descontinuado (`relatorio-mock-<AMBIENTE>-<DATA>.html`) permanece desativada no entry point `ferramentas/verificador-mock/runtime/verificar-mock.ps1`, com código e template preservados até autorização de higienização definitiva. Relatórios históricos permanecem intactos. A geração única evita a segunda renderização, serialização e gravação de HTML; não altera os motores. O ganho de tempo ainda deve ser medido.

## Atualização

Faça backup externo das configurações, relatórios e demais arquivos locais e confira `git status`. Se a instalação existente ainda utiliza o endereço remoto anterior, confira `git remote -v` e, somente após confirmar que o novo endereço corresponde ao mesmo repositório, execute `git remote set-url origin https://github.com/cardozo81/central-bc.git`, confira novamente o remoto e execute `git fetch origin`. Não é necessário clonar novamente nem renomear a pasta local. Atualize a `main` com `git pull --ff-only origin main` somente com a árvore em condição segura. Não descarte alterações locais nem substitua os PSD1 efetivos pelos modelos. Siga o [procedimento de instalação e atualização](instalacao/index.html). Para atualizar a branch atual sem substituir `configuracoes/ambientes.psd1`, utilize o [comando de atualização protegida](instalacao/index.html#atualizar-preservando-ambientes): backup externo conferido por SHA256, verificação de versionamento local/remoto e atualização exclusivamente fast-forward.

## Desenvolvimento e segurança

Consulte a [arquitetura](docs/architecture.md), [regras de negócio](docs/business-rules.md), [contratos dos motores](docs/contrato-motores.md), [arquitetura do comparador](docs/comparador-repositorios-arquitetura.md) e [critérios de aceite](ferramentas/comparador-repositorios/criterios-aceite.md). Testes automatizados usam fixtures sintéticas. Histórico de implementação, certificação e decisões de entrega ficam nas issues do GitHub.

Não versione arquivos de origem, configurações locais, relatórios, exportações ou dados internos. Ausência de achados não demonstra conformidade integral; análise estática não substitui validação funcional.
