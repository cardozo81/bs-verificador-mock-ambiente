# Estudo de viabilidade — Central de padrões BC

Estado: proposta para revisão, sem alteração do runtime. Base: c3c07cdf28be22a37917abcbb0412b3381f98a1c. Nome de trabalho: Central de Padrões BC.

## 1. Objetivo e personas

Transformar o verificador local em primeiro módulo de um portal extensível de manuais técnicos e ferramentas de apoio, mantendo o relatório V2 como única saída de auditoria. Personas do prompt de implementação:
- Arquiteto de informação/UI/UX: reutilizar a identidade visual V2; navegação por tarefa, acessível, offline e responsiva.
- Redator técnico instrucional: escrever para configuradores com conhecimento básico do Business Canvas, com passos, exemplos, resultado esperado e checklist; explicar uma vez, referenciar depois.
- Especialista funcional Skye/BC: preservar terminologia de interface, diferenciar convenção operacional, validação estática e comportamento em execução; não presumir comportamento de versões não testadas.
- Engenheiro PowerShell/HTML: preservar compatibilidade 5.1 e contrato de dados; integrar módulos sem reescrever motor.
- QA e governança: cobrir casos positivos, negativos, limites, rastreabilidade, privacidade e regressão; explicitar o que exige validação humana.

## 2. Fontes e limites

Para comportamento existente prevalece runtime/verificar-mock.ps1; docs/business-rules.md é explicação auxiliar. Normas organizacionais não são inferidas a partir de aceitação sintática do código. Materiais internos, imagens originais, endereços, dados e fluxos corporativos não são incluídos neste estudo público. Validar versão e escopo do BC em ambiente autorizado antes de afirmar compatibilidade.

| Tema | Constatação a partir do código atual | Implicação documental |
| --- | --- | --- |
| Raiz | Get-ZipAnalysis exige Product e nome igual ao ZIP, um XML Definition_*.xml na raiz; atributo único na root; ocorrência em brick interna é crítica | Distinguir ausência, duplicidade e localização; compatibilidade de outros tipos de exportação depende de fixture |
| Default value | Não vazio = ativo, mesmo se inválido. Vazio = inativo. ALL ou número não negativo é aceito pelo validador | Não equiparar ativo a chamadas realizadas. Explicar exemplos convencionais separadamente da aceitação mais ampla |
| HTTPInvoker | Get-HttpInvokers lista todos os delegates reconhecidos, mas valida sintaxe estrita apenas quando referência da root/atributo é encontrada | Não prometer validação universal; service vazio ou referência errada pode ficar não relacionado |
| IF | Get-HttpInvokerCriticalConfigurationReasons exige ALL maiúsculo e número não negativo, ramo local /apis/ contendo mock, e resolvedores Basic + propriedade original | Usar exemplo sintético coerente com regex; não afirmar que o endpoint/propriedade existe |
| Localhost | URL direta com localhost e substring mock gera crítico; sem mock e sem crítico é classificada como aderente | Heurística textual, não prova de execução ou de ausência de mock |
| Histórico | Consultado para default não vazio; XML prevalece sobre histórico | Não confundir autor da alteração com autorização |
| Exit code | 2 apenas para falhas coletadas de leitura/diretório; críticos de configuração podem coexistir com 0 | Não usar código de saída como aprovação de publicação |

Tipo de dado do atributo, Input type, autorizações, chamadas reais e regras de promoção não são validados pelo motor atual. Mudança nessas regras exige tarefa própria e regressões.

## 3. Arquitetura de informação proposta

- Início: objetivo, escolha entre aprender o padrão e executar a ferramenta.
- Manuais > Mocks em endpoints: objetivo e escopo, fundamentos, quando usar, pré-requisitos, criação do atributo, URL condicional, ativação global/seletiva, desativação, verificação e responsabilidades.
- Ferramentas > Verificador de mocks: configuração e uso; executar; interpretar relatório; limites.
- Glossário: termos com identificadores estáveis e referências cruzadas.

Cada módulo pode registrar ID, tipo (manual/ferramenta), título, ordem, caminhos e relações. Manual acessível sem ZIP, config ou execução. Ferramentas não são obrigatórias para todos os manuais. A navegação global não substitui o menu interno V2 (visão geral, diretórios, definitions).

## 4. Arquitetura modular e integração técnica proposta (revisada)

### 4.1. Estratégia de repositório

Adotar um monorepo modular: uma central de navegação, manuais e ferramentas independentes, com identidade visual e glossário compartilhados. Não adotar um runtime global para aplicações distintas. A unidade de evolução é o módulo, não o portal inteiro. Manuais podem existir sem ferramenta; ferramentas podem servir a vários manuais. Relacionar por identificadores estáveis no catálogo, sem duplicar conteúdo. Separar repositórios quando houver necessidade de controle de acesso, distribuição, dependências ou ciclos de release independentes. Antes de incorporar qualquer material interno, resolver a visibilidade pública do repositório; pastas não são fronteiras de autorização. Adiar renomeação do repositório e das branches.

### 4.2. Estrutura-alvo (ainda não implementada)

```text
/
├── index.html                          # entrada da central
├── portal/
│   ├── catalogo.js                     # registro de módulos e relações (offline)
│   └── assets/                        # CSS, componentes JS e identidade compartilhados
├── manuais/
│   └── mocks-endpoints/
│       ├── index.html                  # padrão técnico BC
│       ├── assets/                     # imagens autorizadas deste manual
│       └── referencias.md
├── ferramentas/
│   └── verificador-mock/
│       ├── index.html                  # manual de uso e configuração da ferramenta
│       ├── runtime/
│       │   ├── verificar-mock.ps1
│       │   ├── relatorio-v2.ps1
│       │   ├── relatorio-v2.template.html
│       │   ├── config.example.json
│       │   ├── config.json             # local, ignorado pelo Git
│       │   └── relatorios/             # local, ignorado pelo Git
│       └── tests/
│           └── fixtures/              # exclusivamente sintéticas
├── glossario/
│   ├── index.html
│   └── termos.js                       # fonte compartilhada
├── docs/                              # arquitetura, decisões e contribuição
├── AGENTS.md
├── README.md
└── iniciar.ps1                        # launcher opcional
```

Cada ferramenta terá autonomia sobre dependências, execução, configuração, saídas, testes e manual de uso. Não compartilhar regras de domínio por antecipação; extrair componentes comuns apenas quando houver reutilização comprovada. Manuais mantêm seus recursos próximos do conteúdo. O catálogo contém ID, tipo, título, descrição, caminho relativo, relações e, quando necessário, versão/status documental; não contém configuração de ambientes nem caminhos locais. Para navegação file://, evitar fetch de JSON local, usar script JS local com dados declarativos ou gerar HTML previamente, sem servidor obrigatório.

### 4.3. Configuração das ferramentas

Cada aplicação possui somente os parâmetros que seu usuário precisa alterar. Usar um modelo versionado config.example.json e uma cópia de trabalho config.json ignorada pelo Git; não publicar caminhos internos, credenciais ou dados operacionais. Para o verificador manter o contrato atual: attributeName, environments e directories; não introduzir configuração global ou novos campos de domínio neste estudo. Exemplo sintético:

```json
{
  "attributeName": "Mock",
  "environments": {
    "DSV": {
      "directories": ["C:\\BC\\DSV"]
    }
  }
}
```

O manual de uso de cada ferramenta deve explicar onde criar o arquivo, codificação, parâmetros (obrigatoriedade, tipo, significado e exemplo), primeira execução, mensagens de erro, localização de saídas e limites. Separar parâmetros do operador de constantes internas e regras do padrão. Validar configuração com mensagens acionáveis. Não adicionar configuração a um manual que não exige execução.

### 4.4. Migração segura e integração

Migrar o runtime existente como unidade, pois o código resolve config.json e relatorios/ relativamente ao script; preservar nomes, contrato e regras. Manter temporariamente o caminho antigo runtime/verificar-mock.ps1 por um encaminhador compatível que repasse o código de saída; documentar migração e não apagar, sobrescrever nem versionar configuração/relatórios locais históricos. O config já rastreado deve ser avaliado separadamente: ignorar um arquivo não remove seu histórico Git. Garantir a configuração local existente por migração explícita e não destrutiva. Atualizar documentação, instruções de agentes, ignore e testes para os novos caminhos. Preservar Windows PowerShell 5.1 e a V2 como única saída aberta automaticamente.

HTML/CSS/JS local compartilha tokens visuais V2 sem CDN. HTML local não executa PowerShell diretamente; preferir comando copiável e launcher explícito opcional. O relatório V2 receberá ajuda contextual a partir da fonte versionada do glossário/manual, sem recalcular classificações. Incorporar ajuda no HTML gerado quando necessário para manter a portabilidade; links relativos à central são complementares e não devem tornar o relatório inutilizável fora do repositório. Registrar versão do manual associada à geração. Não editar relatórios históricos nem interpolar XML/service sem codificação.

Glossário: termo, definição curta, explicação completa e links ao procedimento. Exibir ajuda por foco, hover e clique/toque; fechamento por Escape, link navegável por teclado. Usar popover não modal para conteúdo interativo, não title nativo. Aplicar por contexto em rótulos e mensagens controladas; evitar substituir automaticamente texto técnico original, código, service e nomes de dados.

## 5. Entregas e aceite

1. Baseline: fixtures sintéticas para comportamento atual, incluindo vazio, ALL, 0, 1, outros números, whitespace, atributo ausente/duplicado/interno, sintaxe errada, localhost direto, não relacionado, histórico e erro de leitura.
2. Migração modular do verificador, com compatibilidade de entrada e configuração/saídas locais. Portal e catálogo: manuais independentes, navegação clara, módulo de ferramenta, visual V2 e responsividade; sem alteração do motor.
3. Manual e glossário: sequência prática, exemplos sintéticos, diagramas e referências cruzadas; imagens internas somente em distribuição autorizada após revisão.
4. Integração V2: links de termos, explicação e ação corretiva, preservar filtros, dados, totais, saída única e abertura automática.
5. Validação: parse PowerShell 5.1, comparação antes/depois com fixtures, links/âncoras, teclado/toque, offline, segurança e execução antiga; revisão humana de BC e normas internas antes da publicação.

Viabilidade alta para portal estático, manual, glossário e relatório; execução pelo navegador não é parte do MVP. Não há suíte de testes existente nem validação BC nesta etapa. Nenhum arquivo de configuração, script ou relatório foi alterado por este estudo.

## 6. Referências públicas complementares

- WireMock — Stubbing: https://wiremock.org/docs/stubbing/ (conceito de resposta simulada, não requisito de instalação).
- Innoveo Partner Hub — SmartComm integration: https://innoveo.atlassian.net/wiki/spaces/IPH/pages/1772749093/SmartComm%2Bintegration%2Bfor%2Bdocument%2Bgeneration (exemplo público de Service / URL e SkyeConfigurationProperty, não valida o padrão local).
- W3C WCAG 2.2, 1.4.13: https://www.w3.org/WAI/WCAG22/Understanding/content-on-hover-or-focus.html (conteúdo adicional acessível por foco/hover).
