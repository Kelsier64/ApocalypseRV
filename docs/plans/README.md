# 計畫總覽

[文件索引](../README.md) · [遊戲設計](../../GDD.md) · [技術架構](../../architecture.md)

這裡只追蹤還沒完成的事。計畫完成或被取代後，把未結項目搬到下方清單並刪除計畫檔。還沒設計定案的玩法方向在 [GDD 第 9 節](../../GDD.md#section-9)，程式的已知限制在 [architecture 第 6 節](../../architecture.md#section-6)，還沒修的 bug 在[已知問題](../../ISSUES.md)。

## 進行中

| 計畫 | 狀態 | 剩餘工作 |
|---|---|---|
| [RV 擬真操控、翻車與車損](rv-handling-rollover.md) | 首版已實作並合回 main，等待人工驗收 | 輪胎、傳動、部位車損、乘員與跳車傷害、兩段千斤頂救援的試玩手感與聽感 |
| [世界生成重構](world-generation-overhaul.md) | 二維串流已測。[第 2 階段](world-generation-overhaul.md#第-2-階段驗收)已選 B 方案。[第 2.5 階段](world-generation-overhaul.md#第-25-階段驗收)已接入細枝葉與遠景簡化，待試駕確認切換、視野與越野手感。[第 3 階段](world-generation-overhaul.md#第-3-階段驗收)已放地點並接入電子指南針，暫用標準密度。[第 3.5 階段](world-generation-overhaul.md#第-35-階段驗收)已採用 B 版山谷與地表配色，待試駕確認過渡與據點間距。[第 4 階段](world-generation-overhaul.md#第-4-階段驗收)已可試駕三級道路、橋、箱涵、淺灘與下切路段，沿路有設施與事件。新增土路捷徑、迴圈和廢棄林道。[第 4.5 階段](world-generation-overhaul.md#第-45-階段驗收)已接入 A 至 E 的越野地形、房車動態、泥地阻力、撞擊損傷與絞盤救援 | 試駕 Dirt、Gully、Shallow line，確認選線、顛簸與視野，另看路口、跨越物、林道岔路密度與車轍消失的位置。用 Mud 確認泥地手感，再到 Winch 試完全陷車、下車掛鉤、回座收線與搬到車尾後反向救援。第 5 階段處理遠距精度、確認玩家能找路再切換。第 6–9 階段擴充生態區與湖泊 |
| [車載雷達](vehicle-radar.md) | Open 已有車頂測向天線、平板、行車紀錄與 [地形掃描](vehicle-radar.md#地形掃描與地圖下載)。舊圖下載與匯入尚未實作 | [環境收訊、收聽與升級](vehicle-radar.md#後續擴充)排在基本測繪之後，先在 Open 驗證單人只在停車時操作也能找到第一處據點 |
| [架構重構](architecture-refactor.md) | 盤點完成，小清理已完成 | 從 main 分片重構；大型變更逐項提案 |
| [地堡重做](bunker-overhaul.md) | 第 1A 至 7 階段已實作 | 全階段及 Raker 室內視線整體試玩 |
| [物資擴充](loot-expansion.md) | 第 1 階段已驗收。第 2 階段已實作，待試玩。 | 第 3 階段可修復的野外設備，細節待討論 |
| [持物握法原型](hand-grip-archetypes.md) | 圓柱包握、能量棒與藥板捏握、軍糧托握已實作，待試玩 | 其餘形狀的捏握與托握 |
| [宣傳片劇本](promo-trailer.md) | 第 1–3 幕已剪出含旁白、識別音與字幕的開場。第 19 幕地貌對照、第 19 幕 A 行車天氣變化與第 19 幕 B 地貌天氣同步切換已有無旁白成片。T2 第 20 幕、D6 越野和第 21–23 幕的獨立鏡頭 T4–T6 已可錄影 | 回憶段其餘鏡頭與聲音、全片剪輯。扭曲畫面待定 |

## 待人工驗收

已經實作、自動測試涵蓋不到、還沒有人實際玩過確認的項目。驗收通過就刪掉該列；發現 bug 就記到[已知問題](../../ISSUES.md)，要補做的功能改成待辦或開計畫。

| 項目 | 要看什麼 |
|---|---|
| 車載測繪 | 在同一張方位圖上比較行車紀錄與停車按 S 掃描的範圍。試看點陣從近到遠顯示地形的速度，確認中斷後仍能辨認已掃到的區域。試從河谷登高補圖，確認新情報是否值得花 40 電改道。在 [Open](vehicle-radar.md#待試玩與驗收) 停車點選頻譜波峰，逐位微調至鎖定，按 Enter 記錄方位，換位置再量。確認扇形交集與誤差圈能幫助選路，繞路後能找回匿名目標。試開車過岔路，看轉速表右側的軍規側鍵平板是否能一眼讀出轉向。下車比對手持地圖與展開的北向圖，比較開關接收音時能否靠波形分辨相鄰訊號，試用紀錄調回原頻率，並核對圖釘和斷線時間。 |
| 泥地駕駛 | 種子 42 的 [Open 試玩場](../../tests/playgrounds/grid_streaming_playground.tscn)選 Mud。從駕駛座判斷哪裡開始變軟，試著在河岸前停車，倒回草地。比較 Dirt 的起步、轉向與煞車。 |
| 地區與越野 | [B 方案](world-generation-overhaul.md#第-2-階段驗收)每 3 × 3 區預留一站，開場區與站區以外各有 50% 機率無路。先比較[駕駛座視線](world-generation-overhaul.md#第-25-階段驗收)，再用[試玩場](../../tests/playgrounds/grid_streaming_playground.tscn)的 River、Ridge、Basin 確認越野時能否看清近處路線、區分灌叢與樹幹。到 Wetland 看霧中的枯枝輪廓與灌木遮擋。在 Dirt 比較慢開與快開後四輪的耐久，從 Gully 與 Shallow line 比較直過和斜切的代價，確認是否能在撞坑前看出該減速的位置。 |
| 操作音效與短配樂 | 已透過 Godot 混音錄音試聽。用實際耳機和喇叭在[音效試玩場](../../tests/playgrounds/rv_audio_playground.tscn)的 `Supplies` 比較換物、進食、包紮、落地和心跳，從 Esc → Playground 觸發短配樂。切到 `Driver seat`，大雨時拉高轉速，聽左、右兩側的遠方預警。實際遊玩時確認車庫門、維修中斷和地堡回音。見[聲音與混音說明](../../assets/audio/README.md)。 |
| 製造台步進馬達與走線 | 在[列印試玩場](../../tests/playgrounds/crafting_station_playground.tscn)試印身體、千斤頂和繃帶。觀察外框、空移和顯影高度，聽直線定音、升降換音與停機靜音。 |
| 分解機進料 | 在[物資試玩場](../../tests/playgrounds/loot_expansion_playground.tscn)選 Recycler intake，分別試投廢金屬和油桶，再按 Toss a batch 連投。觀察上層廢料在下層捲入後是否自然落下，每件是否都從落點接續捲入。 |
| O6 拍攝補光 | 在[拍攝面板](../guides/promo-capture.md#time-and-weather)調整 Fill light，試拍 Reverse Crawler 穿越，確認樹林暗部與手電筒光束的明暗符合鏡頭需求。 |
| O7 霧中羅盤 | 在[拍攝面板](../guides/promo-capture.md#compass-walk)切換接近點，各走一遍，確認羅盤讀值可辨認、大樓從霧中出現的時機符合鏡頭。 |
| RV 車身細節 | 在[停車試玩場](../../tests/playgrounds/rv_audio_playground.tscn)選 Outside，繞車看四圓燈、窗框與下裙檢修蓋，並從駕駛座確認雨刷停放位置。 |
| 標準引擎 | 在[整車測試場](../../tests/playgrounds/rv_rebuild_playground.tscn)用 F8 到車頭、E 開蓋，確認站立與蹲下時能辨認歧管、汽門蓋和腳座；沿車頭左右移動，檢查艙蓋百葉與底盤橫樑有無閃爍。在[持物測試場](../../tests/playgrounds/player_carry_playground.tscn)選 Standard Engine，確認走動時的遮擋。 |
| RV 厚胎 | 在[停車試玩場](../../tests/playgrounds/rv_audio_playground.tscn)選 Outside，從車側步行到斜前方，確認胎壁、胎肩和舊鋼圈在一般遊玩距離的比例與辨識度。 |
| 扁平包裝握姿 | 在[持物試玩場](../../tests/playgrounds/player_carry_playground.tscn)切換 Military Ration、Energy Bar 和 Painkillers。平視檢查軍糧是否托穩、能量棒和藥板是否夾在指間，再走動、低頭、蹲下並以 Hands 視角檢查物品背面。 |
| 圓柱包握 | 在[持物試玩場](../../tests/playgrounds/player_carry_playground.tscn)的 Esc → Playground → Item 選罐頭、桃子罐、即溶咖啡、繃帶、信號彈及螢光棒。用第一人稱確認平視時手腕自然、四指與拇指從兩側包握，走路、低頭及蹲下時不滑動，信號彈與螢光棒的發光端自然朝外或朝上。 |
| RV 擬真操控 | 見[計畫](rv-handling-rollover.md)的未結項目 |
| 行進間操作車內介面 | 在 [RV 攀爬試玩場](../../tests/playgrounds/rv_climb_playground.tscn)按 F7 從側門上車，進入車廂後按 F2 開始移動。對平板長按 E，嘗試走動或跳躍。關閉平板後確認角色仍站在車內原位，並可恢復操作。 |
| 地堡 Raker 與黑影行為 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42 選 Encounter behavior。確認 Raker 的蟄伏、喚醒、隔牆視線、追丟後搜索與兩房巡邏，再用黑影檢查光照、注視與追丟後返回暗房。 |
| 地堡環境危險 | 在 Environmental hazards 檢查蒸汽預兆、涉水聲與速度、B2 恢復供電前後的積水、吊線接觸與閃光、崩塌落灰與繞路。[步驟](bunker-overhaul.md#7-環境危險) |
| 地堡手擺房間 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42 步行檢查門口、四個寢室床位、三張病床與樓梯燈的吊桿。 |
| 地堡程序化家具 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)開 Esc → Playground，選五種大廳與大房，再用 Next seed 和 Previous seed 比對。確認房間用途、走道與油桶組看起來合理。 |
| 地堡物資與遭遇 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用 Esc → Playground 的 Loot stash、Black Apparition、Barrel Man、Raker 前往生成位置。確認小件物資放得自然、各種怪物的初始位置合理，並試玩追擊與回訪。 |
| 地堡恢復供電 | 用種子 42 分別在 B1 投入電池、B2 倒入汽油，確認聲響、壞燈暗房與黑影退路，出入地堡後檢查燈況。[試玩步驟](bunker-overhaul.md#6-恢復供電) |
| 地堡設施動靜 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42，從 Esc → Playground 逐一觸發事件。聽聲音的方向、遠近和殘響，對照風扇轉動、喇叭亮燈、管線震動、管夾落地和滴水。再步行檢查故障燈與暗房。 |
| 物資擴充 | 用[物資試玩場](../../tests/playgrounds/loot_expansion_playground.tscn)確認治療長按、打斷、疊加回血和食物效果。在 Lighting 確認燈光、落地可見度及黑影反應。在 Field repair 確認車板與輪胎維修的操作。在 Salvage 確認廢料外觀、雙手搬運、回收與丙烷罐爆炸。進正式 POI 後確認新物資分布與大件辨識度。 |
| 主管詞庫語音 | 在[調度喇叭試玩場](../../tests/playgrounds/dispatch_speaker_playground.tscn)聽拼字廣播與話筒回覆：每個詞是否清楚、平板音高與字間停頓像不像舊機器、窄頻音色、訊號弱時的斷續與淡出；設定的 Audio 頁開啟 Broadcast Captions 後字幕是否與聲音一致。規則見[車內調度喇叭](../systems/rv.md#onboard-dispatch-speaker)，素材見[詞庫說明](../../assets/audio/dispatch_voice/README.md) |
| 製造台復活 | 試玩 F7，確認眼睛閉合與睜開，以及移動中車內的觀看舒適度 |
| 受傷暈眩 | 手動重撞、近爆或連續受傷時，確認全黑長度、復焦、耳鳴與逃生操作手感 |
| RV 撞擊 | 在[撞樹試玩場](../../tests/playgrounds/tree_impact_playground.tscn)按 F6，確認樹幹倒下、RV 保留前進速度且引擎耐久下降。在 [Raker 撞擊試玩場](../../tests/playgrounds/raker_impact_playground.tscn)按 Space，確認 Raker 受傷倒地後起身且 RV 繼續前進 |
| 風聲 | 在[環境音試聽場](../../tests/playgrounds/ambience_playground.tscn)聽平靜到暴風、空地與樹林（樹梢呼嘯的錄音已選定）、車廂內與棚下、室內淡出、RV 嘯聲與拍打、強風蓋過遠處的低吼；規則見[環境的風聲](../systems/environment.md#wind-audio) |
| 雷雨 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)選 Thunderstorm，在路旁和車內各聽幾次，確認遠近雷的延遲與音量、車頂下的悶響，以及黃昏閃光的亮度。 |
| 沙塵畫面 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)看沙霧的濃淡與顏色、飛沙與沙團、車廂與屋簷下沒有沙、夜裡車燈的光束、雨幕隨風傾斜、路旁霧塊順風飄與強風時變薄；同時開大霧、夜晚與沙塵暴，確認畫面沒有暗到不能玩；規則見[環境的沙塵](../systems/environment.md#dust) |
| 側風 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)的 Driver seat 情境把風力調到強風與暴風，橫風下直線行駛、過彎與停車：偏向下風的程度要能反打修正、側傾看得出但不嚇人、方向盤抖動不惱人，高速急彎加暴風才會翻；Crosswind tuning 可以即時調，Log crosswind values 印出數值。規則見 [RV 的側風](../systems/rv.md#crosswind) |
| 教學基地 | 階段四的建築美術 |
| 公路隨機生成 | 手動輪驅穿越新分布、追擊、玩家拾取、車撞油桶爆炸 |
| 巨型避難所 | 完整自由遊玩與最終美術 |
| [Orbit 大型加油站](../../tests/playgrounds/production_gas_station_playground.tscn) | 實際開 RV 在加油島間停靠，從早餐吧經調度窗口走到後場，評估貨架可讀性與搬運距離。 |
| [Mile End 廢棄小站](../../tests/playgrounds/mile_end_playground.tscn) | 開 RV 停靠、徒步搜店再搬油回車，確認油桶人露出的位置與時機。預設種子 25 可遇敵。 |
| [建築 kit](../../tests/playgrounds/building_kit_playground.tscn) | 走過參考建築的三個情境：冷灰材質是否符合想要的調性、牆面貼圖重複是否明顯、門窗框與窗台的比例、破窗與完整玻璃的觀感、戶外樓梯上下的手感、從側面能不能走進樓梯、欄杆會不會卡人，以及素模下量體是否清楚 |
| 軍事地堡 | 長局收益與遭遇節奏、自由遊玩、效能 |
| 駕駛體驗 | 一般操作、UI 瞄準、音效聽感 |
| 環境音（實際遊戲） | 試聽場已驗收。實際遊戲中確認教學基地室內聽到的戶外聲夠悶，開進樹林與靠近公路時挑到的聲音跟看到的一致 |
| 玩家腳步（實際遊戲） | 試聽場已驗收。實際遊戲中從公路走到路肩、草地和土路，確認聽到的材質跟看到的地面一致 |
| 怪物聲音（實際遊戲） | 試聽場已驗收。實際遊戲中再聽一次地堡的 Raker 與霧中的巨人腳步，確認在真實地形與殘響下仍好認 |
| 爬行者遭遇 | 在[試玩場](../../tests/playgrounds/crawler_encounter_playground.tscn)確認橫爬是否容易看見、轉向追逐的反應，再跨幾個遊戲夜晚確認正式公路、草地和林地的出現頻率及利用遮蔽逃跑的手感 |
| 夜間手電筒 | 在[林地試玩場](../guides/playgrounds.md#reverse-crawler-encounter)快速抬頭、低頭與轉身，確認光束跟得上視線。抬到約 65° 以上時留意燈頭旁的霧中是否有方形亮斑 |
| Slender Speaker 抓取與處決 | 在[巨人試玩場](../guides/playgrounds.md#slender-speaker-runtime)以 `--mode=8 --pov` 留在駕駛座，對照手掌接觸、提舉、切換至第三人稱與處決的時機 |
| Slender Speaker 遠距預警 | 在[喇叭試聽場景](../../tests/playgrounds/slender_speaker_audio_playground.tscn)從 900 m 開近：遠處悶、帶回音、方向較模糊，靠近時持續變響變清楚，最後幾十公尺最有壓迫感；近距離限幅是否刺耳，回音是否太濕；關門與開門的差別。在正式世界確認關門行駛時仍能在看見巨人前聽出方向 |
| [車內調度喇叭](../../tests/playgrounds/dispatch_speaker_playground.tscn) | 駕駛時能否辨認錶針及起霧前的預警；高音量與引擎、巨人預警的平衡；開關門後車外音量、弱訊斷續及話筒的機器回覆。Esc 的 Playground 頁可立即播報、調訊號、切換路線位置及放電／補電。 |
| 短波收音機 | 實際遊玩時的人聲能否聽清、廣播間隔與車內音量 |
| 長途經濟 | 油電與材料的長途平衡；極端載重、外掛力矩與怪物群 |
| 大型物品與攀梯 | 手持大型物品時拒絕攀梯、攀梯中取得大型物品的脫離 |
| 拍攝工具召喚物品 | 用[拍攝面板](../guides/promo-capture.md#spawn-items)在車廂和地堡各召喚一件物品，確認落點與鏡頭瞄準位置一致，並能用 E 拾取。 |
| 效能 | 串流載入與群怪的幀時間，見[架構重構](architecture-refactor.md#執行效能)的量測清單 |

## 待辦

已知要做、還沒排進計畫的工作。行為不對的 bug 不放這裡，記在[已知問題](../../ISSUES.md)。

| 項目 | 說明 |
|---|---|
| 系統文件逐份改寫 | `docs/systems/` 各檔由舊文件合併而成，要逐份對照程式改寫成現況，刪掉日期、版本史與重複段落。一次一份。尚未改寫：`player`、`rv`、`enemies`；重構會動到的 `player`、`rv`、`enemies` 跟著對應的[重構](architecture-refactor.md)切片改 |
| 存檔重啟 | 2026-11-15 起凍結，規則見[存檔的凍結政策](../systems/saves.md#freeze-policy)。以下任一條件先成立就重啟，一次把所有系統接進存檔：核心循環（開車、搜刮、製作、求生）穩定，或第一次讓別人試玩長時間的版本之前。條件成立時先跟使用者確認 |
| 世界生成稽核延後項目 | 隨[世界生成重構第 5 階段](world-generation-overhaul.md#生成版本與亂數域)切換正式世界時的 `generation_version` 升版一併處理，讓生成指紋只變更一次；只跟舊公路有關的項目隨舊生成刪除。<br>A-09：乾燥路段的導航面在柏油下方，路肩與高架橋接縫護欄的外觀和碰撞不符。<br>A-10：樹根的解析高度與地形三角面不符，樹幹外觀與直柱碰撞不符。<br>A-11：池塘棧橋的碰撞面跨過缺失的木板，水面投影的阻擋範圍高於橋面。<br>A-14：彎道上的里程標可能在串流區塊接縫漏放。<br>A-19：前一層的實體擺放擋住後一層候選點時，會改變後一層後續的隨機抽樣。 |
| 一般座位與丟物手感 | 尚未製作 |
| 中繼站鏈 | 依[找路與推進](../../GDD.md#section-9)規劃。[車載雷達](vehicle-radar.md)不標示中繼站身分。另規劃測向接收機的分工、中繼站派遣、啟用與偏離壓力 |
| 公路事件 | 斷橋改道、前任派遣員的翻車與黑盒子、會響的電話亭、調度喇叭預告前方不通。現有的廢車、釘帶、油桶與油桶人由[世界生成重構](world-generation-overhaul.md)第 4 階段接到路段上 |
| 設定檔統一管理 | 原 GitHub issue #30，只有標題沒有範圍；動工前先跟使用者確認要統一哪些設定 |
| 植被隨風擺動 | 樹、草與布料不隨風擺動，目前沒有任何擺動著色器，所有植被材質都要改；輕物件也不會被吹動。其他風的延伸方向在 [GDD 第 9 節](../../GDD.md#section-9) |
| 休眠 RV 不受側風 | 停到休眠的 RV 不跑 `_integrate_forces`，陣風來時不會晃，要等別的東西喚醒它；若試玩覺得停車時該晃，在底盤的物理步依風力喚醒 |
| 終端指令 | `spawn`、`list`、`freeze`、`camera thirdperson` 尚未實作 |
| 建築改用 kit | 既有建築仍各自用 11 套方塊函式（Orbit、Mile End、巨型避難所三套、避難所牆、POI kit、橋等），要逐棟改用[建築 kit](../guides/building-kit.md)並比較前後。Orbit 的青綠金黃配色不符 GDD 的冷灰低飽和，遷移時一併調整 |
| 建築貼圖重複 | kit 材質以單一照片貼圖平鋪，大面牆看得出重複；需要大尺度的明暗變化或第二層污漬 |
| 敵人 | 怪物在車內主動拆設備或拆出路線；群體遭遇節奏；場址的怪物刷新規則待重新設計（[GDD 第 9 節](../../GDD.md#section-9)） |
