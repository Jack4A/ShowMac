(() => {
  'use strict';
  const root=document.documentElement;
  const stored=key=>{try{return localStorage.getItem(key);}catch{return null;}};
  const save=(key,value)=>{try{localStorage.setItem(key,value);}catch{}};
  const siteBase=new URL('.',document.currentScript.src);
  const relativePath=location.pathname.slice(siteBase.pathname.length);
  const explicitLanguage=/^(en|zh)(?:\/|$)/.exec(relativePath)?.[1];
  let language=explicitLanguage || (stored('showmac-language')==='zh'?'zh':'en');
  if(!explicitLanguage){
    const manual=stored('showmac-language');
    const fallback=navigator.language?.toLowerCase().startsWith('zh')?'zh':'en';
    const route=value=>location.replace(new URL(value+'/'+relativePath+location.search+location.hash,siteBase));
    if(manual==='en'||manual==='zh')route(manual);
    else fetch(new URL('locale.json',siteBase),{cache:'no-store'}).then(r=>{if(!r.ok)throw Error('locale');return r.json();}).then(data=>route(data.language==='zh'?'zh':'en')).catch(()=>route(fallback));
    return;
  }
  const header=document.querySelector('.home .site-header');
  if(header){
    const updateHeader=()=>header.classList.toggle('floating',window.scrollY>16);
    updateHeader();
    window.addEventListener('scroll',updateHeader,{passive:true});
  }
  const savedTheme=stored('showmac-theme');
  let theme=savedTheme==='light'||savedTheme==='dark'?savedTheme:(matchMedia('(prefers-color-scheme: light)').matches?'light':'dark');
  const galleryButtons=[...document.querySelectorAll('[data-screen]')];
  const assetVersion=new URL(document.currentScript.src).searchParams.get('v');
  function screenshot(name){
    const url=new URL('assets/'+language+'/'+name+'-'+theme+'.png',siteBase);
    if(assetVersion)url.searchParams.set('v',assetVersion);
    return url.href;
  }
  const requestedView=new URL(location.href).searchParams.get('view');
  let screen=galleryButtons.some(button=>button.dataset.screen===requestedView)?requestedView:'overview';
  let release=null;
  let toastTimer;
  const toast=message=>{
    const target=document.querySelector('#toast');if(!target)return;
    target.textContent=message;target.classList.add('visible');clearTimeout(toastTimer);
    toastTimer=setTimeout(()=>target.classList.remove('visible'),3200);
  };
  function setLanguage(value){
    language=value;root.lang=value==='zh'?'zh-CN':'en';
    document.querySelectorAll('[data-en][data-zh]').forEach(el=>{el.innerHTML=el.dataset[value];});
    const toggle=document.querySelector('#language-toggle');
    if(toggle){toggle.textContent=value==='en'?'中文':'EN';toggle.setAttribute('aria-label',value==='en'?'切换到中文':'Switch to English');}
  }
  function updateThemeLabel(){
    const toggle=document.querySelector('#theme-toggle');
    if(toggle)toggle.setAttribute('aria-label',language==='zh'?(theme==='dark'?'切换到浅色主题':'切换到深色主题'):(theme==='dark'?'Switch to light appearance':'Switch to dark appearance'));
  }
  function setTheme(value){
    theme=value;
    root.dataset.theme=value;
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content',value==='dark'?'#19191f':'#f7faff');
    updateThemeLabel();
    setScreen(screen);
  }
  function setScreen(value){
    screen=value;
    document.querySelectorAll('[data-product-image]').forEach(img=>{
      const name=img.dataset.productImage;
      img.src=screenshot(name);
      const descriptions={
        'status-panel':['ShowMac menu bar panel with token usage, quota and real-time power','ShowMac 状态栏弹窗、Token 用量、剩余额度和实时功率'],
        'care-selection':['Cleanup with one item selected and the Review button enabled','垃圾清理已勾选一项，右下角可点检查所选'],
        'space-start':['Storage scan locations and file comparison shortcuts','空间透视的扫描位置和文件比对入口']
      };
      img.alt=descriptions[name]?.[language==='zh'?1:0]||'';
    });
    const image=document.querySelector('#product-screenshot');
    if(image){
      image.closest('.screenshot-frame')?.setAttribute('data-preview',value);
      const files={allowances:'allowance-settings',thermal:'thermal-control',tokens:'token-usage'};
      const names={display:'ShowMac menu bar settings and three desktop widget sizes',device:'ShowMac hardware and system overview',settings:'ShowMac app preferences',care:'ShowMac maintenance report with five checks and items for review',space:'ShowMac storage map with two selected items and the Move to Trash button',allowances:'ShowMac allowance reports and local token budgets by agent',network:'ShowMac upload and download speeds and recent trends',overview:'ShowMac daily tokens, agent allowances, power and temperature trends',thermal:'ShowMac fan presets and editable temperature-to-RPM curve',sensors:'ShowMac sensor overview with readable names and recent trends',electricity:'ShowMac electricity usage and measured power with sample readings',tokens:'ShowMac token trends, 18-week activity calendar, model shares and sortable usage with sample data'};
      image.src=screenshot(files[value] || value);
      image.alt=language==='zh'?{display:'ShowMac 状态栏设置与三种尺寸的桌面小组件',device:'ShowMac 本机概览与硬件信息',care:'ShowMac 系统维护报告，展示五个检查模块和待复核的项目',space:'ShowMac 空间透视已勾选两项，右下角可点移入废纸篓',allowances:'ShowMac 管理额度界面，可按 Agent 选择额度报告并设置本机预算',network:'ShowMac 上传与下载速度及所选方向的趋势',overview:'ShowMac 实时监测中的今日 Token、多个 Agent 的额度、功耗和温度趋势',thermal:'ShowMac 温度控制档位与风扇曲线',sensors:'ShowMac 传感器名称、读数与近期趋势',electricity:'ShowMac 用电统计界面预览，使用示例数据',tokens:'ShowMac Token 统计页的用量趋势、18 周活动日历、模型占比和明细，使用示例数据',settings:'ShowMac 应用设置'}[value]:names[value];
      galleryButtons.forEach(button=>{const active=button.dataset.screen===value;button.classList.toggle('active',active);button.setAttribute('aria-pressed',String(active));});
    }
  }
  document.querySelector('#language-toggle')?.addEventListener('click',()=>{
    const next=language==='en'?'zh':'en';save('showmac-language',next);
    document.cookie='showmac_language='+next+'; Path='+siteBase.pathname+'; Max-Age=31536000; SameSite=Lax'+(location.protocol==='https:'?'; Secure':'');
    location.assign(new URL(relativePath.replace(/^(en|zh)/,next)+location.search+location.hash,siteBase));
  });
  document.querySelector('#theme-toggle')?.addEventListener('click',()=>{
    setTheme(theme==='dark'?'light':'dark');
    save('showmac-theme',theme);
  });
  galleryButtons.forEach(button=>button.addEventListener('click',()=>{
    setScreen(button.dataset.screen);
    const address=new URL(location.href);
    if(screen==='overview')address.searchParams.delete('view');
    else address.searchParams.set('view',screen);
    history.replaceState(history.state,'',address);
  }));
  const preview=document.querySelector('#zoom-preview');
  const dialog=document.querySelector('#screenshot-dialog');
  if(preview && dialog){
    const close=dialog.querySelector('#close-preview');
    const shot=preview.querySelector('img');
    preview.setAttribute('aria-label',language==='zh'?'放大截图':'Enlarge screenshot');
    close.setAttribute('aria-label',language==='zh'?'关闭':'Close');
    document.querySelector('.view-switcher').setAttribute('aria-label',language==='zh'?'切换界面预览':'Explore the app');
    function enlarge(src,alt){
      if(!dialog.showModal){location.assign(src);return;}
      const image=dialog.querySelector('img');
      image.src=src;image.alt=alt;
      dialog.showModal();
    }
    preview.addEventListener('click',()=>enlarge(shot.src,shot.alt));
    document.querySelector('#zoom-widget-editor')?.addEventListener('click',()=>{
      enlarge(screenshot('widget-editor'),language==='zh'?'ShowMac 小组件编辑器，展示实时功率、今日 Token 和剩余额度':'ShowMac widget editor showing current power, today’s tokens and remaining quota');
    });
    close.addEventListener('click',()=>dialog.close());
    dialog.addEventListener('click',event=>{if(event.target===dialog)dialog.close();});
  }
  setLanguage(language);setTheme(theme);
  if(document.querySelector('#download-cards')){
    fetch(new URL('release.json',siteBase)).then(response=>{if(!response.ok)throw Error('metadata');return response.json();}).then(data=>{
      release=data;
      Object.entries(data.builds).forEach(([arch,build])=>{
        const label=document.querySelector(`[data-arch-size="${arch}"]`);
        if(label)label.textContent=`v${data.version} · ${(build.bytes/1024/1024).toFixed(1)} MB · macOS ${data.minimumMacOS}+`;
      });
    }).catch(()=>{});
    document.querySelectorAll('.hash-copy').forEach(button=>button.addEventListener('click',async()=>{
      const hash=release?.builds[button.dataset.arch]?.sha256;
      if(!hash){toast(language==='zh'?'请使用下方校验值文件。':'Use the checksum file linked below.');return;}
      let copied=false;
      try{if(navigator.clipboard?.writeText){await navigator.clipboard.writeText(hash);copied=true;}}catch{}
      if(!copied){
        const field=document.createElement('textarea');field.value=hash;field.setAttribute('readonly','');field.style.cssText='position:fixed;top:0;left:-10000px';document.body.append(field);field.select();
        try{copied=document.execCommand('copy');}catch{}field.remove();
      }
      if(copied)toast(language==='zh'?'SHA-256 已复制':'SHA-256 copied');
      else{
        let dialog=document.querySelector('#checksum-dialog');
        if(!dialog){dialog=document.createElement('dialog');dialog.id='checksum-dialog';dialog.innerHTML='<form method="dialog"><h2>SHA-256</h2><textarea readonly aria-label="SHA-256 checksum" rows="3" style="width:100%;min-width:240px;max-width:75vw"></textarea><p></p><button class="button secondary" value="close">Close / 关闭</button></form>';document.body.append(dialog);}
        dialog.querySelector('textarea').value=hash;dialog.querySelector('p').textContent=language==='zh'?'选择并复制校验值。':'Select and copy the checksum.';dialog.showModal();dialog.querySelector('textarea').select();
      }
    }));
  }
  const svg=document.querySelector('#curve-chart');
  if(!svg)return;
  const templates={auto:[[40,10],[55,25],[68,50],[80,78],[90,100]],quiet:[[40,4],[55,12],[68,34],[80,68],[90,100]],balanced:[[40,10],[55,25],[68,50],[80,78],[90,100]],boost:[[40,24],[55,45],[68,67],[80,90],[90,100]]};
  let points=templates.auto.map(p=>[...p]),dragging=null,originalPoints=null;
  const x=t=>65+(t-30)/70*790,y=p=>260-p/100*230;
  const readout=([t,p])=>`${t.toFixed(1)}°C → ${Math.round(1000+p*50)} RPM`;
  function curvePercent(t){
    if(t<=points[0][0])return points[0][1];
    for(let i=1;i<points.length;i++)if(t<=points[i][0]){
      const [a,b]=points[i-1],[c,d]=points[i];return b+(d-b)*(t-a)/(c-a);
    }
    return points[points.length-1][1];
  }
  function renderSources(){
    const controls=[...document.querySelectorAll('[data-curve-source]')];
    const selected=controls.filter(input=>input.checked);
    controls.forEach(input=>{input.disabled=selected.length===1&&input.checked;});
    if(!selected.length)return;
    const temperature=Math.max(...selected.map(input=>Number(input.value)));
    const percent=curvePercent(temperature);
    document.querySelector('#curve-source-readout').textContent=(selected.length>1?'MAX':selected[0].dataset.curveSource)+` ${readout([temperature,percent])}`;
    const marker=document.querySelector('#curve-input-marker');marker.setAttribute('cx',x(temperature));marker.setAttribute('cy',y(percent));
  }
  function selectMode(mode){document.querySelectorAll('[data-mode]').forEach(b=>{const active=b.dataset.mode===mode;b.classList.toggle('selected',active);b.setAttribute('aria-pressed',String(active));});}
  function render(){
    const positions=points.map(([t,p])=>[x(t),y(p)]);
    document.querySelector('#curve-path').setAttribute('d',positions.map(([a,b],i)=>(i?'L':'M')+a.toFixed(1)+' '+b.toFixed(1)).join(' '));
    document.querySelector('#curve-area').setAttribute('d',`M${positions[0][0]} 260 `+positions.map(([a,b])=>`L${a} ${b}`).join(' ')+` L${positions[positions.length-1][0]} 260 Z`);
    handles.forEach((handle,i)=>{const [t,p]=points[i];handle.setAttribute('cx',x(t));handle.setAttribute('cy',y(p));handle.setAttribute('aria-label',(language==='zh'?`控制点 ${i+1}：`:`Point ${i+1}: `)+readout([t,p]));handle.setAttribute('aria-valuenow',Math.round(1000+p*50));});
    renderSources();
  }
  function update(index,t,p){
    const last=index===points.length-1;
    if(last&&originalPoints)points=originalPoints.map(point=>[...point]);
    const lowerT=index?points[index-1][0]+2:30,upperT=last?90:points[index+1][0]-2;
    const lowerP=index&&!last?points[index-1][1]:0,upperP=last?100:points[index+1][1];
    points[index]=[Math.min(upperT,Math.max(lowerT,t)),Math.min(upperP,Math.max(lowerP,p))];
    if(last)for(let i=0;i<index;i++)points[i][1]=Math.min(points[i][1],points[index][1]);
    document.querySelector('#curve-readout').textContent=readout(points[index]);selectMode('custom');render();
  }
  const handles=points.map((point,index)=>{
    const handle=document.createElementNS('http://www.w3.org/2000/svg','circle');handle.classList.add('curve-handle');handle.setAttribute('r','7');handle.setAttribute('tabindex','0');handle.setAttribute('role','slider');handle.setAttribute('aria-valuemin','1000');handle.setAttribute('aria-valuemax','6000');
    handle.addEventListener('pointerdown',event=>{event.preventDefault();dragging=index;originalPoints=points.map(point=>[...point]);handle.setPointerCapture(event.pointerId);handle.focus();});
    handle.addEventListener('pointermove',event=>{if(dragging!==index)return;const matrix=svg.getScreenCTM();if(!matrix)return;const location=new DOMPoint(event.clientX,event.clientY).matrixTransform(matrix.inverse());update(index,30+(location.x-65)/790*70,(260-location.y)/230*100);});
    for(const type of ['pointerup','pointercancel','lostpointercapture'])handle.addEventListener(type,()=>{dragging=null;originalPoints=null;});
    handle.addEventListener('keydown',event=>{const [t,p]=points[index];const movement={ArrowLeft:[t-0.1,p],ArrowRight:[t+0.1,p],ArrowUp:[t,p+1],ArrowDown:[t,p-1]}[event.key];if(movement){event.preventDefault();update(index,...movement);}});
    document.querySelector('#curve-handles').append(handle);return handle;
  });
  document.querySelectorAll('[data-mode]').forEach(button=>button.addEventListener('click',()=>{const mode=button.dataset.mode;if(templates[mode])points=templates[mode].map(p=>[...p]);selectMode(mode);document.querySelector('#curve-readout').textContent=readout(points[2]);render();}));
  document.querySelectorAll('[data-curve-source]').forEach(input=>input.addEventListener('change',renderSources));
  render();
})();
