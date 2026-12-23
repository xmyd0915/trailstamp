///|
/// The recipient needs only the inventory. Never embed the sender's
/// result rows, which also contain source paths and location metadata.
fn render_receipt(payload : String) -> String {
  receipt_head +
  "<script type=\"application/json\" id=\"inventory\">" +
  payload.replace_all(old="<", new="\\u003c") +
  "</script>" +
  receipt_script
}

///|
let receipt_head =
  #|<!doctype html>
  #|<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  #|<title>TrailStamp · 交片核验</title>
  #|<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'none'; form-action 'none'; base-uri 'none'">
  #|<style>
  #|*{box-sizing:border-box}
  #|body{margin:0;background:#f4f5ef;color:#193d35;font:15px/1.55 "Segoe UI","Microsoft YaHei",sans-serif}
  #|main{width:min(100% - 48px,1010px);margin:0 auto;padding:0 0 30px}
  #|header,nav,.brand,.actions,.title,.stats,summary,.picker,.local{display:flex;align-items:center}
  #|header,nav,.title{justify-content:space-between}
  #|header{padding:30px 0 24px}.brand{font-size:21px;gap:10px;font-weight:680;letter-spacing:-.6px}
  #|.local,.title p,footer{font-size:13px;color:#557067;gap:6px}
  #|svg{flex:none}button,input{font:inherit}button,.picker{cursor:pointer;border:0;border-radius:7px}
  #|button:focus-visible,summary:focus-visible,input:focus-visible,.picker:focus-within{outline:3px solid #ca8035;outline-offset:3px}
  #|.hero{position:relative;isolation:isolate;overflow:hidden;padding:36px 40px;border-radius:16px;background:#153f36;color:#fff}
  #|.contours{position:absolute;right:-50px;top:-35%;height:180%;width:56%;z-index:-1;opacity:.48}
  #|.eyebrow{font-size:13px;letter-spacing:2px;color:#bce2d2;font-weight:600}
  #|h1,h2,p{margin:0}h1{font-size:clamp(26px,3vw,35px);line-height:1.34;margin:10px 0}
  #|#hint{color:#d4e6dc;max-width:580px}.actions{gap:22px;margin-top:25px;flex-wrap:wrap}
  #|.picker{position:relative;gap:10px;color:#183f34;background:#f4d08a;padding:12px 20px;font-weight:600}
  #|.picker:hover{background:#ffdc98}.picker:has(:disabled){opacity:.65}
  #|#folder{position:absolute;opacity:0;inset:0;width:100%;height:100%;cursor:pointer}
  #|#volume{color:#d4e6dc;font-size:14px;font-variant-numeric:tabular-nums}
  #|progress{margin-top:20px;width:100%;height:8px;accent-color:#fad38c;display:block}
  #|#show-differences{background:transparent;border:0;text-decoration:underline;text-underline-offset:4px;color:#ffdf9e;padding:0}
  #|#differences{display:block;width:100%;margin-top:16px;border:1px solid #9fc3b6;border-radius:6px;background:#f8faf6;color:#183f34;resize:vertical;font:14px/1.5 "Segoe UI","Microsoft YaHei",sans-serif;padding:12px}
  #|body[data-state="issues"] .eyebrow{color:#ffce8b}
  #|.title{margin-top:30px}h2{font-size:20px}nav{gap:12px;flex-wrap:wrap;margin:16px 0}
  #|.stats{gap:6px;flex-wrap:wrap}button{padding:8px 13px;background:transparent;color:#345b50;border:1px solid #cedad3;font-size:14px}
  #|button[aria-pressed=true]{color:white;background:#245e4e;border-color:#245e4e}
  #|button span{margin-left:5px;font-variant-numeric:tabular-nums}
  #|#find{border:1px solid #cdd8cf;background:white;border-radius:7px;padding:8px 13px;width:245px;font-size:14px;color:inherit}
  #|ul{background:white;list-style:none;padding:0;margin:0;border:1px solid #dce4da;border-radius:12px;overflow:hidden}
  #|li+li{border-top:1px solid #e9ede6}summary{list-style:none;cursor:pointer;gap:15px;padding:17px 20px}
  #|summary:hover{background:#f6f9f6}summary:focus-visible{outline-offset:-4px}summary::-webkit-details-marker{display:none}
  #|.kind{display:grid;place-items:center;width:44px;height:42px;background:#ebf1e8;color:#346553;font-weight:700;font-size:12px;letter-spacing:.6px;border-radius:7px;flex:none}
  #|.name{flex:1;min-width:0;overflow-wrap:anywhere;font-weight:600;white-space:pre-wrap}
  #|.name small{display:block;font-size:13px;color:#667871;font-weight:400;white-space:pre-wrap}
  #|.size{font-size:13px;color:#597269;white-space:nowrap;font-variant-numeric:tabular-nums}
  #|.badge{font-size:13px;line-height:1.7;padding:3px 10px;color:#99431d;background:#fff0df;border-radius:5px;text-align:center}
  #|[data-result=pending] .badge{color:#52695f;background:#eef1ec}
  #|[data-result=verified] .badge{color:#186244;background:#e0f3e7}
  #|summary:after{content:"";width:7px;height:7px;border-bottom:2px solid #759189;border-right:2px solid #759189;transform:rotate(45deg);margin:0 4px 3px}
  #|details[open] summary:after{transform:rotate(225deg)}
  #|.details{padding:0 22px 19px 79px;font-size:13px;color:#496258}
  #|code{display:block;font:13px/1.65 Consolas,monospace;overflow-wrap:anywhere;color:#234c42;margin-top:4px}
  #|footer{padding:18px 0}#empty{padding:24px;text-align:center}
  #|[hidden]{display:none!important}
  #|@media(max-width:650px){
  #|main{width:calc(100% - 32px)}header{padding:19px 0}.hero{padding:24px 20px}.contours{opacity:.22;width:90%}
  #|.actions{gap:14px;margin-top:20px}.picker{justify-content:center;width:100%}#hint{font-size:14px}
  #|#find{width:100%}.stats{display:grid;width:100%;grid-template-columns:repeat(3,1fr)}button{padding:8px 4px}
  #|summary{gap:9px;padding:14px 12px}.size{display:none}.kind{font-size:10px;width:33px;height:35px}
  #|.badge{font-size:12px;padding:3px 6px}.details{padding:0 14px 14px}.local{font-size:12px}.brand{font-size:18px}
  #|}
  #|</style></head>
  #|<body data-state="ready"><main>
  #|<header><div class="brand"><svg width="34" height="34" viewBox="0 0 34 34" aria-hidden="true"><rect width="34" height="34" rx="9" fill="#235c4b"/><path d="M5 24 14 10l6 10 4-6 6 10H5Z" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"/><circle cx="23" cy="8" r="2.5" fill="#f4d08a"/></svg>TrailStamp</div>
  #|<div class="local"><svg width="16" height="16" viewBox="0 0 20 20" aria-hidden="true" stroke="currentColor" stroke-width="1.7" fill="none"><rect x="4" y="8" width="12" height="10" rx="2"/><path d="M6 8V6a4 4 0 1 1 8 0v2m-4 4v3"/></svg>离线核验</div></header>
  #|<section class="hero" aria-labelledby="headline">
  #|<svg class="contours" viewBox="0 0 500 350" fill="none" aria-hidden="true"><g stroke="#619a83" stroke-width="1.2">
  #|<path d="M-5 332C123 335 50 76 198 116S296 18 352 -10M11 361C130 321 79 94 198 130S322 20 377 -7M41 360C149 293 107 113 200 146S330 55 409 -10"/>
  #|<path d="M68 354C164 272 117 127 210 164S348 85 431 1M92 359C171 294 147 148 223 183S333 144 404 68 486 49 521 37M123 357C179 296 165 169 239 206S335 175 416 86 471 99 520 49"/>
  #|<path d="M138 363C205 306 174 204 249 231S350 193 424 108 485 127 529 92M159 364C211 313 207 228 265 255S373 206 431 138 475 159 516 132M187 370C235 329 221 262 290 280S401 222 447 168 486 192 521 168"/>
  #|</g><path d="m240 234 46-64 52 17 43-84 53 22 59-35" stroke="#fee4ad" stroke-width="2.5" stroke-dasharray="4 6"/><g fill="#ffe6ae"><circle cx="240" cy="234" r="5"/><circle cx="338" cy="187" r="5"/><circle cx="381" cy="103" r="5"/></g></svg>
  #|<div class="eyebrow">交付清单 · SHA-256</div>
  #|<div role="status" aria-live="polite"><h1 id="headline">核对收到的照片</h1><p id="hint">选择包含整批成品的文件夹。文件只在本机读取，原片和轨迹无需提供。</p></div>
  #|<div class="actions"><label class="picker"><svg width="21" height="21" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="1.8" aria-hidden="true"><path d="M2 7V5a1 1 0 0 1 1-1h6l3 3h9a1 1 0 0 1 1 1v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7ZM2 10h20"/></svg><span id="choose">选择成品目录</span><input type="file" id="folder" webkitdirectory multiple></label><span id="volume"></span></div>
  #|<button type="button" hidden id="show-differences" aria-expanded="false" aria-controls="differences">选中差异清单以便复制</button>
  #|<textarea readonly hidden id="differences" rows="4" aria-label="可复制的差异清单"></textarea>
  #|<progress hidden></progress></section>
  #|<div class="title"><h2>文件明细</h2><p id="visible" aria-live="polite"></p></div>
  #|<nav aria-label="文件筛选"><div class="stats"><button id="all" aria-pressed="true">全部<span></span></button><button id="passed" aria-pressed="false">相符<span></span></button><button id="problems" aria-pressed="false">待处理<span></span></button></div>
  #|<input type="search" id="find" placeholder="搜索文件名或子目录" aria-label="搜索文件名或子目录"></nav>
  #|<ul id="list"></ul><p id="empty" hidden>没有符合筛选条件的文件。</p>
  #|<footer>按相对路径、大小和 SHA-256 比对浏览器提供的 JPEG 与 XMP。展开条目可查看摘要。浏览器无法识别硬链接和目录联接，含链接的目录请用命令行核验。</footer>
  #|<noscript>启用 JavaScript 后可离线核对文件。</noscript></main>

///|
let receipt_script =
  #|<script>
  #|'use strict';
  #|const $=id=>document.getElementById(id);
  #|const expected=JSON.parse($('inventory').textContent).files;
  #|const labels={pending:'待核验',verified:'相符',changed:'内容不符',missing:'缺失',extra:'额外文件',unreadable:'读取失败',ambiguous:'文件名冲突'};
  #|let input=$('folder');
  #|const blank=input.cloneNode(false), bar=document.querySelector('progress');
  #|const issue=s=>s!=='verified'&&s!=='pending';
  #|const human=n=>n>=1048576?(n/1048576).toFixed(2)+' MB':n>=1024?(n/1024).toFixed(1)+' KB':n+' B';
  #|$('volume').textContent='清单含 '+expected.length+' 份文件 · '+human(expected.reduce((a,f)=>a+f.bytes,0));
  #|let filter='all';
  #|function node(tag,cls,text) {
  #|  const el=document.createElement(tag);
  #|  if(cls) el.className=cls;
  #|  if(text!==undefined) el.textContent=text;
  #|  return el;
  #|}
  #|function filterRows() {
  #|  const term=$('find').value.trim().toLowerCase();
  #|  let count=0;
  #|  for(const item of $('list').children){
  #|    const status=item.dataset.result;
  #|    const show=filter==='all'||(filter==='passed'?status==='verified':issue(status));
  #|    item.hidden=!show||!item.dataset.name.toLowerCase().includes(term);
  #|    if(!item.hidden) count++;
  #|  }
  #|  $('visible').textContent='显示 '+count+' 份';
  #|  $('empty').hidden=count!==0;
  #|}
  #|function draw(rows){
  #|  const fragment=document.createDocumentFragment();
  #|  for(const row of rows){
  #|    const li=node('li'), box=node('details'), title=node('summary'), details=node('div','details');
  #|    li.dataset.name=row.path;
  #|    li.dataset.result=row.status;
  #|    const slash=row.path.lastIndexOf('/'), name=node('div','name',row.path.slice(slash+1));
  #|    if(slash>=0) name.append(node('small','',row.path.slice(0,slash)));
  #|    title.append(node('span','kind',/\.xmp$/i.test(row.path)?'XMP':'JPG'),name,node('span','size',human(row.bytes)),node('span','badge',labels[row.status]));
  #|    if(row.sha256) details.append('清单记录 · '+row.bytes+' 字节 · SHA-256',node('code','',row.sha256));
  #|    if(row.status==='changed') details.append('收到的文件 · '+row.actualSize+' 字节',node('code','',row.actualDigest||'文件大小不符'));
  #|    if(row.status==='extra') details.append('此文件未列入清单，请核对交付目录。');
  #|    if(row.status==='ambiguous') details.append('多个名称规范化后指向同一路径，请核对文件名。');
  #|    if(row.status==='missing') details.append('未在所选目录中找到，请检查文件名和目录层级。');
  #|    box.append(title,details);
  #|    li.append(box);
  #|    fragment.append(li);
  #|  }
  #|  $('list').replaceChildren(fragment);
  #|  $('all').querySelector('span').textContent=rows.length;
  #|  $('passed').querySelector('span').textContent=rows.filter(r=>r.status==='verified').length;
  #|  $('problems').querySelector('span').textContent=rows.filter(r=>issue(r.status)).length;
  #|  filterRows();
  #|}
  #|function select(name){
  #|  filter=name;
  #|  for(const b of document.querySelectorAll('nav button'))b.setAttribute('aria-pressed',String(b.id===filter));
  #|  filterRows();
  #|}
  #|function state(id,title,hint){
  #|  document.body.dataset.state=id;
  #|  $('headline').textContent=title;
  #|  $('hint').textContent=hint;
  #|}
  #|function reset(){
  #|  $('show-differences').hidden=true;
  #|  $('show-differences').setAttribute('aria-expanded','false');
  #|  $('differences').hidden=true;
  #|  $('differences').value='';
  #|  $('find').value='';
  #|  select('all');
  #|  draw(expected.map(e=>({...e,status:'pending'})));
  #|}
  #|async function readBytes(file){
  #|  // Windows WebKit can intermittently report NotFoundError when a ZIP
  #|  // extractor has rounded the modification time to a whole second.
  #|  // Only retry reads on the same selected File. Never retry a bad digest.
  #|  const limit=file.lastModified%1000===0?20:1;
  #|  for(let attempt=1;;attempt++){
  #|    try{return await file.arrayBuffer();}
  #|    catch(err){if(err.name!=='NotFoundError'||attempt>=limit)throw err;}
  #|  }
  #|}
  #|async function verify(files){
  #|  input.disabled=true;
  #|  reset();
  #|  state('reading','正在核对文件','只读取所选目录中的照片和伴随文件。');
  #|  bar.hidden=false;
  #|  bar.max=expected.length;
  #|  bar.value=0;
  #|  try{
  #|    const incoming=new Map(), conflicts=new Set(), rows=[];
  #|    for(const f of files){
  #|      const relative=f.webkitRelativePath||'', slash=relative.indexOf('/');
  #|      if(slash<1)throw new Error('无法读取目录层级，请用支持选择文件夹的桌面浏览器打开此页。');
  #|      const name=relative.slice(slash+1).normalize('NFC');
  #|      if(!/\.(?:jpe?g|xmp)$/i.test(name))continue;
  #|      if(incoming.has(name))conflicts.add(name);
  #|      incoming.set(name,f);
  #|    }
  #|    for(const entry of expected){
  #|      const file=incoming.get(entry.path);
  #|      const row={...entry,status:'missing'};
  #|      if(conflicts.has(entry.path))row.status='ambiguous';
  #|      else if(file){
  #|        row.actualSize=file.size;
  #|        row.status='changed';
  #|        if(file.size===entry.bytes)try{
  #|          const bytes=await readBytes(file);
  #|          const digest=await crypto.subtle.digest('SHA-256',bytes);
  #|          row.actualDigest=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join('');
  #|          if(row.actualDigest===entry.sha256)row.status='verified';
  #|        }catch{row.status='unreadable';}
  #|      }
  #|      incoming.delete(entry.path);
  #|      rows.push(row);
  #|      bar.value=rows.length;
  #|    }
  #|    for(const path of [...incoming.keys()].sort()){
  #|      rows.push({path,bytes:incoming.get(path).size,status:conflicts.has(path)?'ambiguous':'extra'});
  #|    }
  #|    draw(rows);
  #|    const problems=rows.filter(r=>issue(r.status)).length;
  #|    if(problems){
  #|      const counts=Object.keys(labels).filter(issue).map(k=>[labels[k],rows.filter(r=>r.status===k).length]).filter(x=>x[1]);
  #|      const hints=counts.map(pair=>pair.join(' '));
  #|      if(rows.some(r=>r.status==='unreadable'))hints.push('请确认文件仍在本机，重新选择目录或改用命令行核验');
  #|      $('differences').value=rows.filter(r=>issue(r.status)).map(r=>labels[r.status]+'  '+r.path.replace(/[\r\n\t]/g,' ')).join('\n');
  #|      $('show-differences').hidden=false;
  #|      state('issues',problems+' 项待处理',hints.join(' · '));
  #|    }else state('pass',expected.length+' 份文件全部相符','所选目录中的照片和伴随文件与交付清单一致。');
  #|  }catch(err){
  #|    reset();
  #|    state('error','未完成核验',err.message);
  #|  }finally{
  #|    bar.hidden=true;
  #|    renewPicker();
  #|    $('choose').textContent='重新选择目录';
  #|  }
  #|}
  #|$('find').addEventListener('input',filterRows);
  #|$('show-differences').addEventListener('click',()=>{
  #|  $('show-differences').setAttribute('aria-expanded','true');
  #|  $('differences').hidden=false;
  #|  $('differences').focus();
  #|  $('differences').select();
  #|});
  #|for(const b of document.querySelectorAll('nav button')) b.addEventListener('click',()=>select(b.id));
  #|function renewPicker(){
  #|  // A fresh input lets WebKit select a previously checked folder again.
  #|  const next=blank.cloneNode(false), focused=document.activeElement===input;
  #|  next.addEventListener('change',()=>verify([...next.files]));
  #|  next.addEventListener('cancel',cancelSelection);
  #|  input.replaceWith(next);
  #|  input=next;
  #|  if(focused)input.focus({preventScroll:true});
  #|}
  #|function cancelSelection(){
  #|  if(input.disabled)return;
  #|  reset();
  #|  state('ready','尚未核验新目录','未选取文件或目录为空。请选择包含成品的文件夹。');
  #|}
  #|renewPicker();
  #|reset();
  #|if(!('webkitdirectory' in input)||!globalThis.crypto?.subtle||!File.prototype.arrayBuffer){
  #|  input.disabled=true;
  #|  state('error','当前浏览器无法核验','请使用新版桌面浏览器，或用 TrailStamp 命令行配合 JSON 清单核验。');
  #|}
  #|</script></body></html>
