'use strict';
(() => {
 const body=document.body, base=body.dataset.root, current=body.dataset.module, nav=document.getElementById('nav');
 let category='';
 for(const item of window.BC_CATALOGO||[]){
   if(category!==item.categoria){category=item.categoria;const h=document.createElement('div');h.className='nav-title';h.textContent=category;nav.append(h);}
   const a=document.createElement('a');a.href=base+item.pagina;a.textContent=item.titulo;if(item.id===current)a.setAttribute('aria-current','page');nav.append(a);
 }
 for(const box of document.querySelectorAll('[data-catalog]')){
   for(const item of (window.BC_CATALOGO||[]).filter(x=>x.tipo==='manual'||x.tipo==='ferramenta'||x.tipo==='configuracao')){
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
 const list=document.getElementById('termos');if(list){
  for(const term of window.BC_TERMOS||[]){const article=document.createElement('article');article.className='card';article.id=term.id;const h=document.createElement('h2');h.textContent=term.nome;const p=document.createElement('p');p.textContent=term.detalhe;const a=document.createElement('a');a.href=base+term.link;a.textContent='Procedimento relacionado';article.append(h,p,a);list.append(article);}
 }
})();
