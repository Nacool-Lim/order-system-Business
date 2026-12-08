// Run locally: node --env-file=.env.local scripts/telegram-chats.mjs
// Never put the bot token on the command line or in a browser URL.
const token=process.env.TELEGRAM_BOT_TOKEN;
if(!/^\d+:[A-Za-z0-9_-]+$/.test(token||'')){console.error('Set TELEGRAM_BOT_TOKEN in .env.local first.');process.exit(1);}
try{
 const response=await fetch(`https://api.telegram.org/bot${token}/getUpdates`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({limit:100,timeout:0}),signal:AbortSignal.timeout(10000)});
 const data=await response.json();
 if(!response.ok||!data.ok){console.error('Unable to list chats. Ensure this bot does not already use a webhook; existing webhook settings were not changed.');process.exit(1);}
 const chats=new Map();
 for(const update of data.result||[]){const chat=(update.message||update.my_chat_member||update.channel_post)?.chat;if(chat)chats.set(String(chat.id),{chat_id:String(chat.id),type:chat.type,title:chat.title||chat.first_name||''});}
 console.log(JSON.stringify([...chats.values()],null,2));
 if(!chats.size)console.log('Open your bot and press Start, or add it to your shop group and send /start@YourBotName, then run again.');
}catch{console.error('Telegram connection failed. No token or customer message content was logged.');process.exit(1);}
