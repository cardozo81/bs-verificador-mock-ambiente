---
name: skye-mock-definition-audit
description: Analyze Skye definition ZIPs, root attributes, mock defaults, HTTPInvoker relationships and service configuration without changing source archives.
---

# Auditoria de definitions Skye e configuração de mock

## Quando usar

Use esta skill para explicar ou verificar o comportamento do analisador em ZIPs Skye, rastrear `attributeName`, validar o default value, revisar HTTPInvokers ou interpretar o relatório HTML.

## Fontes de verdade

1. Consulte `docs/business-rules.md` e `docs/architecture.md`.
2. Confirme a implementação em `ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1`; os documentos explicam, mas não substituem o código.
3. Trate um relatório existente como evidência de uma execução específica, não como definição das regras atuais.

## Procedimento

1. Preserve o nome físico do ZIP separadamente da identidade lógica.
2. Confirme que existe exatamente uma `Definition_*.xml` na raiz do ZIP e que o nó raiz é `Product`; o nome lógico vem de `Product/@name`, sem inferência pelo ZIP.
3. Localize o `attributeName` na brick root e verifique separadamente se há ocorrências em `ProductBrick` internas.
4. Resolva o default value usando `DefaultValue` explícito ou as relações UUID para `ProductValue`; preserve exatamente o conteúdo, incluindo espaços.
5. Para cada `HTTPInvokerServiceDelegate`, leia `Skye.httpInvoker.url` e determine a relação com o atributo pela referência `<ProdutoRaiz>.<attributeName>->`.
6. Aplique a sintaxe condicional estrita somente aos HTTPInvokers relacionados; ALL literal e inteiro lexical não negativo, ordem invertida válida como desvio leve. Analise endpoint local pelo `mockIdentifier` configurado. Reutilize o índice genérico de `compartilhado/definitions/comentarios.ps1` para associação por UUID em Editor/Comments.xml, sem restringir tipo/nome de atributo ou Definition. Aplique o classificador compartilhado apenas quando pertinente ao mock; evidência insuficiente é indeterminada nos aplicáveis. O diagnóstico de duas exportações é complementar para casos não reconhecidos.
7. Explique a diferença entre: ausência de erro crítico; aderência da sintaxe relacionada; endpoint localhost aderente; mock direto crítico.
8. Ao validar filtros, diferencie filtros de linha, filtro de mock ativo e pesquisa por nome. Se possível, confirme no HTML renderizado.

## Restrições

- Não edite o ZIP nem os XMLs de origem.
- Não altere configurações locais (PSD1 ou JSON legado), relatórios existentes ou diretórios corporativos para fazer uma auditoria.
- Não conclua que “sem erro crítico” significa que todo `service` foi validado pela sintaxe de mock: HTTPInvokers não relacionados não passam por essa validação estrita.
- Não associe ID de HTTPInvoker a um valor fixo; os IDs são obtidos do XML.
- Não use rede nem envie conteúdo dos ZIPs para serviços externos.
- Para testes, use cópias temporárias e não inicie uma varredura de produção sem autorização.

## Motor independente de configuração de endpoints

O procedimento anterior se aplica somente à utilização. Para configuração de endpoints, consulte docs/contrato-motores.md e as regras EMC em docs/business-rules.md. Use Product/@name (não o nome do ZIP) e Product/@modelType api; audite RESTEndpoint nas raízes autorizadas, independentemente da estrutura definition(s)/API, registre EMC-007 para nomes mockados fora dela e diagnostique modelType ausente. O identificador mockIdentifier é literal, parametrizável e independente de attributeName. Não imponha valores a httpMethod, contentType, serviceAction ou responseBody. Preserve achados independentes, conteúdo original e cobertura indeterminada. Nunca execute endpoints. Use Test-AuditoriaEndpoints.ps1 para fixtures sintéticas e preserve os blobs de utilização.
