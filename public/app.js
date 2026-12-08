import {api,esc,money} from './client.js';
import {quote} from './pricing.js';
import {submission,validReceipt} from './checkout.js';
const content=document.querySelector('#content'),message=document.querySelector('#message');
const slug=location.pathname.startsWith('/s/')?decodeURIComponent(location.pathname.split('/')[2]):new URLSearchParams(location.search).get('store');
let shop,cart={},pending=null,busy=false;
const pendingKey=`pending-order:${slug}`;
try{pending=JSON.parse(sessionStorage.getItem(pendingKey)||'null');}catch{}
function feedback(text,error=false){
 message.textContent=text;message.className=error?'error':'success';
 const inline=document.querySelector('#submitStatus');if(inline){inline.textContent=text;inline.className=error?'error':'success';}
}
function focusFeedback(){const node=document.querySelector('#submitStatus')||message;node.scrollIntoView({block:'center'});node.focus({preventScroll:true});}

function render(){
 const q=quote(shop,shop.products,cart),frozen=shop.delivery_method==='黑貓冷凍宅配';
 content.innerHTML=`<div class="layout"><section class="panel"><div class="row between"><h2>${frozen?'冷凍宅配商品':'今日菜單'}</h2><span class="pill">${shop.status==='open'?'開放接單':shop.status==='stop'?'暫停接單':'尚未開放接單'}</span></div>${!shop.products.length?'<p class="muted">店家正在準備菜單，請稍後再來。</p>':shop.products.map(p=>`<article class="product"><div><h3>${esc(p.name)}</h3><span class="price">${money(p.price)}</span></div><div class="quantity"><button type="button" data-id="${p.id}" data-delta="-1" aria-label="減少 ${esc(p.name)}">−</button><span>${cart[p.id]||0}</span><button type="button" data-id="${p.id}" data-delta="1" aria-label="增加 ${esc(p.name)}">＋</button></div></article>`).join('')}</section><section class="panel"><div class="eyebrow">YOUR ORDER</div><h2>${frozen?'收件資訊':'外送資訊'}</h2>${frozen?'<div class="notice delivery-note"><strong>黑貓冷凍宅配 · 貨到付款</strong><br>商品滿 $3,000 免運，未滿運費 $160。<br>收到商品時，直接將貨款交給司機即可。</div>':''}<form id="checkout"><label>${frozen?'收件人姓名':'訂購人'}<input name="name" required maxlength="100" autocomplete="name"></label><label>聯絡電話<input name="phone" required minlength="5" maxlength="50" type="tel" autocomplete="tel"></label><label>${frozen?'宅配收件地址（含縣市、區及門牌）':'外送地址'}<input name="address" required maxlength="500" autocomplete="street-address"></label><label>備註<textarea name="remark" maxlength="2000" placeholder="如有配送需求請在此留言；實際配送安排由店家確認"></textarea></label><div class="totals"><div class="row between"><span>商品小計</span><strong>${money(q.subtotal)}</strong></div>${frozen?`<div class="row between"><span>冷凍宅配運費</span><strong>${q.subtotal===0?"選購後計算":q.shippingFee===0?"免運費":money(q.shippingFee)}</strong></div><p class="small muted">${q.subtotal===0?"商品滿 $3,000 即享免運":q.subtotal<shop.free_shipping_threshold?`再買 ${money(shop.free_shipping_threshold-q.subtotal)} 即享免運`:"已達免運門檻"}</p>`:""}<div class="row between"><span>${frozen?"貨到付款金額":"合計"}</span><span class="summary">${money(q.total)}</span></div></div><p class="muted small">${frozen?"送出後請保留訂單編號；實際出貨時間由店家確認。":"送出後請保留訂單編號。付款與配送由店家另行確認。"}</p><p id="submitStatus" role="status" aria-live="polite" tabindex="-1"></p><button type="submit" ${shop.status!=='open'||q.subtotal===0?'disabled':''} style="width:100%">確認送出訂單</button></form></section></div>`;
}
let formCache={};
content.addEventListener('click',e=>{const b=e.target.closest('[data-delta]');if(!b||busy)return;const form=document.querySelector('#checkout');formCache=Object.fromEntries(new FormData(form));cart[b.dataset.id]=Math.max(0,Math.min(99,(cart[b.dataset.id]||0)+Number(b.dataset.delta)));render();for(const [k,v] of Object.entries(formCache))document.querySelector(`[name="${k}"]`).value=v;});
content.addEventListener('invalid',e=>{e.preventDefault();const field=e.target;feedback('請確認'+(field.closest('label')?.textContent||'必填欄位')+'，再送出訂單。',true);field.scrollIntoView({block:'center'});field.focus({preventScroll:true});},true);
content.addEventListener('submit',async e=>{
 e.preventDefault();if(busy)return;
 const form=e.target,button=form.querySelector('button[type="submit"]');
 busy=true;button.disabled=true;button.textContent='正在送出，請勿關閉…';
 feedback('正在送出訂單，請稍候…');
 try{
  const customer=Object.fromEntries(new FormData(form));
  const items=Object.entries(cart).filter(([,qty])=>qty>0).map(([id,qty])=>({id,qty}));
  if(!items.length)throw new Error('請先選擇餐點');
  pending=submission(slug,customer,items,pending);
  try{sessionStorage.setItem(pendingKey,JSON.stringify(pending));}catch{}
  const result=await api('checkout',{p_slug:slug,p_request:pending.id,p_customer:customer,p_items:items});
  if(!validReceipt(result))throw new Error('尚未取得有效訂單回條，請保留本頁重試');
  pending=null;cart={};try{sessionStorage.removeItem(pendingKey);}catch{}
  document.querySelector('.hero').hidden=true;
  content.innerHTML=`<section class="panel receipt" role="status" aria-live="polite" tabindex="-1"><div class="receipt-check" aria-hidden="true">✓</div><div class="eyebrow">ORDER RECEIVED</div><h1>訂單已成功送出</h1><p>已收到您的訂購資料，請保留此畫面。</p><p>訂單編號</p><div class="receipt-number">#${esc(result.number)}</div><h2>${esc(shop.name)}</h2><p>商品小計 ${money(result.subtotal??result.total)}</p>${result.deliveryMethod?`<p>${esc(result.deliveryMethod)} · 運費 ${money(result.shippingFee)}</p><p>${esc(result.paymentMethod)}</p>`:''}<p>應付總額 <strong>${money(result.total)}</strong></p><p class="muted">店家尚需確認餐點與配送安排。</p><a class="button" href="/s/${encodeURIComponent(shop.slug)}">再點一單</a></section>`;
  feedback('');window.scrollTo({top:0,left:0,behavior:'instant'});document.querySelector('.receipt').focus({preventScroll:true});
 }catch(error){
  console.error('Checkout could not confirm receipt:',error?.name||'unknown');
  feedback(`${error.message||'送單結果尚未確認'}。請保留本頁，按「重新確認送單」重試；同一筆內容不會重複建單。`,true);
  button.disabled=false;button.textContent='重新確認送單';focusFeedback();
 }finally{busy=false;}
});
try{if(!slug){document.querySelector('#title').textContent='請從店家官方帳號開啟訂購頁';document.querySelector('#description').textContent='每間店家都有自己的專屬訂購網址。';content.innerHTML='';}else{shop=await api('store',{p_slug:slug});if(!shop)throw Error('找不到這間店');if(shop.liffId&&window.liff){try{await window.liff.init({liffId:shop.liffId,withLoginOnExternalBrowser:false});}catch{console.warn('LIFF initialization unavailable; standard checkout remains available.');}}document.title=shop.name+'・線上訂餐';document.querySelector('.wordmark').textContent=shop.name;document.querySelector('.wordmark').href='/s/'+encodeURIComponent(shop.slug);document.querySelector('#title').textContent=shop.name;document.querySelector('#description').textContent=shop.description||'用心準備每一份餐點。';document.documentElement.style.setProperty('--brand',shop.color);if(shop.delivery_method==='黑貓冷凍宅配'){document.body.classList.add('frozen-store');document.querySelector('.wordmark').textContent=shop.name;document.querySelector('.eyebrow').textContent='FROZEN DELIVERY · 冷凍宅配';document.querySelector('#title').innerHTML='好滋味，<br>宅配到你家。';}render();}message.textContent='';}catch(error){message.textContent=error.message;}
