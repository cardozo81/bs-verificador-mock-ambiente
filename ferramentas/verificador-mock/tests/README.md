# Testes de regressão e homologação técnica

Execute a partir da raiz em Windows PowerShell 5.1 e PowerShell 7:

```powershell
.\ferramentas\verificador-mock\tests\Test-Auditoria.ps1
```

O teste cria ZIPs e configurações sintéticos em diretório temporário; não lê config real, não abre navegador e remove somente seu próprio diretório temporário. Precisa do commit baseline f088e188 no histórico Git local (clone normal ou fetch completo).

Cobertura: parse, estados, IF, erros, histórico, UUIDs, DTD, injeção, paths absolutos/relativos, UNC sintático, reparse points (junction local), descoberta, overrides, motor isolado, migração segura PSD1 e comparação direta com funções do baseline. Confere payloads equivalentes legado/novo e geração de um único HTML de auditoria.

O job browser gera um relatório sintético e usa Playwright apenas como dependência de teste da CI, com Edge instalado no runner. Cobre navegação file://, filtros, links de ajuda, glossário, hover/foco/Escape/toque e viewport móvel. O portal e a auditoria não precisam de Node/npm nem internet. Consulte o run associado ao commit efetivamente utilizado.

Limites da certificação sintética: UNC real, permissões corporativas, abertura automática no ambiente do operador, validação funcional no BC e política organizacional não são certificados pela CI. Para o aceite desta fase, a revisão humana solicitada limita-se à estrutura e aparência dos HTMLs sintéticos; nenhuma varredura real é necessária.

A suíte também verifica o diagnóstico de caminhos por metadados e ausência de escrita/relatório em ValidatePathsOnly. Quando BC_TEST_REPORT está definido, gera uma fixture HTML adicional com sufixo `.sem-dados.html` para testar no Edge a apresentação sem evidência, além do relatório parcial. O teste de clipboard verifica a preservação das quebras do modelo PSD1.

Regressões adicionais: colisões de nomes de relatório, proteção do destino contra junctions, rejeição explícita de escopos indisponíveis e pesquisa do glossário com/sem acentos e navegação por âncoras.

O teste Edge também percorre as páginas do catálogo, verifica unicidade de IDs e existência de referências locais renderizadas (links, scripts, CSS e âncoras dinâmicas). Referências HTTP externas não são abertas nem validadas por essa suíte.

## Regressões pontuais vigentes

Test-Auditoria.ps1 inclui histórico sintético acima de 32 MiB, rejeição com teto de 32 MiB e leitura integral com 64 MiB. Também verifica no entry point o padrão sem propriedade, configuração persistente, precedência do argumento, escopo Ambos, rejeição de valores efetivos inválidos e isolamento de Endpoints, sem sobrescrever configurações ou relatórios. Test-AuditoriaEndpoints.ps1 verifica EMC-003 crítico e a reconciliação de contadores; Test-Portal.cjs verifica o filtro transversal de achados, exclusão de endpoints aderentes sem evidência, reset e preservação de indicadores. Consulte o run do SHA atual para o resultado.

## Fase 2

Test-AuditoriaEndpoints.ps1 cobre regras EMC, leitura protegida, formatos e escopos integrados com dados sintéticos. O job Edge recebe BC_TEST_ENDPOINT_REPORT para testar o relatório integrado e o escopo Endpoints isolado. Não execute a suíte contra ambientes reais. Código 2 esperado nos cenários parciais; a suíte retorna 0 apenas após todas as asserções.

A CI da branch de endpoints verifica os blobs Git protegidos e a ancestralidade da origem autorizada. Isso não habilita proteção administrativa de branches nem comprova que as referências remotas continuam congeladas; confira-as separadamente. A suíte de endpoints inclui ZIP corrompido, XML ausente, múltiplos candidatos, XML malformado e DTD com entidade externa, com comparação SHA256 dos ZIPs antes/depois. O job Edge mantém fixtures do layout descontinuado exclusivamente para regressão interna. Publica apenas os quatro HTMLs sintéticos do relatório oficial (layout redesenhado), após sucesso dos testes, com retenção de 14 dias. O relatório integrado oficial é `bc-endpoint-report.html.redesign.html`. A execução normal gera exclusivamente o relatório oficial; a manutenção das fixtures anteriores não autoriza reativar a saída descontinuada.

## Evidências e limites da Fase 2

A matriz vigente está em ../../../docs/aceite-fase-2.md (a partir deste diretório). Consulte o SHA e o run indicados, não apenas o status da branch. As suítes incluem matriz EMC, ZIP reparse point, isolamento dos motores, override, integridade do histórico, JSON/XML, pesquisa além de 2.000 linhas, clipboard integral, navegação, ícones compartilhados e carga de 200 Definitions/2.000 endpoints. A fixture de desempenho não é publicada; somente quatro HTMLs sintéticos são autorizados. Medidas de tempo e heap são observações do runner, não SLA. O cenário ACL é restrito a diretório descartável, com restauração em finally. A cobertura automatizada de acessibilidade não constitui certificação WCAG completa.

A suíte de Utilização cobre a extração lexical de blocos JSON/JSONC independentes (incluindo Markdown, erro comprovado e expressão Skye indeterminada), reconciliação de classificações por invoker e diagnóstico de duas exportações controladas. As fixtures do diagnóstico usam campos exclusivamente sintéticos; não estabelecem o esquema real de comentários do Canvas. O teste de navegador verifica o diagnóstico indeterminado do motor e, em uma variante sintética do payload, a renderização segura de comentário crítico, contadores e filtros sem recálculo. Nenhuma fixture real é necessária ou versionada.

O explorador de comentários possui teste de navegador sobre payload exclusivamente sintético: múltiplos blocos na mesma linha, destaque de intervalo crítico/indeterminado, offsets UTF-16 com emoji e quebras LF/CRLF, texto não executável, carregamento sob demanda, paginação, busca além de 1.000 linhas, navegação com foco no bloco, cópia integral (argumento literal e fallback manual), badges, filtros combinados e preservação dos indicadores. O visualizador Response Body mantém a regressão existente para o helper de cópia compartilhado.

A extensão D22 aos RESTEndpoints testa reconciliação de contadores, configuração independente da classificação de comentário, ausência de inferência a partir do Response Body e preservação de original convencional. O teste Edge usa um payload sintético de escopo Endpoints isolado para validar os mesmos componentes de exploração, busca global e filtros. O teste de navegador usa payload sintético; os testes PowerShell também exercitam a associação pelo UUID em ZIPs sintéticos que reproduzem o esquema comprovado. Não publicam arquivos reais.

A regressão visual do layout aprovado cobre filtros complementares recolhíveis, remoção individual de filtros, atalhos, classificação de comentário explícita no controle expansível, nome divergente com tooltip de esperado/encontrado e resumo visível/total. Testes com payload sintético não comprovam origem real de comentários. Os testes de desempenho, links, acessibilidade, clipboard e Response Body permanecem.


A associação estrutural de comentários é genérica: o elemento XML de origem possui filho direto UUID, relacionado ao atributo Uuid de Comments/Comment em Editor/Comments.xml; o texto vem de Content. Não depende do nome, modelType, tipo de Definition ou tipo de atributo. O índice é criado uma vez por ZIP aberto, com leitura segura de até 32 MiB descomprimidos e DTD proibida. UUID duplicado, ausente ou inválido, registro duplicado, arquivo ausente/ilegível/ambíguo ou esquema não comprovado não permitem presumir ausência; somente índice completo e UUID único sem registro correspondente caracterizam comentário ausente. Conteúdo presente vazio é distinguido de ausência. A validação JSON de mock é independente da associação; comentário comprovado pode ser exibido mesmo quando a regra não se aplica, inclusive no atributo de controle. Os dois atalhos Comentários críticos usam a mesma aparência dos demais botões de filtro; a severidade permanece nas tags de resultado.
