# Varredura personalizada — Comparador de Repositórios

Na janela **Nova comparação A/B**, acessível por `iniciar.cmd` > Comparador de Repositórios, abra **Configurações de varredura** no cabeçalho, antes de escolher os caminhos ou iniciar a leitura. O botão e o resumo ficam fora da área de rolagem dos campos A/B. Use Geral ou Definitions, aplique para atualizar o resumo, cancele para manter a configuração anterior ou restaure o padrão e aplique. Sem configuração ativa, a comparação completa continua sendo o padrão. As escolhas aplicadas são mantidas nas novas comparações do mesmo processo, inclusive quando o escopo efetivo é completo; não alteram `config.psd1` nem modificam as fontes. Se a abertura ou aplicação falhar, o cabeçalho exibe a mensagem e a comparação fica desabilitada até uma nova abertura bem-sucedida.

## Cobertura e critérios

- Geral: Tudo, Apenas ou Exceto, por grupo/extensão, incluindo extensões extras literais. O pareamento nominal original precede a seleção. Ausência em A/B não significa exclusão por escopo.
- ZIP Definition: arquivo `Definition_*.xml` na raiz e diretório `Editor` na raiz, inclusive implícito. O reconhecimento do leitor existente continua distinto da classificação de escopo. SKYE é um formato Business Canvas separado. Falhas de integridade e limites não comprovam a classificação genérica.
- Componentes: XML principal, comentários, histórico e demais. Membros fora do detalhamento podem conservar a condição por SHA-256/CRC; não se declara que seu diff detalhado foi observado.
- Versão: atributo XML `Product/@skyeEditorVersion`, sem conversão numérica, busca textual arbitrária ou interpretação cronológica. Comparar somente Definitions reconhecidas, com o mesmo caminho interno e ambos os valores presentes. Valores distintos por comparação ordinal representam mudança, mesmo 1.2 versus 1.2.0. Uma Definition reconhecida com versão disponível e contraparte comprovadamente ausente é classificada como sem contraparte, com filtro próprio; não constitui mudança exclusiva de versão. Evidência não reconhecida é indeterminada.
- Alteração exclusiva da versão: exige integridade dos membros, ausência de outras mudanças internas, mesma codificação/BOM e prova literal de que apenas o valor do atributo mudou no XML principal. Alterações de comentários, histórico, outros membros, espaços, EOL ou outros atributos não são mudança exclusiva. Empacotamento ZIP, como ordem ou timestamps, não é mudança de conteúdo interno. Se a prova não puder ser feita, não presumir exclusividade.
- Comentários: pesquisa literal sem distinção de caixa nos aliases existentes de Editor; pode selecionar A, B ou ambos. Ausente, vazio e inconclusivo são distintos.
- Histórico: usuário usa igualdade ordinal sem distinção de caixa (ou sua negação), não substring; atributo pesquisa exclusivamente o campo projetado de Parent/@Name (parentName); atributo e texto conservam a pesquisa literal sem distinção de caixa. Critérios de usuário, atributo, texto e intervalo inclusivo devem coincidir no mesmo registro. A data é a registrada, não a data de modificação do arquivo. Em divergentes, usa-se a diferença de multiconjuntos dos campos literais projetados, sem deduzir cronologia; histórico binariamente igual não gera registros divergentes.

## Relevância de revisão configurável

Na aba Geral, as opções de versão do editor e EOL são independentes e desabilitadas por padrão. A relevância recomendada é projetada somente sobre diferenças comprovadamente cosméticas; hashes, condição binária, conteúdo e diff original permanecem disponíveis. Uma alteração substantiva do XML principal conserva a prioridade alta; histórico ou comentário substantivo conserva a prioridade correspondente quando a única diferença do XML é comprovadamente cosmética. Alterações sem prioridade conhecida, conflitos, cobertura parcial e evidência insuficiente impedem redução não comprovada. A recomendação cosmética exige comprovação para todos os membros divergentes; a prioridade física e os gatilhos originais são preservados. A política EOL não ignora espaços, BOM, codificação nem presença de quebra final.

Ao ativar uma política de revisão, a listagem inicial oculta apenas divergências integralmente comprovadas como desconsideradas. Use **Divergências desconsideradas** para recuperá-las ou **Todos** para consultar a evidência completa, sem nova comparação.

## Preferências locais

Ao iniciar uma comparação validada, o launcher grava A/B, workspace e rascunho da varredura em `%LOCALAPPDATA%\CentralBC\comparador-preferencias.json`, com versão do esquema e horário UTC. A gravação usa mutex e substituição atômica; falhas não impedem a comparação. Na abertura seguinte, os caminhos e o escopo são restaurados; arquivo inválido ou escopo incompatível recua para os padrões aplicáveis. A ação de limpeza remove as preferências. Não são gravados limites técnicos, resultados, hashes ou credenciais; `config.psd1` continua independente.

## Resultado e exportação

O escopo efetivo e as contagens de cobertura são somente leitura. Filtros da listagem atuam sobre evidência selada; investigação permite separar correspondência comprovada, sem correspondência retida por segurança, indeterminado e não aplicável. Quando há investigação ativa, a listagem inicia em correspondências confirmadas; os demais estados continuam acessíveis pelos filtros. A coluna **Correspondências** sintetiza critério, lado e evidência. O detalhe do arquivo selecionado apresenta campos verificados, até 50 registros de histórico por lado e a primeira ocorrência confirmada de comentário por membro. O diff de comentários permite realce visual dos trechos confirmados nas páginas visíveis, preservando as cores de alteração e o texto original. Excludentes não são tratados como ocorrências positivas. Para mudar critérios de captura, execute uma nova varredura. As condições binárias e a prioridade de revisão XML > histórico > comentários permanecem independentes da investigação.

Os resultados de investigação ficam no JSON da evidência. A entrada de histórico exibe até 100 registros correspondentes por lado, com os índices completos preservados. ZIP exportado e log técnico incluem cobertura solicitada/efetiva; TXT personalizado inclui a configuração e filtros posteriores. A lista TXT mantém a política de incluir somente arquivos divergentes/exclusivos completos.

## Certificação pendente

Executar os testes de política, observação, sessão, exportação e interação WPF em Windows PowerShell 5.1 e PowerShell 7; medir a comparação padrão contra a baseline e a restrita contra a completa, registrando tempo, memória, volume verificado, membros e evidência. Usar os limites locais existentes. Nenhum resultado de desempenho ou homologação deve ser inferido da implementação sem execução.

### Certificação de capacidade na branch de implementação

Os jobs opcionais de referência, ZIP563, recuperação de limites, ZIP denso e capacidade residual aceitam a branch de varredura personalizada, mantendo seus requisitos e comandos existentes. Podem ser acionados por marcadores de commit já previstos no workflow. A fixture de escopo também registra `BC_SCAN_SCOPE_BENCHMARK` com tempo, bytes lidos, arquivos revalidados, evidência e amostras de memória para a mesma entrada completa/restrita. A redução de trabalho é verificada; tempo e memória são observações do ambiente, não garantia de desempenho no equipamento de homologação.

A cobertura separa exclusões por extensão, classificação estrutural e critérios de investigação; registros retidos não equivalem necessariamente a todos os candidatos observados. O CSV e HTML personalizados distinguem a prioridade física original da relevância projetada, com cobertura interna quando aplicável. O diagnóstico inclui o filtro posterior aplicado e a contagem de registros correspondente.

O destaque ciano com fonte preta no diff de histórico identifica ocorrências literais de usuário, atributo e texto livre positivos nos lados com registros confirmados. A aba Correspondências identifica os registros que satisfazem todos os critérios; o destaque literal não comprova isoladamente a combinação. Exclusões não geram destaque.
