/* Authenticated document previews work in Android WebView without a PDF plugin. */
window.miellJobDocuments=async function(root,jobId,editable){
  const names={instruction:'Pracovná inštrukcia',alert:'Quality alert'};
  const token=()=>localStorage.getItem('dochadzka_token')||'';
  const base=`/quality/api/jobs/${jobId}/documents`;
  async function request(url,opt={}){
    const r=await fetch(url,{...opt,headers:{...opt.headers,Authorization:'Bearer '+token()}});
    if(!r.ok){let d={};try{d=await r.json()}catch{};throw new Error(d.detail||`HTTP ${r.status}`)}return r;
  }
  function text(tag,value){const e=document.createElement(tag);e.textContent=value;if(tag==='small'&&value.includes(' · '))e.translate=false;return e}
  function button(label,action){const b=text('button',label);b.type='button';b.className='btn';b.onclick=action;return b}
  async function preview(doc){
    const dialog=document.createElement('dialog');dialog.style.cssText='width:96vw;max-width:1200px;max-height:94vh;padding:12px;border:1px solid #dae5dc;border-radius:12px;';
    const toolbar=document.createElement('div');toolbar.style.cssText='display:flex;flex-wrap:wrap;gap:8px;align-items:center;position:sticky;top:0;background:white;padding:8px;z-index:1';
    let current=1,objectURL=null,sequence=0;
    const status=text('span',''),body=document.createElement('div'),img=document.createElement('img');img.alt=names[doc.kind];img.style.cssText='width:100%;height:auto;display:block';body.style.overflow='auto';body.append(img);
    const close=button('Zavrieť',()=>dialog.close()),prev=button('←',()=>load(current-1)),next=button('→',()=>load(current+1));
    const zoom=button('Zväčšiť',()=>{img.style.width=img.style.width==='1600px'?'100%':'1600px'});
    toolbar.append(text('strong',MiellI18n.t(names[doc.kind])+' · '+doc.filename),prev,status,next,zoom,close);dialog.append(toolbar,body);document.body.append(dialog);
    dialog.addEventListener('close',()=>{sequence++;if(objectURL)URL.revokeObjectURL(objectURL);dialog.remove()},{once:true});
    dialog.addEventListener('click',e=>{if(e.target===dialog){const r=dialog.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)dialog.close()}});
    async function load(n){
      if(n<1||n>doc.pages)return;current=n;const seq=++sequence;prev.disabled=next.disabled=true;status.textContent='Načítavam…';img.hidden=true;
      try{const r=await request(`${base}/${doc.kind}/pages/${n}?revision=${encodeURIComponent(doc.revision)}`);const blob=await r.blob();if(seq!==sequence||!dialog.open)return;
        if(objectURL)URL.revokeObjectURL(objectURL);objectURL=URL.createObjectURL(blob);img.src=objectURL;img.hidden=false;status.textContent=`Strana ${n} / ${doc.pages}`;
      }catch(e){if(seq===sequence)status.textContent=e.message}finally{if(seq===sequence){prev.disabled=n<=1;next.disabled=n>=doc.pages}}
    }
    dialog.showModal();await load(1);
  }
  async function load(){
    root.replaceChildren(text('p','Načítavam dokumenty…'));
    try{
      const data=await (await request(base)).json();if(!root.isConnected)return;
      const wrap=document.createElement('div');wrap.className='panel-body';wrap.append(text('h3','Dokumenty zákazky'));
      for(const kind of ['instruction','alert']){
        const doc=data.documents.find(d=>d.kind===kind),row=document.createElement('div');row.style.cssText='display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:10px 0';
        row.append(text('strong',names[kind]));
        if(doc){row.append(button('Zobraziť',()=>preview(doc)),text('small',doc.filename+' · '+new Date(doc.uploaded_at).toLocaleString('sk-SK')))}else row.append(text('small','Zatiaľ nenahrané'));
        if(editable){
          const input=document.createElement('input');input.type='file';input.accept='.pdf,.png,.jpg,.jpeg';input.hidden=true;
          const upload=button(doc?'Nahradiť súbor':'Nahrať súbor',()=>input.click());const message=text('span','');message.setAttribute('role','status');
          input.onchange=async()=>{const file=input.files[0];if(!file)return;if(file.size>10*1024*1024){message.textContent='Maximálna veľkosť je 10 MB.';return}
            upload.disabled=true;message.textContent='Nahrávam…';try{await request(`${base}/${kind}`,{method:'PUT',headers:{'Content-Type':'application/octet-stream','X-Filename':encodeURIComponent(file.name)},body:file});await load()}catch(e){message.textContent=e.message;upload.disabled=false}finally{input.value=''}
          };row.append(input,upload,message);
        }wrap.append(row);
      }
      if(editable)wrap.append(text('small','PDF, JPG alebo PNG, najviac 10 MB a 50 strán. Nový súbor nahradí aktuálny dokument.'));
      root.replaceChildren(wrap);
    }catch(e){if(root.isConnected)root.replaceChildren(text('p',e.message),button('Skúsiť znova',load))}
  }
  await load();
};
