export async function api(action,body={},token){
 const controller=new AbortController();
 const timer=setTimeout(()=>controller.abort(),25000);
 try{
  const response=await fetch(`/api/${action}`,{method:'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify(body),signal:controller.signal,cache:'no-store'});
  let data;try{data=await response.json();}catch{throw new Error('伺服器回應無法確認，請稍後重試');}
  if(!response.ok)throw new Error(data?.error||'服務暫時無法使用');
  return data;
 }catch(error){if(error.name==='AbortError')throw new Error('等待回應逾時，送單結果尚未確認');throw error;}
 finally{clearTimeout(timer);}
}
export const esc=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
export const money=n=>new Intl.NumberFormat('zh-TW',{style:'currency',currency:'TWD',maximumFractionDigits:0}).format(n);
