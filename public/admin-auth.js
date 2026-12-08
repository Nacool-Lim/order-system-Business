export function signInAdmin(client,email,password){
 return client.auth.signInWithPassword({email:email.trim(),password});
}
export function loginError(error){
 if(error?.status===429||/rate limit|too many requests/i.test(error?.message||''))return '登入嘗試次數過多，請稍後再試。';
 if(error?.code==='invalid_credentials'||/invalid login credentials/i.test(error?.message||''))return 'Email 或密碼不正確；尚未設定密碼的帳號，請先由管理員設定。';
 return error?.message||'登入暫時無法完成，請稍後再試';
}
