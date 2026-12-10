'use strict';
(() => {
 const body=document.body, base=body.dataset.root, current=body.dataset.module, nav=document.getElementById('nav');
 let category='';
 for(const item of window.BC_CATALOGO||[]){
   if(category!==item.categoria){category=item.categoria;const h=document.createElement('div');h.className='nav-title';h.textContent=category;nav.append(h);}
   const a=document.createElement('a');a.href=base+item.pagina;a.textContent=item.titulo;if(item.id===current)a.setAttribute('aria-current','page');nav.append(a);
 }
 for(const box of document.querySelectorAll('[data-catalog]')){
   for(const item of (window.BC_CATALOGO||[]).filter(x=>x.tipo==='manual'||x.tipo==='ferramenta'||x.tipo==='configuracao'||x.tipo==='orientacao')){
     const card=document.createElement('article');card.className='card';
     const type=document.createElement('span');type.className='badge';type.textContent=item.categoria;
     const h=document.createElement('h3'),a=document.createElement('a');a.href=base+item.pagina;a.textContent=item.titulo;h.append(a);
     const p=document.createElement('p');p.textContent=item.descricao;card.append(type,h,p);box.append(card);
   }
 }
 for(const holder of document.querySelectorAll('[data-term]')){
   const term=(window.BC_TERMOS||[]).find(x=>x.id===holder.dataset.term);if(!term)continue;
   const button=document.createElement('button');button.type='button';button.textContent=term.nome;button.setAttribute('aria-expanded','false');
   const panel=document.createElement('span');panel.className='term-panel';panel.hidden=true;panel.id='term-panel-'+term.id+'-'+Math.random().toString(36).slice(2);
   button.setAttribute('aria-controls',panel.id);
   const p=document.createElement('span');p.textContent=term.resumo+' ';const a=document.createElement('a');a.href=base+'glossario/index.html#'+term.id;a.textContent='Ver glossário';panel.append(p,a);
   holder.classList.add('term');holder.replaceChildren(button,panel);
   function toggle(open){panel.hidden=!open;button.setAttribute('aria-expanded',String(open));}
   let pinned=false, dismissed=false, pointerFocus=false;
   button.addEventListener('pointerdown',e=>{pointerFocus=e.pointerType==='touch'||e.pointerType==='pen';});
   button.addEventListener('click',()=>{pointerFocus=false;if(pinned){pinned=false;dismissed=true;toggle(false);}else{pinned=true;dismissed=false;toggle(true);}});
   holder.addEventListener('focusin',()=>{if(!dismissed&&!pointerFocus)toggle(true);});
   button.addEventListener('pointercancel',()=>{pointerFocus=false;});
   holder.addEventListener('focusout',e=>{if(!holder.contains(e.relatedTarget)){pinned=false;dismissed=false;toggle(false);}});
   holder.addEventListener('pointerenter',e=>{if(e.pointerType==='mouse'&&!dismissed)toggle(true);});
   holder.addEventListener('pointerleave',()=>{if(!pinned&&!holder.contains(document.activeElement))toggle(false);dismissed=false;});
   holder.addEventListener('keydown',e=>{if(e.key==='Escape'){e.preventDefault();pinned=false;dismissed=true;toggle(false);button.focus();}});
   document.addEventListener('click',e=>{if(!holder.contains(e.target)){pinned=false;dismissed=false;toggle(false);}});
 }
 // Componente reutilizável para trechos explicitamente marcados com data-copy.
 // Para a expressão Skye, eliminar apenas quebras de apresentação e sua indentação.
 function copyValue(pre){
   const source=(pre.querySelector('code')||pre).textContent;
   if(pre.dataset.copy!=='skye-url')return source;
   return source.replace(/,\s*\r?\n[ \t]*/g,',').replace(/[ \t]*\r?\n[ \t]*/g,' ').trim();
 }
 function legacyCopy(value,button){
   const area=document.createElement('textarea');area.value=value;
   area.readOnly=true;area.className='copy-temporary';area.setAttribute('aria-label','Texto para copiar');
   const selection=document.getSelection(),ranges=[];
   if(selection)for(let i=0;i<selection.rangeCount;i++)ranges.push(selection.getRangeAt(i).cloneRange());
   document.body.append(area);
   let copied=false;
   try{area.focus({preventScroll:true});area.select();area.setSelectionRange(0,value.length);copied=document.execCommand('copy');}
   catch(_){copied=false;}
   finally{area.remove();button.focus({preventScroll:true});if(selection&&ranges.length){selection.removeAllRanges();for(const range of ranges)selection.addRange(range);}}
   return copied;
 }
 for(const pre of document.querySelectorAll('pre[data-copy]')){
   const wrapper=document.createElement('div');wrapper.className='copy-block';
   pre.before(wrapper);wrapper.append(pre);
   const button=document.createElement('button');button.type='button';button.className='copy-button';
   const label=pre.dataset.copyLabel||'Copiar código';
   button.setAttribute('aria-label',label);button.title=label;
   const ns='http://www.w3.org/2000/svg';
   const icon=document.createElementNS(ns,'svg');
   for(const [key,val] of Object.entries({'viewBox':'0 0 24 24','aria-hidden':'true','focusable':'false','fill':'none','stroke':'currentColor','stroke-width':'2','stroke-linecap':'round','stroke-linejoin':'round'}))icon.setAttribute(key,val);
   // Centered overlapping sheets: the conventional copy-to-clipboard symbol.
   const front=document.createElementNS(ns,'rect');
   for(const [key,val] of Object.entries({x:8,y:8,width:12,height:12,rx:2}))front.setAttribute(key,val);
   const back=document.createElementNS(ns,'path');back.setAttribute('d','M16 5V4H6a2 2 0 0 0-2 2v10h1');
   icon.append(back,front);button.append(icon);
   const status=document.createElement('span');status.className='copy-status';status.setAttribute('role','status');status.setAttribute('aria-live','polite');
   wrapper.append(button,status);
   let timeout;
   button.addEventListener('click',async()=>{
     clearTimeout(timeout);
     const old=wrapper.querySelector('.copy-manual');if(old)old.remove();
     const value=copyValue(pre);
     let copied=false;
     if(navigator.clipboard&&typeof navigator.clipboard.writeText==='function'){
       try{await navigator.clipboard.writeText(value);copied=true;}catch(_){/* fallback para file:// ou permissão negada */}
     }
     if(!copied)copied=legacyCopy(value,button);
     button.classList.toggle('copied',copied);
     status.textContent=copied?'Copiado!':'Cópia automática indisponível. Selecione e copie o texto abaixo.';
     if(copied){timeout=setTimeout(()=>{status.textContent='';button.classList.remove('copied');},2500);}
     else{
       const area=document.createElement('textarea');area.className='copy-manual';area.readOnly=true;area.value=value;area.setAttribute('aria-label',pre.dataset.copy==='skye-url'?'Comando em uma linha para copiar manualmente':'Código para copiar manualmente');wrapper.append(area);area.focus();area.select();
     }
   });
 }
 const list=document.getElementById('termos');if(list){
  const terms=window.BC_TERMOS||[];
  const normalize=value=>String(value).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
  const entries=[];
  for(const term of terms){const article=document.createElement('article');article.className='card';article.id=term.id;const h=document.createElement('h2');h.textContent=term.nome;const p=document.createElement('p');p.textContent=term.detalhe;const a=document.createElement('a');a.href=base+term.link;a.textContent='Procedimento relacionado';article.append(h,p,a);list.append(article);entries.push({article,text:normalize([term.id,term.nome,term.resumo,term.detalhe].join(' '))});}
  const search=document.getElementById('term-search'),clear=document.getElementById('term-clear'),count=document.getElementById('term-count'),empty=document.getElementById('term-empty'),panel=document.getElementById('glossary-search');
  if(search&&clear&&count&&empty&&panel){
    panel.hidden=false;
    function filter(){
      const words=normalize(search.value).trim().split(/\s+/).filter(Boolean);
      let visible=0;
      for(const entry of entries){const show=words.every(word=>entry.text.includes(word));entry.article.hidden=!show;if(show)visible++;}
      count.textContent=visible+' de '+entries.length+' termos';
      empty.hidden=visible!==0;
    }
    search.addEventListener('input',filter);
    clear.addEventListener('click',()=>{search.value='';filter();search.focus();});
    function revealAnchor(){
      let id;try{id=decodeURIComponent(location.hash.slice(1));}catch(_){return;}
      const entry=entries.find(x=>x.article.id===id);
      if(entry){if(entry.article.hidden){search.value='';filter();}entry.article.scrollIntoView();}
    }
    window.addEventListener('hashchange',revealAnchor);
    filter();if(location.hash)revealAnchor();
  }
 }
})();
