// Older embedded browsers may provide getRandomValues without randomUUID.
export function requestId(cryptoApi=globalThis.crypto) {
 if(typeof cryptoApi?.randomUUID==='function')return cryptoApi.randomUUID();
 if(typeof cryptoApi?.getRandomValues!=='function')throw new Error('此瀏覽器無法建立安全訂單編號，請更新 LINE 後重試');
 const bytes=new Uint8Array(16);cryptoApi.getRandomValues(bytes);bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
 const hex=Array.from(bytes,b=>b.toString(16).padStart(2,'0')).join('');
 return `${hex.slice(0,8)}-${hex.slice(8,12)}-${hex.slice(12,16)}-${hex.slice(16,20)}-${hex.slice(20)}`;
}
export function submission(slug,customer,items,previous,cryptoApi){
 const signature=JSON.stringify({customer,items});
 return previous?.signature===signature&&/^[a-f0-9-]{36}$/i.test(previous.id)?previous:{signature,id:requestId(cryptoApi)};
}
export function validReceipt(result){return Boolean(result&&typeof result.orderId==='string'&&result.orderId.length===36&&Number.isSafeInteger(Number(result.number))&&Number(result.number)>0&&Number.isFinite(result.total)&&result.total>=0);}
