// Admin-only setup helper. Never returns bot tokens or message content.
export function createTelegramChats({env=process.env,send=fetch}={}){return async(req,res)=>{
 res.setHeader('Cache-Control','no-store');
 if(req.method!=='POST')return res.status(405).json({error:'Method not allowed'});
 if(!/^Bearer [A-Za-z0-9._-]+$/.test(req.headers.authorization||''))return res.status(401).json({error:'請先登入總管理台'});
 try{
  const auth=await send(`${env.SUPABASE_URL}/rest/v1/rpc/business_manage`,{method:'POST',headers:{'Content-Type':'application/json',apikey:env.SUPABASE_PUBLISHABLE_KEY,Authorization:req.headers.authorization},body:JSON.stringify({p_action:'list'}),signal:AbortSignal.timeout(5000)});
  const account=await auth.json();
  if(!auth.ok||account?.isAdmin!==true)return res.status(403).json({error:'僅總管理員可以查詢 Telegram 設定'});
  if(!/^\d+:[A-Za-z0-9_-]+$/.test(env.TELEGRAM_BOT_TOKEN||''))return res.status(503).json({error:'請先在 Vercel 填好 TELEGRAM_BOT_TOKEN，並重新部署'});
  const response=await send(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/getUpdates`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({limit:100,timeout:0}),signal:AbortSignal.timeout(8000)});
  const result=await response.json();
  if(!response.ok||!result.ok)return res.status(400).json({error:result.error_code===409?'此 Bot 已有其他 webhook 服務，請建立專用 Bot，避免影響既有設定':'Telegram 查詢失敗，請確認 Bot Token 是否正確'});
  const chats=new Map();for(const update of result.result||[]){const chat=(update.message||update.my_chat_member||update.channel_post)?.chat;if(chat)chats.set(String(chat.id),{id:String(chat.id),name:chat.title||chat.first_name||'',type:chat.type});}
  return res.status(200).json({chats:[...chats.values()]});
 }catch{return res.status(503).json({error:'Telegram 暫時無法連線，請稍後重試'});}
};}
export default createTelegramChats();
