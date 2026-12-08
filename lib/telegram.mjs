import {timingSafeEqual} from 'node:crypto';
export function secretMatches(value,expected){
 if(!expected||typeof value!=='string')return false;
 const a=Buffer.from(value),b=Buffer.from(expected);return a.length===b.length&&timingSafeEqual(a,b);
}
export function routes(env){
 try{const data=JSON.parse(env.TELEGRAM_CHAT_IDS||'{}');if(!data||Array.isArray(data)||typeof data!=='object')return {};
 return Object.fromEntries(Object.entries(data).filter(([slug,id])=>/^[a-z0-9][a-z0-9-]{1,48}$/.test(slug)&&/^-?[0-9]+$/.test(String(id))).map(([slug,id])=>[slug,String(id)]));
 }catch{return {};}
}
function line(value,max=400){return String(value??'').replace(/[\u0000-\u0008\u000b-\u001f]/g,'').slice(0,max);}
export function notificationText(order){
 const items=(order.items||[]).map(item=>`${line(item.name,150)} × ${item.qty}（$${item.price}）`).join('\n');
 // Keep below Telegram's 4096-character limit; remarks never push out the receipt.
 return [`新訂單 #${order.number}｜${line(order.shopName,100)}`,`時間：${new Date(order.createdAt).toLocaleString('zh-TW',{timeZone:'Asia/Taipei',hour12:false})}`,
 `收件人：${line(order.customer?.name,100)}`,`電話：${line(order.customer?.phone,50)}`,`地址：${line(order.customer?.address,500)}`,
 '',line(items,1800),'',`商品小計：$${order.total-order.shippingFee}`,`運費：$${order.shippingFee}`,`應付總額：$${order.total}`,
 `${line(order.deliveryMethod,100)}｜${line(order.paymentMethod,100)}`,`備註：${line(order.customer?.remark||'無',700)}`,
 '請至商用管理台確認接單：https://order-system-business.vercel.app/admin'].join('\n');
}
function serverKey(key){
 if(typeof key!=='string')return false;
 if(key.startsWith('sb_secret_'))return true;
 try{return JSON.parse(Buffer.from(key.split('.')[1],'base64url').toString()).role==='service_role';}catch{return false;}
}
export async function dispatchNotifications({env=process.env,send=fetch,orderId=null,limit=1,log=console.warn}={}){
 const targets=routes(env),key=env.SUPABASE_SERVICE_ROLE_KEY;
 if(!env.SUPABASE_URL||!serverKey(key)||!/^\d+:[A-Za-z0-9_-]+$/.test(env.TELEGRAM_BOT_TOKEN||'')||!Object.keys(targets).length)return {configured:false,processed:0};
 const deadline=Date.now()+40000;let processed=0;
 async function rpc(name,body){
  const res=await send(`${env.SUPABASE_URL}/rest/v1/rpc/${name}`,{method:'POST',headers:{'Content-Type':'application/json',apikey:key,Authorization:`Bearer ${key}`},body:JSON.stringify(body),signal:AbortSignal.timeout(3000)});
  if(!res.ok)throw Error('NOTIFICATION_DATABASE_ERROR');return res.json();
 }
 for(let i=0;i<Math.min(limit,10)&&Date.now()<deadline;i++){
  let job;
  try{job=await rpc('business_claim_notification',{p_order:orderId,p_slugs:Object.keys(targets)});}catch{log('Notification claim failed');break;}
  if(!job)break;
  let status='uncertain',error='DELIVERY_UNCONFIRMED',messageId=null,delay=60;
  try{
   const response=await send(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/sendMessage`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({chat_id:targets[job.shopSlug],text:notificationText(job),protect_content:true}),signal:AbortSignal.timeout(5000)});
   const result=await response.json();
   if(response.ok&&result.ok===true&&Number.isSafeInteger(result.result?.message_id)){status='sent';error=null;messageId=result.result.message_id;}
   else if(result.ok===false&&Number.isInteger(result.error_code)){status='failed';error=`TELEGRAM_${result.error_code}`;delay=result.parameters?.retry_after||60;}
  }catch{/* Timeout may have delivered. Never blindly send the same message again. */}
  try{await rpc('business_finish_notification',{p_order:job.orderId,p_claim:job.claimId,p_status:status,p_message:messageId,p_error:error,p_delay:delay});}
  catch{log('Notification acknowledgement requires review',job.orderId);}
  processed++;
 }
 return {configured:true,processed};
}
