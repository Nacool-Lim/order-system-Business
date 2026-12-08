// Legacy magic links landed on / before the redirect option was corrected.
// Keep the auth response on this origin and let Supabase on /admin consume it.
(function(){
 if(window.location.pathname!=='/')return;
 var hash=new URLSearchParams(window.location.hash.slice(1));
 var query=new URLSearchParams(window.location.search);
 if(hash.has('access_token')||hash.has('refresh_token')||hash.has('error')||query.has('code')||query.has('error')){
  window.location.replace('/admin'+window.location.search+window.location.hash);
 }
})();
