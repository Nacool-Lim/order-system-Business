# 商用多店訂餐系統

一個 Vercel 專案，一個 Supabase PostgreSQL 資料庫，多間店家的菜單、訂單與管理權限互相隔離。千葉系統使用另一個 GitHub/Vercel/Supabase 專案。

## 使用

- `/` 不顯示店家列表；`/s/new-dagang`、`/s/lin-mama`、`/s/ginza-pudding` 為三個初始店家。
- `/admin` 使用 Supabase Email 登入連結。總管理員可建立新店、授權/撤銷店家帳號、管理各店菜單、營業狀態與最近 100 筆訂單。
- 新店預設關閉接單、無菜單，不含虛構價格。新增菜單後由管理員開放。
- 客人無需登入。資料庫依商品 ID 重新計價，跨店餐點無法送單。同一店的相同 request ID 重送回傳原訂單。
- 尚無金流、推播、配送排程與跨裝置顧客歷史。店家須在後台重新整理接收訂單。新大港使用自己的 LIFF ID，不沿用千葉的 LIFF ID。

## 部署

Node.js 22+。`npm test`、`npm run build`。Vercel 以 `vercel.json` 建置靜態頁與 Node.js API。

環境變數見 `.env.example`。前端僅使用 publishable key；此版不需要 service-role key。

新資料庫依序執行 `supabase/schema.sql` 與 `supabase/frozen_delivery.sql` 各一次。最後套用 `supabase/private_directory.sql` 關閉公開店家目錄。管理權限存在未公開的 `business_private` schema，所有表啟用 RLS 且不授予瀏覽器直接表存取。public RPC wrappers 為 SECURITY INVOKER；private privileged management 函式強制驗證 auth.uid() 及店家 membership，總管理員透過已驗證 auth.users Email 與 admins 名單比對。

Supabase Auth 的 Site URL 設為正式網站，Redirect URLs 加上正式 `/admin`。登入連結不得導向預設 localhost。Email 寄送受 Supabase 內建寄件服務額度限制，對外營運需設定自己的 SMTP。

部署初始總管理員為專案擁有人提供的 Email（見資料庫 admins）；該 Email 完成首次登入即可管理全部店家。店家管理員需先登入驗證 Email，再由總管理員授權到個別店家。

## 隔離與限制

共用一個實體資料庫，並非每店獨立 PostgreSQL。Private 函式固定 search_path，所有店家管理操作強制檢查授權，不信任前端分頁。匿名只能讀取公開店家菜單與下單，不能查閱訂單。訂單編號為整個商用平台流水號；私密訂單 ID 不出現在公共目錄。

資料庫 schema 不應用到既有千葉專案。本次無搬移舊訂單。舊服務的部署版本和 Git 歷史仍可能保留先前程式；此分支目前檔案已移除舊串接。

## 新大港冷凍宅配

香腸一斤10條 $250、大腸一斤5條 $225。黑貓冷凍宅配，商品滿 $3,000 免運，未滿運費 $160，貨到付款。運費由資料庫依店家設定計算並隨訂單保存，修改商品名稱或價格不會影響舊訂單。前台顯示商品小計、運費、到付總額與免運差額。

`test/frozen_delivery.sql` 以交易測試實際訂單寫入後回滾，不保留測試訂單。

## 新大港 LIFF

資料庫依序套用 `supabase/liff_entry.sql`。入口：https://liff.line.me/2013061286-44bXr8fK，Endpoint 為 https://order-system-business.vercel.app/s/new-dagang。頁面初始化 LIFF SDK，但不強制外部瀏覽器登入，也不讀取/保存 LINE 使用者資料。原官方帳號為 @473parct，LIFF 不會建立新的官方帳號。

## LINE 送單回饋與店家隔離

客戶頁左上角只回到本店，公開根目錄不列出店家，directory API 與匿名資料庫 directory RPC 已停用。總管理員透過登入後 business_manage(list) 切換店家。

送單包含 UUID 相容處理、同店 sessionStorage 保留重試識別碼、25 秒等待上限。錯誤會顯示在送單按鈕旁並移入可見範圍，成功只有在取得資料庫回條後才顯示，會捲回頂端並顯示大字訂單編號。LINE 手機環境仍需在部署後實機複測。

## 觸控加減數量

商品區域與加減按鈕使用 touch-action: manipulation，避免連點被辨識為雙擊縮放；按鈕至少 44px，保留手勢捲動與雙指縮放。手機輸入欄位為 16px，避免 iOS 聚焦輸入欄位時自動放大。
