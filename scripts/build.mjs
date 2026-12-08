import { mkdir, copyFile } from 'node:fs/promises';
await mkdir('dist',{recursive:true});
for(const file of ['index.html','admin.html','app.js','admin.js','style.css','client.js','pricing.js','checkout.js','auth-redirect.js','admin-auth.js']) await copyFile(`public/${file}`,`dist/${file}`);
