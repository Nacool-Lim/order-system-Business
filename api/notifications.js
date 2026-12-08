import {dispatchNotifications,secretMatches} from '../lib/telegram.mjs';
export function createNotificationWorker({env=process.env,send=fetch}={}){return async(req,res)=>{
 res.setHeader('Cache-Control','no-store');
 if(req.method!=='GET')return res.status(405).json({error:'Method not allowed'});
 if(!secretMatches(req.headers.authorization,env.CRON_SECRET?`Bearer ${env.CRON_SECRET}`:null))return res.status(401).json({error:'Unauthorized'});
 const result=await dispatchNotifications({env,send,limit:10});return res.status(result.configured?200:503).json(result);
};}
export default createNotificationWorker();
