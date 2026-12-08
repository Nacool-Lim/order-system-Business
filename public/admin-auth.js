export function sendAdminSignIn(client,email,origin){
 return client.auth.signInWithOtp({email,options:{emailRedirectTo:new URL('/admin',origin).href}});
}
export function loginError(error){
 if(error?.status===429||/rate limit|too many requests/i.test(error?.message||''))return '登入信寄送已達服務上限。請先使用信箱內最後一封登入信，暫時不要重複寄送；稍後才能再寄。';
 return error?.message||'登入暫時無法完成，請稍後再試';
}
