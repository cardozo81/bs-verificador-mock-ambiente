'use strict';
const assert=require('node:assert/strict');
const {pathToFileURL,fileURLToPath}=require('node:url');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.resolve(__dirname,'../../..');
const report=process.env.BC_TEST_REPORT;
if(!report) throw Error('BC_TEST_REPORT deve apontar somente para fixture gerada pela suíte.');
(async()=>{
 const browser=await chromium.launch({channel:'msedge',headless:true});
 const errors=[];const external=[];
 try{
  const ctx=await browser.newContext({viewport:{width:1366,height:900}});
  await ctx.route('http**',route=>{external.push(route.request().url());return route.abort();});
  const page=await ctx.newPage();
  page.on('pageerror',e=>errors.push(e.message));
  page.on('dialog',async d=>{errors.push('Diálogo inesperado');await d.dismiss();});
  await page.goto(pathToFileURL(path.join(root,'index.html')).href);
  assert.equal(await page.locator('#nav a').count(),9);
  await page.locator('#nav').getByText('Comparador de Repositórios',{exact:true}).click();
  await page.waitForURL('**/ferramentas/comparador-repositorios/index.html');
  assert.match(await page.locator('main').textContent(),/não constitui autorização de uso em produção/);
  // The comparator now offers two real entrypoints. Assert both exact commands.
  assert.equal(await page.locator('pre[data-copy]').count(),2);
  assert.equal(await page.locator('pre[data-copy]').nth(0).textContent(),'powershell.exe -NoProfile -STA -File .\\ferramentas\\comparador-repositorios\\runtime\\iniciar-comparador.ps1');
  assert.equal(await page.locator('pre[data-copy]').nth(1).textContent(),'powershell.exe -NoProfile -File .\\ferramentas\\comparador-repositorios\\runtime\\iniciar-comparador-cli.ps1');
  assert.equal(await page.locator('.copy-button').count(),2);
  assert.ok(fs.existsSync(path.join(root,'ferramentas/comparador-repositorios/runtime/iniciar-comparador-cli.ps1')));
  await page.locator('#nav').getByText('Comparação de repositórios',{exact:true}).click();
  await page.waitForURL('**/manuais/comparador-repositorios/index.html');
  assert.match(await page.locator('main').textContent(),/SHA-256/);
  await page.locator('#nav').getByText('Instalação e atualização',{exact:true}).click();
  await page.waitForURL('**/instalacao/index.html');
  assert.equal(await page.locator('h1').textContent(),'Instalação e atualização');
  assert.equal(await page.locator('pre[data-copy]').count(),9);
  assert.equal(await page.locator('.copy-button').count(),9);
  assert.equal(await page.getByRole('button',{name:'Copiar atualização protegida da branch atual',exact:true}).count(),1);
  assert.match(await page.locator('pre[data-copy-label="Copiar atualização protegida da branch atual"]').textContent(),/git merge --ff-only/);
  assert.match(await page.locator('main').textContent(),/git pull --ff-only origin main/);
  assert.match(await page.locator('main').textContent(),/git ls-files/);
  // Identify the two creation commands by their purpose, not by a guard
  // that is also present in the protected update command.
  for(const [label,model] of [
    ['Copiar criação segura do inventário','ambientes.example.psd1'],
    ['Copiar criação segura da configuração da ferramenta','config.example.psd1']
  ]){
    const command=page.locator('pre[data-copy-label="'+label+'"]');
    assert.equal(await command.count(),1);
    const value=await command.textContent();
    assert(value.startsWith('if (-not (Test-Path -LiteralPath'));
    assert(value.includes(model));
    assert(value.includes('Copy-Item -LiteralPath'));
    assert.equal(await page.getByRole('button',{name:label,exact:true}).count(),1);
  }
  await page.locator('#nav').getByText('Utilização de mocks',{exact:true}).click();
  await page.waitForURL('**/manuais/utilizacao-mocks/index.html');
  const expectedCopy="%if(brick_definition.Mock->rawValue=='ALL' OR brick_definition.Mock->rawValue=='0','http://localhost:8443/apis/endpoint_mock','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['endpoint_original']}')";
  assert.equal(await page.locator('#sintaxe-padrao').count(),0,'Sem bloco duplicado');
  assert.equal(await page.locator('.copy-button').count(),4,'Três exemplos Skye e um comando de diagnóstico');
  const diagnosticCommand=page.locator('pre[data-copy-label="Copiar comando de diagnóstico"]');
  const diagnosticExpected=String.raw`.\ferramentas\verificador-mock\runtime\diagnosticar-comentario.ps1 -Before 'C:\Teste\antes.zip' -After 'C:\Teste\depois.zip' -Marker 'BC_D22_exemplo_12345678' | ConvertTo-Json -Depth 12`;
  assert.equal(await diagnosticCommand.count(),1,'Comando de diagnóstico único');
  assert.equal(await diagnosticCommand.textContent(),diagnosticExpected,'Comando documentado completo');
  assert.ok(fs.existsSync(path.join(root,'ferramentas/verificador-mock/runtime/diagnosticar-comentario.ps1')));
  await page.getByRole('button',{name:'Copiar comando de diagnóstico',exact:true}).click();
  await page.locator('.copy-block').filter({has:diagnosticCommand}).getByRole('status').filter({hasText:'Copiado!'}).waitFor();
  await page.evaluate(()=>{const area=document.createElement('textarea');area.id='diagnostic-clipboard-probe';document.body.append(area);area.focus();});
  await page.keyboard.press('Control+v');
  assert.equal(await page.locator('#diagnostic-clipboard-probe').inputValue(),diagnosticExpected,'Clipboard: diagnóstico D22 literal');
  await page.evaluate(()=>document.getElementById('diagnostic-clipboard-probe').remove());
  // Exercitar a área de transferência real do Edge por colagem, sem ler dados anteriores.
  const copyButton=page.getByRole('button',{name:'Copiar comando nativo Skye',exact:true});
  await copyButton.click();
  await page.locator('.copy-block').first().getByRole('status').filter({hasText:'Copiado!'}).waitFor();
  await page.evaluate(()=>{const area=document.createElement('textarea');area.id='clipboard-probe';document.body.append(area);area.focus();});
  await page.keyboard.press('Control+v');
  assert.equal(await page.locator('#clipboard-probe').inputValue(),expectedCopy,'Clipboard: uma linha exata');
  await page.evaluate(()=>document.getElementById('clipboard-probe').remove());
  // Forçar indisponibilidade da API moderna para verificar fallback local.
  await page.evaluate(()=>{Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async()=>{throw Error('negado');}}});});
  await copyButton.focus();
  await page.keyboard.press('Enter');
  await page.locator('.copy-block').first().getByRole('status').filter({hasText:'Copiado!'}).waitFor();
  await page.evaluate(()=>{const area=document.createElement('textarea');area.id='clipboard-probe';document.body.append(area);area.focus();});
  await page.keyboard.press('Control+v');
  assert.equal(await page.locator('#clipboard-probe').inputValue(),expectedCopy,'Fallback clipboard');
  await page.evaluate(()=>{document.getElementById('clipboard-probe').remove();document.execCommand=()=>false;});
  await copyButton.click();
  assert.equal(await page.getByRole('textbox',{name:'Comando em uma linha para copiar manualmente'}).inputValue(),expectedCopy,'Fallback manual se bloqueado');
  await page.reload();
  assert.equal(await page.locator('#sintaxe-original code').textContent(),"%if(brick_definition.Mock->rawValue=='ALL' OR\nbrick_definition.Mock->rawValue=='0',\n'http://localhost:8443/apis/endpoint_mock',\n'%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['endpoint_original']}')",'Modelo nativo original preservado');
  assert.equal(await page.locator('#contexto-sintaxe tbody tr').count(),21);
  const examples=await page.locator('pre[data-copy="skye-url"]').allTextContents();
  assert.equal(examples.length,3);
  for(const [index,condition] of [[1,'0'],[2,'1']]){
    assert.equal(examples[index],"%if(DemoProduct.Mock->rawValue=='ALL' OR DemoProduct.Mock->rawValue=='"+condition+"','http://localhost:8443/apis/endpoint_simulado','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['endpoint_destino']}')",'Exemplo usa identificadores por finalidade');
  }
  for(const [term,legend] of [['Mock','nome_atributo_mock'],['endpoint_original','endpoint_destino'],['brick_definition','nome_brick_root'],['endpoint_mock','endpoint_simulado']]) {
    const row=page.locator('#contexto-sintaxe tbody tr').filter({has:page.getByText(legend,{exact:true})});
    assert.equal(await row.locator('td').first().textContent(),term,'Legenda contextual: '+legend);
  }
  assert.match(await page.locator('#contexto-sintaxe tbody tr').filter({has:page.getByText('endpoint_destino',{exact:true})}).textContent(),/Nome da variável no arquivo YAML de properties/,'Nome da variável YAML explícito');
  assert.match(await page.locator('main').textContent(),/marcador didático, não um nome pronto para uso/,'Limite do marcador endpoint_simulado');
  assert.equal(await page.locator('#variavel-yaml').count(),1);
  const term=page.locator('[data-term]').first();
  const trigger=term.locator('button');
  await trigger.hover();
  assert.equal(await term.locator('.term-panel').isVisible(),true,'hover');
  await trigger.focus();
  await page.keyboard.press('Escape');
  assert.equal(await term.locator('.term-panel').isVisible(),false,'Escape');
  await trigger.click();
  await term.getByRole('link',{name:'Ver glossário'}).click();
  await page.waitForURL('**/glossario/index.html#*');
  const expectedTerms=66;
  assert.equal(await page.locator('#termos article').count(),expectedTerms);
  assert.match(await page.locator('#cache-formula-excel').textContent(),/não recalcula/);
  assert.match(await page.locator('#evidencia-celula').textContent(),/sem eliminar a evidência oficial/);
  for(const id of ['finalidade-mock','nao-aplicavel','emc','xml','uuid','url','json','yaml','html','ci','bom','cache-formula-excel','evidencia-celula','jsonc','comentario-httpinvoker']) assert.equal(await page.locator('#'+id).count(),1,'New glossary term: '+id);
  const termSearch=page.getByRole('searchbox',{name:'Pesquisar termos'});
  await termSearch.fill('atributo');
  assert(await page.locator('#termos article:visible').count()>0);
  assert(await page.locator('#termos article:visible').count()<expectedTerms);
  await termSearch.fill('nao-existe-xyz');
  assert.equal(await page.locator('#termos article:visible').count(),0);
  assert.equal(await page.locator('#term-empty').isVisible(),true);
  await page.evaluate(()=>{location.hash='httpinvoker';});
  await page.locator('#httpinvoker').waitFor({state:'visible'});
  assert.equal(await termSearch.inputValue(),'');
  await termSearch.fill('configuração');
  const accentCount=await page.locator('#termos article:visible').count();
  await termSearch.fill('configuracao');
  assert(accentCount>0);
  assert.equal(await page.locator('#termos article:visible').count(),accentCount);
  await page.getByRole('button',{name:'Limpar',exact:true}).click();
  assert.equal(await page.locator('#termos article:visible').count(),expectedTerms);
  await page.goto(pathToFileURL(path.join(root,'configuracoes/index.html')).href);
  const inventory=page.locator('pre[data-copy-label="Copiar modelo PSD1"]');
  const expectedInventory=await inventory.textContent();
  assert(expectedInventory.includes('\n'),'Modelo PSD1 multiline');
  await page.getByRole('button',{name:'Copiar modelo PSD1',exact:true}).click();
  await page.getByRole('status').filter({hasText:'Copiado!'}).waitFor();
  await page.evaluate(()=>{const area=document.createElement('textarea');area.id='inventory-probe';document.body.append(area);area.focus();});
  await page.keyboard.press('Control+v');
  assert.equal(await page.locator('#inventory-probe').inputValue(),expectedInventory,'Cópia PSD1 preserva quebras');
  async function assertCentralLink(expected){
    const link=page.locator('#central-link');
    assert(await link.isVisible(),'Central BC visible');
    assert.equal(await link.getAttribute('href'),expected);
    assert.equal(await link.getAttribute('target'),'_blank');
    assert.equal(await link.getAttribute('aria-current'),null);
  }
  await page.goto(pathToFileURL(report+'.sem-dados.html').href);
  assert(!(await page.locator('#central-link').isVisible()),'No guessed path for standalone fixture');
  assert.match(await page.locator('#execution-summary').textContent(),/Execução sem dados/);
  assert.match(await page.locator('#execution-summary').textContent(),/Nenhuma Definition lida/);
  assert.match(await page.locator('#no-results').textContent(),/Nenhuma Definition disponível/);
  await page.goto(pathToFileURL(report).href);
  assert.match(await page.locator('#execution-summary').textContent(),/Execução parcial/);
  assert.match(await page.locator('#execution-summary').textContent(),/Diretórios com Definitions lidas/);
  assert.equal(await page.title(),'Auditoria de Mocks | Central BC');
  await assertCentralLink('../../../../../index.html');
  for(const [id,label] of [['visao','Indicadores'],['diretorios','Diretórios'],['definitions','Definitions e Attributes'],['ajuda','Diagnóstico e correção']]) {
    assert.equal(await page.locator('#'+id+' h2').first().textContent(),label);
    const link=page.locator('.sidebar nav a[href="#'+id+'"]');
    const ordinal=String(['visao','diretorios','definitions','ajuda'].indexOf(id)+1).padStart(2,'0');
    assert.equal(await link.locator('.nav-num').textContent(),ordinal);
    assert.equal(await link.textContent(),ordinal+label);
  }
  await page.locator('#results .definition').first().waitFor();
  const usageDetails=await page.locator('#results .definition .detail-grid').first().textContent();
  for(const label of ['Nome da Definition','Tipo da Definition','Nome do arquivo ZIP','Caminho do arquivo ZIP']) assert(usageDetails.includes(label),'Usage identity label: '+label);
  const total=await page.locator('#results .definition').count();
  assert(total>10);
  assert.equal(await page.locator('#usage-more').evaluate(e=>e.open),false,'Complementary filters initially collapsed');
  await page.locator('#usage-more > summary').click();
  assert(await page.locator('#invoker-search').isVisible());
  const shortcutStyle=el=>{const s=getComputedStyle(el);return [s.backgroundColor,s.color,s.borderColor];};
  assert.deepEqual(await page.locator('#comment-critical-shortcut').evaluate(shortcutStyle),await page.locator('#comment-unknown-shortcut').evaluate(shortcutStyle));
  await page.locator('#active-shortcut').click();
  assert.equal(await page.locator('#status').inputValue(),'Mock ativo');
  const active=await page.locator('#results .definition:visible').count();
  assert(active>0&&active<total);
  await page.locator('#usage-chips').getByRole('button',{name:'Remover filtro: Status do mock / leitura',exact:true}).click();
  assert.equal(await page.locator('#status').inputValue(),'');
  assert.equal(await page.locator('#results .definition:visible').count(),total);
  assert.equal(await page.locator('#usage-chips').isVisible(),false);
  await page.locator('#critical-shortcut').click();
  assert.equal(await page.locator('#invfilter').inputValue(),'critical');
  assert.equal(await page.locator('#status').inputValue(),'');
  await page.locator('#clear').click();
  assert.equal(await page.locator('#results .definition:visible').count(),total);
  await page.locator('#search').fill('Global');
  await page.locator('#expand').click();
  const canonicalInput=page.locator('#results .definition:visible .detail-grid');
  assert.match(await canonicalInput.textContent(),/Input type do atributo de mockHidden Field/);
  assert.equal(await canonicalInput.locator('code[title="Valor no XML: HiddenField"]').textContent(),'Hidden Field');
  await page.locator('#clear').click();
  await page.locator('#usage-findings').selectOption('inputType');
  const inputCritical=page.locator('#results .definition:visible');
  assert.equal(await inputCritical.count(),2,'Only explicitly noncompliant Input types');
  assert.match(await inputCritical.first().locator('summary').first().textContent(),/Input type crítico/);
  await page.locator('#expand').click();
  assert(await inputCritical.first().locator('.field-alert.danger').filter({hasText:/Crítico/}).count()>0,'Input type visual critical');
  await page.locator('#usage-findings').selectOption('critical');
  assert(await page.locator('#results .definition:visible').filter({hasText:'InputTypeCritical'}).count()>0);
  assert(await page.locator('#results .definition:visible').filter({hasText:'Invoker'}).count()>0);
  await page.locator('#usage-findings').selectOption('review');
  assert(await page.locator('#results .definition:visible').filter({hasText:'InputTypeUnknown'}).count()>0);
  await page.locator('#usage-findings').selectOption('inputUnknown');
  assert(await page.locator('#results .definition:visible').filter({hasText:'InputTypeUnknown'}).count()>0);
  await page.locator('#clear').click();
  assert.equal(await page.locator('#usage-findings').inputValue(),'');
  await page.locator('#search').fill('Historico');
  await page.locator('#expand').click();
  const historyDetail=page.locator('#results .definition:visible .detail-grid');
  const historyText=await historyDetail.textContent();
  assert.match(historyText,/Histórico exclusivo do Default value do mock/);
  assert.match(historyText,/Fonte: Editor\/History\.log/);
  assert.match(historyText,/Não representam a última alteração da Definition/);
  assert.match(historyText,/FixtureB/);
  assert.match(historyText,/2026-01-02T10:00:00Z/);
  await page.locator('#search').fill('Inativo');
  await page.locator('#expand').click();
  assert.match(await page.locator('#results .definition:visible .detail-grid').first().textContent(),/Não consultado: o Default value atual está vazio/);
  await page.locator('#clear').click();
  await page.locator('#search').fill('Injecao');
  assert.equal(await page.locator('#results .definition:visible').count(),1);
  await page.locator('#expand').click();
  await page.locator('#results .definition:visible .invoker details summary').last().click();
  assert.equal(await page.locator('img[src="x"]').count(),0,'injeção não renderizada');
  const marked=page.locator('#results .definition:visible .invoker pre mark');
  assert(await marked.count()>0,'marcadores visíveis preservados');
  const help=page.locator('#results .definition:visible').getByText('Revisar condição IF',{exact:true});
  await help.hover();
  await page.locator('#report-tooltip:visible').waitFor();
  assert.match(await page.locator('#report-tooltip').textContent(),/Revise referência rawValue/);
  await page.keyboard.press('Escape');
  assert(!(await page.locator('#report-tooltip').isVisible()));
  const serviceTag=page.locator('#results .definition:visible .field-alert.danger').filter({hasText:/Service/}).first();
  await serviceTag.focus();
  await page.locator('#report-tooltip:visible').waitFor();
  assert.match(await page.locator('#report-tooltip').textContent(),/service|condições|endpoint/i);
  await page.keyboard.press('Escape');
  await help.click();
  assert.equal(new URL(page.url()).hash,'#help-if');
  assert.equal(await page.locator('#help-if').isVisible(),true);
  await page.locator('#clear').click();
  // Real synthetic runtime evidence: unknown storage is neither absence nor adherence.
  await page.locator('#invfilter').selectOption('commentUnknown');
  await page.locator('#expand').click();
  assert(await page.locator('#results .definition:visible .invoker:visible').count()>0);
  assert.match(await page.locator('#results .definition:visible .invoker:visible').first().textContent(),/Editor\/Comments\.xml ausente|Estrutura de armazenamento não comprovada/);
  await page.locator('#clear').click();
  await page.locator('#invfilter').selectOption('mockUnknown');
  assert(await page.locator('#results .definition:visible').count()>0);
  await page.locator('#clear').click();
  // Browser-only contract fixture: no real source association is asserted.
  const commentView=report+'.comment-contract.html';
  const usageHtml=fs.readFileSync(report,'utf8');
  const usagePayloadMatch=usageHtml.match(/id="report-data">([A-Za-z0-9+/=]+)<\/script>/);
  assert(usagePayloadMatch);
  const commentPayload=JSON.parse(Buffer.from(usagePayloadMatch[1],'base64').toString('utf8'));
  const commentFolder=commentPayload.folders.find(f=>f.definitions.some(d=>d.name==='Invoker'));
  const commentDefinition=commentFolder.definitions.find(d=>d.name==='Invoker');
  // Inject only a synthetic name mismatch to test the approved summary, not the extraction rule.
  commentDefinition.attributeNameStatus='DesvioLeve';commentDefinition.attributeNameFound='mock';
  const commentInvoker=commentDefinition.invokers.find(i=>i.id==='Valido');
  assert.equal(commentInvoker.commentClassification,'Indeterminado');
  assert.equal(commentInvoker.mockClassification,'Indeterminado');
  assert.equal(commentInvoker.critical,false);
  // Multiple blocks on one line, nested text, UTF-16 offsets, mixed line endings and a later page.
  const validBlock='{"x":"<img src=x onerror=alert(1)>"}';
  const earlyBad='{"a":1,}';
  const uncertainBlock='{"id":%{unknown syntax}}';
  const lateBad='{"late":true,}';
  const firstLine='codstatus 200 😀 '+validBlock+' texto '+earlyBad+' fim';
  const prefix=firstLine+'\r\ncodstatus 500 '+uncertainBlock+'\n';
  const filler=Array.from({length:1000},(_,i)=>'linha livre '+i).join('\n');
  const commentRaw=prefix+filler+'\r\ncodstatus 503 '+lateBad+'\nneedle-last-comment';
  const block=(index,raw,classification,reason)=>({index,offset:commentRaw.indexOf(raw),length:raw.length,classification,reason});
  commentInvoker.commentClassification='Critico';
  commentInvoker.mockClassification='Critico';
  commentInvoker.comment={classification:'Critico',evidenceState:'Present',original:commentRaw,blockCount:4,validCount:1,invalidCount:2,unknownCount:1,guidance:'Um bloco inválido.',blocks:[block(1,validBlock,'Aderente','JSON válido'),block(2,earlyBad,'Critico','Vírgula excedente'),block(3,uncertainBlock,'Indeterminado','Expressão Skye não comprovada'),block(4,lateBad,'Critico','Vírgula excedente')]};
  const minorCommentInvoker=commentDefinition.invokers.find(i=>i.id==='Invalido');
  assert.equal(minorCommentInvoker.commentClassification,'Indeterminado');
  assert.equal(minorCommentInvoker.mockClassification,'Critico');
  minorCommentInvoker.commentClassification='DesvioLeve';
  minorCommentInvoker.comment={classification:'DesvioLeve',evidenceState:'Missing',original:null,blockCount:0,validCount:0,invalidCount:0,unknownCount:0,blocks:[],guidance:'Comentario ausente ou vazio.'};
  for(const counts of [commentPayload.counts,commentFolder.counts,commentDefinition.counts]){
    counts.HttpInvokerCommentUnknown-=2;counts.HttpInvokerCommentCritical++;counts.HttpInvokerCommentMinor++;
    counts.HttpInvokerMockUnknown--;counts.HttpInvokerMockCritical++;
  }
  fs.writeFileSync(commentView,usageHtml.replace(usagePayloadMatch[1],Buffer.from(JSON.stringify(commentPayload),'utf8').toString('base64')));
  try{
    await page.goto(pathToFileURL(commentView).href);
    const overviewBefore=await page.locator('#overview').textContent();
    await page.locator('#name-mismatch-shortcut').click();
    const nameRow=page.locator('#results .definition:visible').filter({has:page.locator('summary .def-name', {hasText:'Invoker'})});
    assert.equal(await nameRow.count(),1);
    const nameTag=nameRow.locator('summary .pill.tip');
    assert.equal(await nameTag.textContent(),'Nome do atributo divergente · Desvio leve');
    await nameTag.focus();
    await page.locator('#report-tooltip:visible').waitFor();
    const tip=await page.locator('#report-tooltip').textContent();
    assert(tip.includes('Nome esperado: '+commentPayload.attribute));
    assert(tip.includes('Nome encontrado: mock'));
    assert(tip.includes('Classificação: Desvio leve'));
    await page.keyboard.press('Escape');
    await page.locator('#expand').click();
    assert.match(await nameRow.locator('.attribute-panel').textContent(),/Nome esperado do atributo/);
    await page.locator('#clear').click();
    await page.locator('#collapse').click();
    await page.locator('#usage-more > summary').click();
    await page.locator('#comment-search').fill('needle-last-comment');
    assert.equal(await page.locator('#results .definition:visible').count(),1,'Global comment search finds later lines');
    await page.locator('#comment-search').fill('no-synthetic-match');
    assert.equal(await page.locator('#results .definition:visible').count(),0);
    await page.locator('#clear').click();
    assert.equal(await page.locator('#comment-search').inputValue(),'');
    await page.locator('#usage-findings').selectOption('commentCritical');
    assert.equal(await page.locator('#results .definition:visible').count(),1,'Definition comment critical filter');
    const summary=page.locator('#results .definition:visible > summary');
    assert.match(await summary.textContent(),/1 comentários críticos/);
    assert.match(await summary.textContent(),/1 comentários com desvio leve/);
    assert.match(await summary.textContent(),/1 comentários indeterminados/);
    await page.locator('#comment-class').selectOption('Critico');
    await page.locator('#mock-class').selectOption('Critico');
    await page.locator('#expand').click();
    const commentCard=page.locator('#results .definition:visible .invoker:visible');
    assert.equal(await commentCard.count(),1);
    assert.match(await page.locator('#results .definition:visible > summary .def-total').textContent(),/^1 de \d+ HTTPInvokers$/);
    assert.match(await commentCard.locator('.comment-viewer > summary').textContent(),/Comentário original.*Crítico/);
    assert.match(await commentCard.textContent(),/Blocos: 4 · válidos: 1 · inválidos: 2 · indeterminados: 1/);
    const finding2=commentCard.locator('.comment-block-finding').filter({hasText:'Bloco 2 · Crítico'});
    assert.match(await finding2.locator('p').textContent(),/Vírgula excedente/);
    const viewer=commentCard.locator('.comment-viewer');
    assert.equal(await viewer.locator('.comment-preview').count(),0,'Lazy viewer before opening');
    await commentCard.locator('.comment-viewer > summary').click();
    await viewer.locator('.comment-preview').waitFor();
    assert.equal(await viewer.locator('.endpoint-code-line').count(),500,'Bounded comment page');
    assert.equal(await viewer.locator('[data-line="1"] code').textContent(),firstLine,'Original text displayed with mixed line endings');
    assert.equal(await viewer.locator('[data-line="1"] .comment-block-critical').textContent(),earlyBad,'Highlight only the invalid block, not valid JSON or surrounding text');
    assert.equal(await viewer.locator('[data-line="2"] .comment-block-unknown').textContent(),uncertainBlock,'Unknown block has a different highlight');
    assert.equal(await commentCard.locator('img[src="x"]').count(),0,'Comment original is never rendered as HTML');
    await viewer.getByRole('button',{name:'Próxima página',exact:true}).click();
    assert.equal(await viewer.locator('.endpoint-line-number').first().textContent(),'501');
    await viewer.getByRole('button',{name:'Página anterior',exact:true}).click();
    assert.equal(await viewer.locator('.endpoint-line-number').first().textContent(),'1');
    const commentSearch=viewer.getByRole('searchbox',{name:'Pesquisar no comentário'});
    await commentSearch.fill('needle-last-comment');
    assert.equal(await viewer.locator('.endpoint-code-line').count(),1,'Search covers entire comment, including later pages');
    assert.equal(await viewer.locator('.endpoint-code-line code').textContent(),'needle-last-comment');
    await commentSearch.fill('nenhum-resultado-sintetico');
    assert.equal(await viewer.locator('.endpoint-code-line').count(),0);
    assert.match(await viewer.locator('.comment-preview').textContent(),/Nenhuma linha/);
    await commentCard.getByRole('button',{name:'Ir ao bloco 4',exact:true}).click();
    assert.equal(await commentSearch.inputValue(),'','Jump clears search');
    const destination=viewer.locator('.comment-current-line');
    assert.equal(await destination.locator('.endpoint-line-number').textContent(),'1003');
    assert.equal(await destination.locator('.comment-block-critical').textContent(),lateBad);
    assert.equal(await destination.evaluate(n=>n===document.activeElement),true,'Jump focuses the target line');
    assert.match(await viewer.locator('.comment-page-controls').textContent(),/Página 3 de 3/);
    // Capture exact argument sent to the shared clipboard helper (without OS newline normalization).
    await page.evaluate(()=>{Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async value=>{window.__commentClipboardProbe=value;}}});});
    await viewer.getByRole('button',{name:'Copiar comentário integral',exact:true}).click();
    await viewer.getByText('Copiado.',{exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.__commentClipboardProbe),commentRaw,'Integral clipboard argument preserves CRLF, LF, emoji and text outside visible page');
    // Shared manual fallback remains usable if both clipboard APIs are denied.
    await page.evaluate(()=>{Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async()=>{throw Error('denied');}}});document.execCommand=()=>false;});
    await viewer.getByRole('button',{name:'Copiar comentário integral',exact:true}).click();
    const fallback=viewer.getByRole('textbox',{name:'Conteúdo integral para copiar manualmente'});
    await fallback.waitFor();
    assert.equal(await fallback.inputValue(),commentRaw.replace(/\r\n|\r/g,'\n'),'Manual fallback contains all lines (textarea normalizes line endings)');
    await page.locator('#clear').click();
    await page.locator('#usage-findings').selectOption('commentMinor');
    assert.equal(await page.locator('#results .definition:visible').count(),1);
    await page.locator('#comment-class').selectOption('DesvioLeve');
    await page.locator('#expand').click();
    const missingCard=page.locator('#results .definition:visible .invoker:visible');
    assert.equal(await missingCard.count(),1);
    assert.match(await missingCard.textContent(),/Comentário ausente ou vazio/);
    assert.equal(await missingCard.locator('.comment-viewer').count(),0,'No fabricated original for missing comment');
    await page.locator('#clear').click();
    await page.locator('#usage-findings').selectOption('commentUnknown');
    assert(await page.locator('#results .definition:visible').count()>0);
    await page.locator('#critical-shortcut').click();
    assert(await page.locator('#results .definition:visible').filter({hasText:'Invoker'}).count()>0);
    assert.equal(await page.locator('#overview').textContent(),overviewBefore,'Comment filters do not recalculate metrics');
  }finally{fs.rmSync(commentView,{force:true});}
  const integrated=process.env.BC_TEST_ENDPOINT_REPORT;
  assert(integrated,'Fixture integrada obrigatória');
  await page.goto(pathToFileURL(integrated).href);
  await assertCentralLink('../../../../../index.html');
  assert(await page.locator('#visao').isVisible());
  assert(await page.locator('#endpoint-module').isVisible());
  for(const [id,label] of [['endpoint-overview','Indicadores'],['endpoint-definitions','Definitions e Endpoints'],['endpoint-diagnostics','Cobertura e diagnósticos'],['endpoint-references','Diagnóstico e correção']]) {
    assert.equal(await page.locator('#'+id+' h2').first().textContent(),label);
    const link=page.locator('.sidebar nav a[href="#'+id+'"]');
    const ordinal=String(['endpoint-overview','endpoint-definitions','endpoint-diagnostics','endpoint-references'].indexOf(id)+1).padStart(2,'0');
    assert.equal(await link.locator('.nav-num').textContent(),ordinal);
    assert.equal(await link.textContent(),ordinal+label);
  }
  assert.match(await page.locator('#endpoint-status').textContent(),/Identificador: Mock/);
  // Endpoint-only synthetic contract: reuse the comment explorer even without a usage payload.
  const endpointCommentPath=integrated+'.endpoint-comment.html';
  const endpointCommentHtml=fs.readFileSync(integrated,'utf8');
  const endpointCommentMatch=endpointCommentHtml.match(/id="report-data">([A-Za-z0-9+/=]+)<\/script>/);
  assert(endpointCommentMatch);
  const endpointCommentPayload=JSON.parse(Buffer.from(endpointCommentMatch[1],'base64').toString('utf8'));
  endpointCommentPayload.scope='Endpoints';endpointCommentPayload.usage=null;
  const endpointDef=endpointCommentPayload.endpoints.folders.flatMap(f=>f.definitions).find(d=>d.name==='MockSynthetic');
  const endpointComment=endpointDef.endpoints.find(ep=>ep.name==='MockSyntheticOperation1');
  assert.equal(endpointComment.commentClassification,'Indeterminado');
  assert.equal(endpointComment.comment.evidenceState,'Unknown');
  const endpointCommentRaw='codstatus 200 {"x":1}\ncodstatus 500 {"x":2,}';
  endpointComment.commentClassification='Critico';endpointComment.mockClassification='Critico';
  endpointComment.comment={classification:'Critico',evidenceState:'Present',original:endpointCommentRaw,blockCount:2,validCount:1,invalidCount:1,unknownCount:0,guidance:'Um bloco inválido.',blocks:[{index:1,offset:endpointCommentRaw.indexOf('{'),length:7,classification:'Aderente',reason:'JSON válido'},{index:2,offset:endpointCommentRaw.lastIndexOf('{'),length:8,classification:'Critico',reason:'Vírgula excedente'}]};
  const endpointOther=endpointDef.endpoints.find(ep=>ep.name==='MockSyntheticOperation2');
  endpointOther.commentClassification='NaoAplicavel';endpointOther.mockClassification=endpointOther.configurationClassification;
  endpointOther.comment={classification:'NaoAplicavel',evidenceState:'Present',original:'conventional-comment-marker',blockCount:0,validCount:0,invalidCount:0,unknownCount:0,blocks:[],guidance:'Validacao JSON nao aplicavel a este atributo.'};
  const counts=endpointCommentPayload.endpoints.counts;
  counts.commentUnknown-=2;counts.commentCritical++;counts.commentNotApplicable++;
  counts.mockUnknown-=2;counts.mockCritical++;counts.mockAdherent++;
  fs.writeFileSync(endpointCommentPath,endpointCommentHtml.replace(endpointCommentMatch[1],Buffer.from(JSON.stringify(endpointCommentPayload),'utf8').toString('base64')));
  try{
    await page.goto(pathToFileURL(endpointCommentPath).href);
    assert(await page.locator('#visao').isHidden(),'Endpoint-only report');
    assert.deepEqual(await page.locator('#endpoint-comment-critical-shortcut').evaluate(shortcutStyle),await page.locator('#endpoint-comment-unknown-shortcut').evaluate(shortcutStyle));
    await page.locator('#endpoint-comment-critical-shortcut').click();
    assert.equal(await page.locator('#endpoint-filter-commentClass').inputValue(),'Critico');
    await page.locator('#endpoint-filter-commentText').fill('codstatus 500');
    assert.equal(await page.locator('#endpoint-results .endpoint-definition').count(),1);
    await page.locator('#endpoint-results .endpoint-definition > summary').click();
    const epCommentCard=page.locator('#endpoint-results article.invoker');
    assert.equal(await epCommentCard.count(),1);
    assert.match(await epCommentCard.locator('.comment-viewer > summary').textContent(),/Comentário original.*Crítico/);
    assert.match(await page.locator('#endpoint-results .def-total').textContent(),/^1 de \d+ RESTEndpoints$/);
    assert.match(await epCommentCard.textContent(),/Comentário do RESTEndpoint/);
    await epCommentCard.getByRole('button',{name:'Ir ao bloco 2',exact:true}).click();
    assert.equal(await epCommentCard.locator('.comment-block-critical').textContent(),'{"x":2,}');
    await page.locator('#endpoint-chips').getByRole('button',{name:'Remover filtro: Pesquisar conteúdo dos comentários',exact:true}).click();
    assert.equal(await page.locator('#endpoint-filter-commentText').inputValue(),'');
    assert.equal(await page.locator('#endpoint-filter-commentClass').inputValue(),'Critico');
    await page.locator('#endpoint-clear').click();
    await page.locator('#endpoint-filter-commentText').fill('conventional-comment-marker');
    await page.locator('#endpoint-filter-commentClass').selectOption('NaoAplicavel');
    await page.locator('#endpoint-results .endpoint-definition').evaluate(e=>e.open=true);
    const conventionalCard=page.locator('#endpoint-results article.invoker');
    assert.equal(await conventionalCard.count(),1);
    await conventionalCard.locator('.comment-viewer > summary').click();
    await conventionalCard.locator('.comment-preview').waitFor();
    assert.equal(await conventionalCard.locator('.comment-preview code').textContent(),'conventional-comment-marker');
    await page.locator('#endpoint-clear').click();
    await page.locator('#endpoint-findings').selectOption('Critico');
    assert(await page.locator('#endpoint-results article.invoker').filter({hasText:'MockSyntheticOperation1'}).count()>0,'Comment critical included in cross-cutting findings');
  }finally{fs.rmSync(endpointCommentPath,{force:true});}
  await page.goto(pathToFileURL(integrated).href);
  const metrics=await page.locator('#endpoint-metrics').textContent();
  // Keyboard entry, visible focus and named landmarks/controls.
  await page.emulateMedia({reducedMotion:'reduce'});
  assert.equal(await page.evaluate(()=>getComputedStyle(document.documentElement).scrollBehavior),'auto');
  await page.getByRole('link',{name:'Ir ao conteúdo do relatório'}).focus();
  await page.keyboard.press('Enter');
  await page.waitForURL(u=>u.hash==='#report-main',{timeout:3000});
  assert.equal(await page.evaluate(()=>document.activeElement.id),'report-main');
  assert(await page.getByRole('navigation',{name:'Navegação do relatório'}).isVisible());
  for(const filter of await page.locator('#endpoint-filters input,#endpoint-filters select').all()){
    assert(await filter.evaluate(el=>Array.from(el.labels||[]).some(l=>l.textContent.trim().length>0)),'Accessible filter label');
  }
  const summary=page.locator('#endpoint-results .endpoint-definition > summary').first();
  await summary.focus();
  const outline=await summary.evaluate(el=>({style:getComputedStyle(el).outlineStyle,width:getComputedStyle(el).outlineWidth}));
  assert.notEqual(outline.style,'none');
  assert(parseFloat(outline.width)>=2);
  assert(await page.locator('#endpoint-references').isVisible());
  assert.equal(await page.locator('#endpoint-manual-link').getAttribute('href'),'../../../../../manuais/configuracao-endpoints-mock/index.html#correcao');
  assert.match(await page.locator('#endpoint-references').textContent(),/EMC-008/);
  const refsLink=page.locator('.sidebar nav a[href="#endpoint-references"]');
  await refsLink.focus();await page.keyboard.press('Enter');
  await page.waitForURL(u=>u.hash==='#endpoint-references',{timeout:3000});
  assert.equal(await refsLink.getAttribute('aria-current'),'location');
  assert.equal(await page.locator('.sidebar nav a[aria-current="location"]').count(),1);

  // Visual labels must not expose internal classification enums.
  for(const card of await page.locator('#endpoint-results .endpoint-definition').all()){
    const summary=await card.locator('summary').first().textContent();
    assert(!/DesvioLeve|Critico|ForaEscopo|Concluido|SemDados/.test(summary),'Visual classification vocabulary');
    const details=await card.locator('.detail-grid').first().textContent();
    assert(!/DesvioLeve|Critico/.test(details),'Visual detail classification vocabulary');
    for(const label of ['Nome da Definition','Tipo da Definition','Nome do arquivo ZIP','Caminho do arquivo ZIP']) assert(details.includes(label),'Endpoint identity label: '+label);
    assert.match(details,/Nome — classificação/);
  }
  // Independently exercise all controls against the existing synthetic fixture.
  const criticalTag=page.locator('#endpoint-results .field-alert.danger').first();
  const minorTag=page.locator('#endpoint-results .field-alert.warn').first();
  for(const [tag,expected] of [[criticalTag,/EMC-00[1357]/],[minorTag,/EMC-00[246]/]]){
    const parent=tag.locator('xpath=ancestor::details[contains(@class,"endpoint-definition")][1]');
    await parent.evaluate(el=>el.open=true);
    await tag.scrollIntoViewIfNeeded();
    await tag.focus();
    await page.locator('#report-tooltip:visible').waitFor();
    assert.match(await page.locator('#report-tooltip').textContent(),expected);
    await page.keyboard.press('Escape');
    assert(!(await page.locator('#report-tooltip').isVisible()));
  }
  assert.equal(await page.locator('#endpoint-results .reasons').count(),0);
  assert.match(metrics,/APIs convencionais/);
  assert.match(metrics,/Mocks declarados/);
  assert.match(metrics,/Possíveis inconsistências/);
  await page.locator('#endpoint-filter-purpose').selectOption('PossivelInconsistencia');
  const suspect=page.locator('#endpoint-results .endpoint-definition').first();
  await suspect.evaluate(e=>e.open=true);
  assert.match(await suspect.textContent(),/Possível inconsistência/);
  assert.match(await suspect.locator('summary').first().textContent(),/Erro crítico/);
  const evidenceTag=suspect.locator('article.invoker .field-alert.danger').first();
  await evidenceTag.focus();
  await page.locator('#report-tooltip:visible').waitFor();
  assert.match(await page.locator('#report-tooltip').textContent(),/Evidência interna/);
  assert.match(await page.locator('#report-tooltip').textContent(),/EMC-001/);
  await page.keyboard.press('Escape');
  await page.locator('#endpoint-clear').click();
  assert(await page.locator('#endpoint-results .endpoint-definition > summary').filter({hasText:'Fora do Escopo'}).count()>0,'Localized out-of-scope status');
  const findingFilter=page.locator('#endpoint-findings');
  assert(await findingFilter.isVisible());
  assert.equal(await findingFilter.locator('xpath=../..').getAttribute('id'),'endpoint-filters');
  const filterStyle=el=>{const s=getComputedStyle(el);return [s.height,s.padding,s.borderRadius,s.borderColor,s.fontSize];};
  assert.deepEqual(await findingFilter.evaluate(filterStyle),await page.locator('#endpoint-filter-purpose').evaluate(filterStyle),'Shared filter style');
  for(const mode of ['all','Critico','DesvioLeve']){
    await findingFilter.selectOption(mode);
    assert(await page.locator('#endpoint-results .endpoint-definition').count()>0,'Finding filter: '+mode);
    assert.equal(await page.locator('#endpoint-metrics').textContent(),metrics);
    assert.equal(await page.locator('#endpoint-results article.invoker').filter({hasText:'MockSyntheticOperation1'}).count(),0,'Adherent endpoint excluded');
  }
  await page.locator('#endpoint-clear').click();
  assert.equal(await findingFilter.inputValue(),'');
  const filterKeys=['purpose','directory','definition','endpoint','path','type','classification','definitionClass','endpointClass','pathClass','method','content','action','format','scope','error','commentClass','commentText','mockClass'];
  assert.equal(await page.locator('#endpoint-filters input,#endpoint-filters select').count(),filterKeys.length+1);
  const initialCount=await page.locator('#endpoint-results-count').textContent();
  assert.equal(await page.locator('#endpoint-more').evaluate(e=>e.open),false,'Endpoint complementary filters initially collapsed');
  await page.locator('#endpoint-more > summary').click();
  for(const key of filterKeys){
    const control=page.locator('#endpoint-filter-'+key);
    assert(await control.isVisible(),'Visible filter: '+key);
    if(await control.evaluate(e=>e.tagName==='INPUT')){
      await control.fill('xyz-no-match');
      assert.match(await page.locator('#endpoint-results').textContent(),/Nenhum registro corresponde/);
    }else{
      const values=await control.locator('option').evaluateAll(options=>options.map(o=>o.value).filter(Boolean));
      for(const value of values){
        await control.selectOption(value);
        const n=await page.locator('#endpoint-results .endpoint-definition').count();
        if(['commentClass','mockClass'].includes(key)&&n===0)assert.match(await page.locator('#endpoint-results').textContent(),/Nenhum registro corresponde/,'Valid zero-result classification');
        else assert(n>0,'Filter option: '+key+' '+value);
        assert.equal(await page.locator('#endpoint-metrics').textContent(),metrics);
      }
    }
    await page.locator('#endpoint-clear').click();
    assert.equal(await control.inputValue(),'','Clear '+key);
    assert.equal(await page.locator('#endpoint-results-count').textContent(),initialCount);
  }
  await page.locator('#endpoint-filter-definition').fill('MockSynthetic');
  await page.locator('#endpoint-filter-path').fill('/MockSyntheticOperation1');
  assert.equal(await page.locator('#endpoint-results .endpoint-definition').count(),1);
  assert.equal(await page.locator('#endpoint-results article.invoker').count(),1);
  await page.locator('#endpoint-clear').click();
  await page.locator('#endpoint-filter-endpoint').fill('MockSyntheticOperation1');
  assert.equal(await page.locator('#endpoint-results .endpoint-definition').count(),1);
  await page.locator('#endpoint-results .endpoint-definition').first().evaluate(e=>e.open=true);
  await page.locator('#endpoint-results .service summary').click();
  await page.locator('#endpoint-results .endpoint-code').waitFor();
  assert.match(await page.locator('#endpoint-results .endpoint-code').textContent(),/"value":1/);
  await page.getByRole('button',{name:'Formatado',exact:true}).click();
  assert(await page.locator('#endpoint-results .endpoint-token-string').count()>0);
  await page.locator('#endpoint-results input[aria-label="Pesquisar no responseBody"]').fill('value');
  assert(await page.locator('#endpoint-results .endpoint-code mark').count()>0);
  assert.equal(await page.locator('#endpoint-metrics').textContent(),metrics);
  await page.locator('#endpoint-results input[aria-label="Pesquisar no responseBody"]').fill('xyz-nao-existe');
  assert.equal(await page.locator('#endpoint-results .endpoint-code-line').count(),0);
  await page.locator('#endpoint-results input[aria-label="Pesquisar no responseBody"]').fill('');
  assert(await page.locator('#endpoint-results .endpoint-code-line').count()>0);
  await page.locator('#endpoint-filter-definition').fill('xyz-nao-existe');
  assert.match(await page.locator('#endpoint-results').textContent(),/Nenhum registro corresponde aos filtros/);
  assert.equal(await page.locator('#endpoint-metrics').textContent(),metrics);
  await page.locator('#endpoint-clear').click();
  // Generate a browser-only synthetic stress variant from the validated report shell.
  const stressPath=integrated+'.viewer-stress.html';
  const source=fs.readFileSync(integrated,'utf8');
  const payloadMatch=source.match(/id="report-data">([A-Za-z0-9+/=]+)<\/script>/);
  assert(payloadMatch,'Embedded report payload');
  // Verify the link resolves to the root in the normal and legacy directory layouts.
  const centralTemp=fs.mkdtempSync(path.join(require('node:os').tmpdir(),'bc-central-link-'));
  try{
    fs.writeFileSync(path.join(centralTemp,'index.html'),'<title>Central BC fixture</title><h1>Central BC fixture</h1>');
    for(const [layout,manualHref,expected] of [
      ['ferramentas/verificador-mock/runtime/relatorios/SYNTHETIC','../../../../../manuais/utilizacao-mocks/index.html','../../../../../index.html'],
      ['runtime/relatorios/SYNTHETIC','../../../manuais/utilizacao-mocks/index.html','../../../index.html']
    ]){
      const folder=path.join(centralTemp,layout);fs.mkdirSync(folder,{recursive:true});
      const fixture=JSON.parse(Buffer.from(payloadMatch[1],'base64').toString('utf8'));
      fixture.manualHref=manualHref;
      const reportPath=path.join(folder,'report.html');
      fs.writeFileSync(reportPath,source.replace(payloadMatch[1],Buffer.from(JSON.stringify(fixture),'utf8').toString('base64')));
      await page.goto(pathToFileURL(reportPath).href);
      await assertCentralLink(expected);
      const [portal]=await Promise.all([page.waitForEvent('popup'),page.locator('#central-link').click()]);
      await portal.waitForLoadState();
      assert.equal(fileURLToPath(portal.url()),path.join(centralTemp,'index.html'));
      assert.equal(await portal.title(),'Central BC fixture');
      await portal.close();
    }
  }finally{fs.rmSync(centralTemp,{recursive:true,force:true});}
  const stress=JSON.parse(Buffer.from(payloadMatch[1],'base64').toString('utf8'));
  const definition=stress.endpoints.folders.flatMap(f=>f.definitions).find(d=>d.name==='MockSynthetic');
  const endpoint=definition.endpoints.find(e=>e.name==='MockSyntheticOperation1');
  const longLine='x'.repeat(100000);
  const raw=Array.from({length:10000},(_,i)=>i===9999?'needle-last-line':i===5000?longLine:'line-'+i).join('\n');
  endpoint.properties.responseBody={state:'Presente',value:raw};
  endpoint.responseFormat='Texto';
  fs.writeFileSync(stressPath,source.replace(payloadMatch[1],Buffer.from(JSON.stringify(stress),'utf8').toString('base64')));
  try{
    await page.goto(pathToFileURL(stressPath).href);
    await page.locator('#endpoint-more > summary').click();
    await page.locator('#endpoint-filter-endpoint').fill('MockSyntheticOperation1');
    await page.locator('#endpoint-results .endpoint-definition').first().evaluate(e=>e.open=true);
    await page.locator('#endpoint-results .service summary').click();
    await page.locator('#endpoint-results .endpoint-code').waitFor();
    assert.equal(await page.locator('#endpoint-results .endpoint-code-line').count(),2000);
    await page.locator('#endpoint-results input[aria-label="Pesquisar no responseBody"]').fill('needle-last-line');
    assert.equal(await page.locator('#endpoint-results .endpoint-code-line').count(),1);
    assert.equal(await page.locator('#endpoint-results .endpoint-line-number').textContent(),'10000');
    await page.locator('#endpoint-results input[aria-label="Pesquisar no responseBody"]').fill(longLine.slice(0,30));
    assert.equal(await page.locator('#endpoint-results .endpoint-code-line code').textContent(),longLine);
    await page.getByRole('button',{name:'Copiar original',exact:true}).click();
    await page.evaluate(()=>{const t=document.createElement('textarea');t.id='viewer-copy-probe';document.body.append(t);t.focus();});
    await page.keyboard.press('Control+v');
    assert.equal(await page.locator('#viewer-copy-probe').inputValue(),raw,'Full clipboard beyond preview');
    assert(await page.getByRole('button',{name:'Formatado',exact:true}).isDisabled());
  }finally{fs.unlinkSync(stressPath);}
  // Exercise token fidelity, XML mixed content, and untrusted body rendering.
  const fidelityPath=integrated+'.fidelity.html';
  const fidelity=JSON.parse(Buffer.from(payloadMatch[1],'base64').toString('utf8'));
  const fidelityDef=fidelity.endpoints.folders.flatMap(f=>f.definitions).find(d=>d.name==='MockSynthetic');
  const jsonRaw='{"n":123456789012345678901,"n":2,"s":"<img src=x onerror=alert(1)>"}';
  const xmlRaw='<root>before <b/> after &amp; <script>alert(1)</script></root>';
  for(const [name,value,format] of [['MockSyntheticOperation1',jsonRaw,'JSON'],['MockSyntheticOperation2',xmlRaw,'XML']]){
    const ep=fidelityDef.endpoints.find(e=>e.name===name);
    ep.properties.responseBody={state:'Presente',value};
    ep.responseFormat=format;
  }
  fs.writeFileSync(fidelityPath,source.replace(payloadMatch[1],Buffer.from(JSON.stringify(fidelity),'utf8').toString('base64')));
  try{
    await page.goto(pathToFileURL(fidelityPath).href);
    await page.locator('#endpoint-more > summary').click();
    await page.locator('#endpoint-filter-endpoint').fill('MockSyntheticOperation1');
    await page.locator('#endpoint-results .endpoint-definition summary').first().focus();
    await page.keyboard.press('Enter');
    await page.locator('#endpoint-results .service summary').focus();
    await page.keyboard.press('Enter');
    await page.locator('#endpoint-results .endpoint-code').waitFor();
    await page.getByRole('button',{name:'Formatado',exact:true}).click();
    const pretty=(await page.locator('#endpoint-results .endpoint-code-line code').allTextContents()).join('\n');
    assert(pretty.includes('123456789012345678901'));
    assert.equal((pretty.match(/"n"/g)||[]).length,2);
    assert.equal(await page.locator('#endpoint-results img, #endpoint-results script').count(),0);
    await page.getByRole('button',{name:'Copiar formatado',exact:true}).click();
    await page.evaluate(()=>{const t=document.createElement('textarea');t.id='pretty-copy-probe';document.body.append(t);t.focus();});
    await page.keyboard.press('Control+v');
    assert.equal(await page.locator('#pretty-copy-probe').inputValue(),pretty);
    await page.evaluate(()=>{Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async()=>{throw Error('denied');}}});document.execCommand=()=>false;});
    await page.getByRole('button',{name:'Copiar original',exact:true}).click();
    const manualCopy=page.getByRole('textbox',{name:'Conteúdo integral para copiar manualmente'});
    await manualCopy.waitFor();
    assert.equal(await manualCopy.inputValue(),jsonRaw);
    assert.equal(await manualCopy.evaluate(e=>e.selectionEnd-e.selectionStart),jsonRaw.length);

    await page.locator('#endpoint-filter-endpoint').fill('MockSyntheticOperation2');
    await page.locator('#endpoint-results .endpoint-definition').first().evaluate(e=>e.open=true);
    await page.locator('#endpoint-results .service summary').click();
    await page.locator('#endpoint-results .endpoint-code').waitFor();
    assert.equal((await page.locator('#endpoint-results .endpoint-code-line code').allTextContents()).join('\n'),xmlRaw);
    assert(await page.locator('#endpoint-results .endpoint-token-tag').count()>0);
    assert(await page.getByRole('button',{name:'Formatado',exact:true}).isDisabled());
    assert.equal(await page.locator('#endpoint-results script').count(),0);
  }finally{fs.unlinkSync(fidelityPath);}
  // Partial composition: a failed engine must remain discoverable through navigation.
  for(const failedEngine of ['utilizacao','endpoints']){
    const partialPath=integrated+'.partial-'+failedEngine+'.html';
    const partial=JSON.parse(Buffer.from(payloadMatch[1],'base64').toString('utf8'));
    partial.failures=[{engine:failedEngine,status:'Falha',message:'Synthetic isolated failure'}];
    partial.executionStatus='Parcial';partial.exitCode=2;
    if(failedEngine==='utilizacao')partial.usage=null;else partial.endpoints=null;
    fs.writeFileSync(partialPath,source.replace(payloadMatch[1],Buffer.from(JSON.stringify(partial),'utf8').toString('base64')));
    try{
      await page.goto(pathToFileURL(partialPath).href);
      assert.equal(await page.locator('#endpoint-module').isVisible(),failedEngine==='utilizacao');
      assert.equal(await page.locator('#visao').isVisible(),failedEngine==='endpoints');
      assert(await page.locator('#composition-failures').isVisible());
      const link=page.locator('.sidebar nav a[href="#composition-failures"]');
      await link.focus();await page.keyboard.press('Enter');
      await page.waitForURL(u=>u.hash==='#composition-failures',{timeout:3000});
      assert.equal(await link.getAttribute('aria-current'),'location');
      assert.equal(await page.locator('.sidebar nav a[aria-current="location"]').count(),1);
      assert.match(await page.locator('#composition-alerts').textContent(),/Synthetic isolated failure/);
    }finally{fs.unlinkSync(partialPath);}
  }
  const perfPath=integrated+'.performance.html';
  assert(fs.existsSync(perfPath),'Reference workload HTML required');
  const perfStart=Date.now();
  await page.goto(pathToFileURL(perfPath).href);
  await page.locator('#endpoint-more > summary').click();
  await page.locator('#endpoint-results .endpoint-definition').first().waitFor();
  const openMs=Date.now()-perfStart;
  assert.equal(await page.locator('#endpoint-results .endpoint-definition').count(),200);
  assert.equal(await page.locator('#endpoint-results article.invoker').count(),2000);
  const domCount=await page.locator('*').count();
  const cdp=await ctx.newCDPSession(page);
  await cdp.send('Performance.enable');
  const heapBefore=(await cdp.send('Performance.getMetrics')).metrics.find(x=>x.name==='JSHeapUsedSize');
  const expandStart=Date.now();
  const expanded=page.locator('#endpoint-results .endpoint-definition > summary');
  for(let i=0;i<20;i++)await expanded.nth(i).click();
  assert.equal(await page.locator('#endpoint-results .endpoint-definition[open]').count(),20);
  const expandMs=Date.now()-expandStart;
  const heapAfter=(await cdp.send('Performance.getMetrics')).metrics.find(x=>x.name==='JSHeapUsedSize');
  assert(heapBefore&&heapAfter&&heapBefore.value>0&&heapAfter.value>0,'Edge JS heap metrics');
  console.log('PERF expansion: definitions=20 elapsedMs='+expandMs+' heapBeforeBytes='+heapBefore.value+' heapAfterBytes='+heapAfter.value);
  for(let i=0;i<20;i++)await expanded.nth(i).click();
  assert.equal(await page.locator('#endpoint-results .endpoint-definition[open]').count(),0);
  await cdp.detach();

  const filterStart=Date.now();
  await page.locator('#endpoint-filter-definition').fill('MockPerf200');
  assert.equal(await page.locator('#endpoint-results article.invoker').count(),10);
  await page.locator('#endpoint-filter-endpoint').fill('MockPerf200Operation10');
  assert.equal(await page.locator('#endpoint-results article.invoker').count(),1);
  const filterMs=Date.now()-filterStart;
  const clearStart=Date.now();
  await page.locator('#endpoint-clear').click();
  assert.equal(await page.locator('#endpoint-results article.invoker').count(),2000);
  console.log('PERF Edge: openMs='+openMs+' domCount='+domCount+' filterMs='+filterMs+' clearMs='+(Date.now()-clearStart)+' htmlBytes='+fs.statSync(perfPath).size);
  await page.goto(pathToFileURL(integrated+'.endpoints.html').href);
  await assertCentralLink('../../../../../index.html');
  assert.equal(await page.locator('#visao').isVisible(),false);
  assert(await page.locator('#endpoint-module').isVisible());
  await page.setViewportSize({width:390,height:844});
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),'Endpoints sem overflow horizontal');
  await page.goto(pathToFileURL(path.join(root,'manuais/utilizacao-mocks/index.html')).href);
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),'manual sem overflow horizontal');
  // Remediação: ícone do portal, quebra apenas visual e cópia literal nos dois HTMLs offline.
  const suggestionFixture=integrated+'.redesign.html';
  assert(fs.existsSync(suggestionFixture),'Redesign gerado pela execução real da fixture');
  await page.goto(pathToFileURL(suggestionFixture).href);
  const officialCentralLink=page.locator('aside a.central-link');
  assert.equal(await officialCentralLink.count(),1,'Link offline da Central BC preservado no relatório oficial');
  assert.equal(await officialCentralLink.getAttribute('href'),'../../../../../index.html');
  assert.equal(await officialCentralLink.getAttribute('target'),'_blank');
  assert.equal(await officialCentralLink.getAttribute('rel'),'noopener');
  try{
    const raw="%if(Synthetic.Mock->rawValue=='ALL' OR Synthetic.Mock->rawValue=='01','http://localhost:8443/apis/Mock"+'LongOperation'.repeat(90)+"','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')";
    for(const [file,redesign] of [[integrated,false],[suggestionFixture,true]]){
      await page.setViewportSize({width:1366,height:900});
      await page.goto(pathToFileURL(file).href);
      await page.evaluate(({raw,redesign})=>{
        Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async value=>{window.__suggestionCopied=value}}});
        const items=[{field:'Service > URL',state:'Deterministico',value:raw,guidance:'Validar no BC.'},{field:'Service path',state:'Dependente',value:'/MockSyntheticOperation',guidance:'Revisar consumidores.'},{field:'Input type',state:'Deterministico',value:'Hidden Field',guidance:'Selecionar.'},{field:'Comentário',state:'Indeterminado',guidance:'Revisar.'}];
        const current={'Service > URL':raw+'original','Service path':'/original'};
        const panel=redesign?suggestionSection(items,current):buildSuggestions(items,current);
        panel.id='test-suggestion-panel';
        if(redesign){const drawer=document.getElementById('dw');drawer.replaceChildren(panel);drawer.classList.add('open');drawer.setAttribute('aria-hidden','false')}
        else{document.querySelector('main').prepend(panel)}
      },{raw,redesign});
      const panel=page.locator('#test-suggestion-panel');
      assert.equal(await panel.locator('.suggestion-copy').count(),2,'Only copyable suggestions have an icon');
      assert(!(await panel.textContent()).includes(raw+'original'),'Service URL remediation must not repeat current expression');
      assert((await panel.textContent()).includes('/original'),'Other fields retain current value');
      const button=panel.getByRole('button',{name:'Copiar Service > URL sugerido',exact:true});
      assert.equal(await button.locator('svg').getAttribute('aria-hidden'),'true');
      for(const width of [1366,390]){
        await page.setViewportSize({width,height:900});
        const shapes=await panel.locator('.suggestion-code').evaluateAll(nodes=>nodes.map(n=>{const pre=n.querySelector('pre'),b=n.querySelector('button'),s=b.querySelector('svg'),pr=pre.getBoundingClientRect(),br=b.getBoundingClientRect(),sr=s.getBoundingClientRect(),nr=n.getBoundingClientRect();return {fits:pre.scrollWidth<=pre.clientWidth+2&&pr.right<=nr.right+2&&br.right<=pr.right,wrap:getComputedStyle(pre).whiteSpace,buttonWidth:br.width,buttonHeight:br.height,iconWidth:sr.width,iconHeight:sr.height,dx:Math.abs(br.x+br.width/2-sr.x-sr.width/2),dy:Math.abs(br.y+br.height/2-sr.y-sr.height/2)}}));
        for(const shape of shapes){assert(shape.fits,'Suggestion overflow at '+width);assert.equal(shape.wrap,'pre-wrap');assert.equal(shape.buttonWidth,38);assert.equal(shape.buttonHeight,38);assert.equal(shape.iconWidth,22);assert.equal(shape.iconHeight,22);assert(shape.dx<=1&&shape.dy<=1)}
      }
      assert.equal(await panel.locator('.suggestion-code pre').first().textContent(),raw,'Wrapping never changes literal suggestion');
      await button.click();
      await page.waitForFunction(value=>window.__suggestionCopied===value,raw);
      await page.waitForFunction(()=>document.querySelector('#test-suggestion-panel .suggestion-copy-status').textContent.includes('Copiado'));
      await panel.getByRole('button',{name:'Copiar Service path sugerido',exact:true}).click();
      await page.waitForFunction(()=>window.__suggestionCopied==='/MockSyntheticOperation');
      // Exercise file:// fallback without accessing the real system clipboard.
      await page.evaluate(()=>{Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async()=>{throw Error('denied')}}});document.execCommand=command=>{if(command!=='copy')return false;window.__fallbackCopied=document.activeElement.value;return true}});
      await button.click();
      await page.waitForFunction(value=>window.__fallbackCopied===value,raw);
    }
  }finally{ /* Preservar o redesign efetivamente gerado para publicação em CI. */ }
  await ctx.close();
  const touch=await browser.newContext({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
  await touch.route('http**',route=>{external.push(route.request().url());return route.abort();});
  const mobile=await touch.newPage();
  mobile.on('pageerror',e=>errors.push(e.message));
  await mobile.goto(pathToFileURL(path.join(root,'manuais/utilizacao-mocks/index.html')).href);
  const mobileTerm=mobile.locator('[data-term]').first();
  await mobileTerm.locator('button').tap();
  assert(await mobileTerm.locator('.term-panel').isVisible(),'popover toque');
  await mobileTerm.locator('button').tap();
  assert.equal(await mobileTerm.locator('.term-panel').isVisible(),false);
  await touch.close();
  // Verificar links locais, ativos e âncoras renderizados, inclusive termos dinâmicos.
  const linksContext=await browser.newContext();
  try {
    await linksContext.route('http**',route=>{external.push(route.request().url());return route.abort();});
    const linkPage=await linksContext.newPage();
    linkPage.on('pageerror',e=>errors.push(e.message));
    const idsByPath=new Map(),links=[];
    await linkPage.goto(pathToFileURL(path.join(root,'index.html')).href);
    const catalog=await linkPage.evaluate(()=>window.BC_CATALOGO.map(x=>x.pagina));
    assert.equal(new Set(catalog).size,catalog.length,'Páginas únicas no catálogo');
    for(const relative of catalog){
      const absolute=path.resolve(root,relative);
      await linkPage.goto(pathToFileURL(absolute).href);
      // Every shared copy button must display a centered, proportional, accessible icon.
      for(const button of await linkPage.locator('.copy-button').all()){
        const shape=await button.evaluate(el=>{
          const svg=el.querySelector('svg');
          if(!svg)return null;
          const b=el.getBoundingClientRect(),s=svg.getBoundingClientRect(),style=getComputedStyle(el);
          const luminance=color=>{const rgb=color.match(/[\d.]+/g).slice(0,3).map(x=>Number(x)/255).map(x=>x<=0.04045?x/12.92:((x+0.055)/1.055)**2.4);return rgb[0]*0.2126+rgb[1]*0.7152+rgb[2]*0.0722;};
          const a=luminance(style.color),c=luminance(style.backgroundColor);
          return {width:b.width,height:b.height,iconWidth:s.width,iconHeight:s.height,dx:Math.abs(b.x+b.width/2-s.x-s.width/2),dy:Math.abs(b.y+b.height/2-s.y-s.height/2),radius:style.borderRadius,contrast:(Math.max(a,c)+0.05)/(Math.min(a,c)+0.05),label:el.getAttribute('aria-label'),hidden:svg.getAttribute('aria-hidden'),stroke:getComputedStyle(svg).stroke,ink:style.color};
        });
        assert(shape,'Copy icon missing: '+relative);
        assert.equal(shape.width,38);assert.equal(shape.height,38);
        assert.equal(shape.radius,'7px');
        assert.equal(shape.iconWidth,22);assert.equal(shape.iconHeight,22);
        assert(shape.dx<=1&&shape.dy<=1,'Copy icon not centered: '+relative);
        assert(shape.contrast>=4.5,'Copy icon contrast: '+relative);
        assert(shape.label&&shape.hidden==='true'&&shape.stroke===shape.ink,'Copy icon semantics: '+relative);
      }
      const snapshot=await linkPage.evaluate(()=>({
        ids:Array.from(document.querySelectorAll('[id]'),x=>x.id),
        links:Array.from(document.querySelectorAll('a[href],script[src],link[href]'),x=>x.href||x.src)
      }));
      assert.equal(new Set(snapshot.ids).size,snapshot.ids.length,'IDs únicos: '+relative);
      idsByPath.set(absolute,new Set(snapshot.ids));
      for(const url of snapshot.links) links.push({relative,url});
    }
    let checked=0;
    for(const {relative,url} of links){
      const target=new URL(url);
      if(target.protocol==='http:'||target.protocol==='https:')continue;
      assert.equal(target.protocol,'file:','Protocolo local esperado: '+relative);
      const filename=path.resolve(fileURLToPath(target));
      assert(!path.relative(root,filename).startsWith('..'+path.sep),'Referência fora do portal: '+relative);
      assert(fs.existsSync(filename),'Referência local inexistente: '+relative+' -> '+url);
      if(target.hash){
        assert(idsByPath.has(filename),'Página de âncora ausente do catálogo: '+relative+' -> '+url);
        assert(idsByPath.get(filename).has(decodeURIComponent(target.hash.slice(1))),'Âncora inexistente: '+relative+' -> '+url);
      }
      checked++;
    }
    assert(checked>=60,'Cobertura de referências locais');
    console.log('PASS: '+checked+' referências locais renderizadas, incluindo ativos e âncoras do catálogo/glossário.');
  }finally{await linksContext.close();}
  assert.deepEqual(errors,[]);
  assert.deepEqual(external,[]);
  console.log('PASS: portal file://, glossário, hover/foco/Escape/toque, filtros do relatório, injeção, ajuda, cópia para clipboard e viewport móvel; sem solicitações HTTP.');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
