const rpcNames={store:'business_store',directory:'business_directory',checkout:'business_checkout',manage:'business_manage'};
export function createHandler({env=process.env,send=fetch}={}) {return async(req,res)=>{
 res.setHeader('Cache-Control','no-store');
 if(req.method!=='POST')return res.status(405).json({error:'Method not allowed'});
 const action=req.query.action,url=env.SUPABASE_URL,key=env.SUPABASE_PUBLISHABLE_KEY;
 if(!url||!key)return res.status(503).json({error:'系統尚未完成設定'});
 if(action==='config')return res.status(200).json({url,key});
 if(!rpcNames[action])return res.status(404).json({error:'找不到功能'});
 if(action==='manage'&&!/^Bearer [A-Za-z0-9._-]+$/.test(req.headers.authorization||''))return res.status(401).json({error:'請先登入'});
 if(!req.body||typeof req.body!=='object'||JSON.stringify(req.body).length>20000)return res.status(400).json({error:'請求資料過長或格式錯誤'});
 try{
  const headers={'Content-Type':'application/json',apikey:key};
  if(action==='manage')headers.Authorization=req.headers.authorization;
  const response=await send(`${url}/rest/v1/rpc/${rpcNames[action]}`,{method:'POST',headers,body:JSON.stringify(action==='directory'?{}:req.body),signal:AbortSignal.timeout(15000)});
  const data=await response.json();
  if(!response.ok){const allowed=['請先登入','無此店家管理權限','僅總管理員可以建立店家','僅總管理員可以指派權限','此 Email 尚未註冊並驗證','店家目前暫停接單','餐點已下架或不屬於此店','請填寫姓名、電話及地址','數量須為 1 到 99','請重新確認訂單內容'];return res.status(response.status===401?401:400).json({error:allowed.includes(data.message)?data.message:data.code==='23505'?'此網址代碼已使用，請使用另一個':'操作失敗，請確認欄位與權限後重試'});}
  return res.status(200).json(data);
 }catch{return res.status(503).json({error:'連線逾時，請稍後重試'});}
};}
export default createHandler();
