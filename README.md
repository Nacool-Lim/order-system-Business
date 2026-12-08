# 商用多店訂餐系統

一個 Vercel 專案，一個 Supabase PostgreSQL 資料庫，多間店家的菜單、訂單與管理權限互相隔離。千葉系統使用另一個 GitHub/Vercel/Supabase 專案。

## 使用

- `/` 不顯示店家列表；`/s/new-dagang`、`/s/lin-mama`、`/s/ginza-pudding` 為三個初始店家。
- `/admin` 使用 Supabase Email 登入連結。總管理員可建立新店、授權/撤銷店家帳號、管理各店菜單、營業狀態與最近 100 筆訂單。
- 新店預設關閉接單、無菜單，不含虛構價格。新增菜單後由管理員開放。
- 客人無需登入。資料庫依商品 ID 重新計價，跨店餐點無法送單。同一店的相同 request ID 重送回傳原訂單。
- 尚無金流、配送排程與跨裝置顧客歷史。Telegram 通知需完成後述金鑰設定；後台可重新整理接收訂單。新大港使用自己的 LIFF ID，不沿用千葉的 LIFF ID。

## 部署

Node.js 22+。`npm test`、`npm run build`。Vercel 以 `vercel.json` 建置靜態頁與 Node.js API。

環境變數見 `.env.example`。前端僅使用 publishable key；讀寫訂單仍以原權限運作；新增 Telegram 通知工作需要伺服器端 Secret／service-role key。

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

## Telegram 訂單通知

先套用 `supabase/telegram_notifications.sql` 一次。新訂單 INSERT 觸發器在同一交易中建立 `business_private.order_notifications`；交易未提交，不會有通知工作。checkout API 取得已提交訂單回條後，才由後端領取工作並呼叫 Telegram sendMessage。通知內容從資料庫訂單快照取得，並非信任客人傳來的價格或品名。舊訂單不自動回填通知。

### Vercel Production 環境變數

- `TELEGRAM_BOT_TOKEN`：透過官方 @BotFather 的 /newbot 取得。這是機器人 Token，不需要 Telegram api_id/api_hash。
- `TELEGRAM_CHAT_IDS`：JSON 對照，例如 `{"new-dagang":"-1001234567890","lin-mama":"-1002345678901","ginza-pudding":"-1003456789012"}`。數字僅為範例，必須填實際群組/對話 ID。沒有設定的店保持待通知，不會轉送至其他店。
- `SUPABASE_SERVICE_ROLE_KEY`：商用 Supabase 專案的伺服器端 Secret key（sb_secret_...）或 legacy service_role key，絕不可用 publishable/anon key。
- `CRON_SECRET`：自行產生至少 32 字元的隨機秘密字串，用來保護補送 worker。

Bot Token、Supabase server key、CRON_SECRET 請設為 Secret/Sensitive，僅設定 Production。設定後必須重新部署。不要放進 public/、不要貼在聊天、不要提交 .env.local。原有 SUPABASE_URL 與 SUPABASE_PUBLISHABLE_KEY 保留。

### 找到 Chat ID

1. 在 Telegram 和官方 @BotFather 建立專用 Bot，取得 Token。
2. 若要個人接收，開啟 Bot 並按 Start；若要店家群組接收，把 Bot 加進指定群組，送出 `/start@你的Bot帳號`，確保它有發言權限。
3. 在本機 `.env.local` 填入 TELEGRAM_BOT_TOKEN，再執行 `node --env-file=.env.local scripts/telegram-chats.mjs`，只會列出聊天室 ID/類型/名稱，不會印出 Token 或聊天訊息。此腳本不刪除或變更既有 webhook；若該 Bot 原本有 webhook，請使用新專用 Bot。
4. 將該 ID 放入 TELEGRAM_CHAT_IDS 對應店家，維持字串格式（群組 ID 往往是負數）。

### 重送與限制

- 通知的 pending/sending/sent/failed/uncertain/cancelled 狀態存在資料庫。原子領取工作並核對 claim_id，避免多個請求同時推播同一張訂單。
- 訂單已存檔即成立，缺金鑰或通知失敗不會回報客人送單失敗。
- Telegram 明確回覆拒絕/限流會記錄 failed；每日 08:00（台北時間）由 Vercel Cron 嘗試補送，每次最多 10 筆、單工作最多 5 次。這是每日備援，不是每分鐘重試；後台有「補送 Telegram 通知」按鈕可即時重試。
- Telegram 逾時、非有效回覆、或送達後記錄失敗，可能已發送；此類不盲目自動重送。超過五分鐘未完成的 sending 下次 worker 執行會轉成 uncertain。管理員先檢查群組是否收到，再透過明確確認按鈕補送。
- sent 是 Telegram API 已接受，不代表店家已讀。Telegram 沒有此 API 的通用 exactly-once 保證，不能承諾人工補送後永遠不重複。
- API 回傳給客人不包含任何 Bot Token、chat routing 或 server key。通知只送已明確設定的店家目的地，內容為純文字並限制長度。
- 此次僅有模擬 Telegram API 的測試與回滾資料庫驗證；填好金鑰後還需用一張「測試勿出貨」訂單驗證手機實際收到通知。

總管理台提供「查詢 Telegram 群組 ID」：在 Vercel 設定 Bot Token 並重新部署後，總管理員可查閱 Bot 最近更新中涉及的聊天室 ID 與名稱，不回傳訊息內容或 Token；店家管理員無權使用。此操作不修改或刪除 webhook。

## 管理台登入回跳修正

Supabase signInWithOtp 的 emailRedirectTo 必須放在 options 內；修正後登入信導向 /admin。舊連結若仍在根路徑帶有登入 hash/code，auth-redirect.js 會在同源轉送到 /admin 讓 Supabase SDK 完成 session，不記錄或傳送登入資訊至其他來源。寄信限流會顯示中文提示，不自動重寄。

管理台改用 Supabase Auth Email＋密碼登入，不再寄送 magic link。既有帳號需透過受信任的管理員流程設定密碼；密碼不寫入程式碼或前端環境變數。店家授權仍由 business_private 的管理員與成員資料決定。
