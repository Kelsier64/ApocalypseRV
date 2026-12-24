# 計畫總覽

[文件索引](../README.md) · [遊戲設計](../../GDD.md) · [技術架構](../../architecture.md)

這裡只追蹤還沒完成的事。計畫完成或被取代後，把未結項目搬到下方清單並刪除計畫檔。還沒設計定案的玩法方向在 [GDD 第 9 節](../../GDD.md#section-9)，程式的已知限制在 [architecture 第 6 節](../../architecture.md#section-6)，還沒修的 bug 在[已知問題](../../ISSUES.md)。

## 進行中

| 計畫 | 狀態 | 剩餘工作 |
|---|---|---|
| [RV 擬真操控、翻車與車損](rv-handling-rollover.md) | 首版已實作並合回 main，等待人工驗收 | 輪胎、傳動、部位車損、乘員與跳車傷害、兩段千斤頂救援的試玩手感與聽感 |
| [世界生成重構](world-generation-overhaul.md) | 第 1 至 9 階段已實作，剩第 5 至 7 階段的人工驗收 | 在正式世界[開局、重啟教學、越野搜刮後回訪](world-generation-overhaul.md#第-5-階段驗收)，確認[跨林區、倒樹與讀檔後駛離](world-generation-overhaul.md#第-7-階段驗收)。遠距抖動視行車距離再處理 |
| [車載雷達](vehicle-radar.md) | Open 已有車頂測向天線、平板、行車紀錄與 [地形掃描](vehicle-radar.md#地形掃描與地圖下載)。2026-12-19 試玩確認單人停車操作能找到第一處據點。 | [環境收訊、收聽與升級](vehicle-radar.md#後續擴充)。暫緩[從據點下載舊地圖與匯入前任派遣員的行車紀錄](vehicle-radar.md#下載與回收資料) |
| [頻段節目與音樂](signal-programmes.md) | 設計已定案，尚未動工。音樂由另一個 agent 製作 | 雜訊與調準聲、節目表、接上音樂、試玩調整 |
| [架構重構](architecture-refactor.md) | 盤點完成，小清理已完成 | 從 main 分片重構；大型變更逐項提案 |
| [地堡重做](bunker-overhaul.md) | 第 1A 至 8 階段已實作 | 全階段及 Raker 室內視線整體試玩 |
| [地堡樓梯房重做](bunker-stairs.md) | 三種格局已加入地堡抽選，待確認直跑與繞井外觀 | 梯底、破損與管線的種子變化，再收尾試玩 |
| [物資擴充](loot-expansion.md) | 第 1 階段已驗收。第 2 階段已實作，待試玩。 | 第 3 階段可修復的野外設備，細節待討論 |
| [終端風格 HUD](terminal-hud.md) | 第 1–3 階段已實作，待試玩 | 確認夜間圖示與訊息節奏；第 4 階段的連線狀態可以動工 |
| [持物握法原型](hand-grip-archetypes.md) | 圓柱包握、能量棒與藥板捏握、軍糧托握已實作，待試玩 | 其餘形狀的捏握與托握 |

## 待人工驗收

已經實作、自動測試涵蓋不到、還沒有人實際玩過確認的項目。驗收通過就刪掉該列；發現 bug 就記到[已知問題](../../ISSUES.md)，要補做的功能改成待辦或開計畫。

| 項目 | 要看什麼 |
|---|---|
| 十分鐘 demo | 在 [demo 試玩場](../../tests/playgrounds/dispatch_demo_playground.tscn)從在線中繼站外的列印台醒來，玩到修好下一座站、交貨、再次列印。看全程是否在 10 分鐘內、是否自己找得到通往地堡的樓梯與要交的 Duct Tape、Raker 追逐是否逃得掉、落彈下的車程是否緊張但開得到、倒樹是否讓人自然下車（離開路面約 45 公尺就繞得過去），以及巨人抓人是否像自己沒跑掉。Esc → Playground 有各步驟的時間 |
| 一天 20 分鐘 | `WorldClock.day_length_minutes` 從 30 改成 20。在正式世界玩過一整個晝夜，確認夜晚長度、黃昏的 Crawler、白影與黑影出現的頻率、天氣變化的速度都不會太趕 |
| 操作音效與短配樂 | 已透過 Godot 混音錄音試聽。用實際耳機和喇叭在[音效試玩場](../../tests/playgrounds/rv_audio_playground.tscn)的 `Supplies` 比較換物、進食、包紮、落地和心跳，從 Esc → Playground 觸發短配樂。切到 `Driver seat`，大雨時拉高轉速，聽左、右兩側的遠方預警。實際遊玩時確認車庫門、維修中斷和地堡回音。見[聲音與混音說明](../../assets/audio/README.md)。 |
| 製造台步進馬達與走線 | 在[列印試玩場](../../tests/playgrounds/crafting_station_playground.tscn)試印身體、千斤頂和繃帶。觀察外框、空移和顯影高度，聽直線定音、升降換音與停機靜音。 |
| 分解機進料 | 在[物資試玩場](../../tests/playgrounds/loot_expansion_playground.tscn)選 Recycler intake，分別試投廢金屬和油桶，再按 Toss a batch 連投。觀察上層廢料在下層捲入後是否自然落下，每件是否都從落點接續捲入。 |
| RV 車身細節 | 在[停車試玩場](../../tests/playgrounds/rv_audio_playground.tscn)選 Outside，繞車看四圓燈、窗框與下裙檢修蓋，並從駕駛座確認雨刷停放位置。 |
| 標準引擎 | 在[整車測試場](../../tests/playgrounds/rv_rebuild_playground.tscn)用 F8 到車頭、E 開蓋，確認站立與蹲下時能辨認歧管、汽門蓋和腳座；沿車頭左右移動，檢查艙蓋百葉與底盤橫樑有無閃爍。在[持物測試場](../../tests/playgrounds/player_carry_playground.tscn)選 Standard Engine，確認走動時的遮擋。 |
| RV 厚胎 | 在[停車試玩場](../../tests/playgrounds/rv_audio_playground.tscn)選 Outside，從車側步行到斜前方，確認胎壁、胎肩和舊鋼圈在一般遊玩距離的比例與辨識度。 |
| 扁平包裝握姿 | 在[持物試玩場](../../tests/playgrounds/player_carry_playground.tscn)切換 Military Ration、Energy Bar 和 Painkillers。平視檢查軍糧是否托穩、能量棒和藥板是否夾在指間，再走動、低頭、蹲下並以 Hands 視角檢查物品背面。 |
| 圓柱包握 | 在[持物試玩場](../../tests/playgrounds/player_carry_playground.tscn)的 Esc → Playground → Item 選罐頭、桃子罐、即溶咖啡、繃帶、信號彈及螢光棒。用第一人稱確認平視時手腕自然、四指與拇指從兩側包握，走路、低頭及蹲下時不滑動，信號彈與螢光棒的發光端自然朝外或朝上。 |
| RV 擬真操控 | 見[計畫](rv-handling-rollover.md)的未結項目 |
| 行進間操作車內介面 | 在 [RV 攀爬試玩場](../../tests/playgrounds/rv_climb_playground.tscn)按 F7 從側門上車，進入車廂後按 F2 開始移動。對平板長按 E，嘗試走動或跳躍。關閉平板後確認角色仍站在車內原位，並可恢復操作。 |
| 地堡 Raker 與黑影行為 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42 選 Encounter behavior。確認 Raker 的蟄伏、喚醒、隔牆視線、追丟後搜索與兩房巡邏，再用黑影檢查光照、注視與追丟後返回暗房。 |
| Raker 沉重步態與追擊 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42 選 Encounter behavior，生成巡邏的 Raker 後讓牠看見你，再繞過門口與轉角逃跑。確認走路夠沉重、對峙的停頓不拖也不突兀、過彎不擦牆，以及難度沒有高到甩不掉。 |
| 地堡環境危險 | 在 Environmental hazards 檢查蒸汽預兆、涉水聲與速度、B2 恢復供電前後的積水、吊線接觸與閃光、崩塌落灰與繞路。[步驟](bunker-overhaul.md#7-環境危險) |
| 地堡淹水房與深水 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)選 Flooded rooms，走幾間淹水房再踩進深水。用手電筒和供電後的室內燈各走一次，檢查直走和側移時的水花方向、落回水面後交錯的細波、晃動的倒影，以及破膜時的少量小泡。確認停步後水面恢復平靜、死水夠噁心、腳步聲有黏稠感、深水難認但不覺得不公平、沉沒的畫面與悶掉的聲音，以及有製造台時的重新列印。[步驟](bunker-overhaul.md#7-環境危險) |
| 地堡手擺房間 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42 步行檢查入口、樓梯、通道與走廊的門口，以及樓梯燈的吊桿。 |
| 地堡房間外觀、家具與氛圍 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)開 Esc → Playground，選各種房間，再用 Next seed 和 Previous seed 比對。確認用途、走道、牆面、燈色、薄霧與天花板。[檢查重點](bunker-overhaul.md#8-房間外觀與氛圍) |
| 地堡物資與遭遇 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用 Esc → Playground 的 Loot stash、Black Apparition、Barrel Man、Raker 前往生成位置。確認小件物資放得自然、各種怪物的初始位置合理，單獨出現的油桶搬得動、看不出哪個是油桶人，並試玩追擊與回訪。 |
| 地堡恢復供電 | 用種子 42 分別在 B1 投入電池、B2 倒入汽油，確認聲響、壞燈暗房與黑影退路，出入地堡後檢查燈況。[試玩步驟](bunker-overhaul.md#6-恢復供電) |
| 地堡設施動靜 | 在[地堡試玩場](../../tests/playgrounds/bunker_playground.tscn)用種子 42，從 Esc → Playground 逐一觸發事件。聽聲音的方向、遠近和殘響，對照風扇轉動、喇叭亮燈、管線震動、管夾落地和滴水。走過門口時從側面看風道、配線、管路和發電機排氣管的接合，再檢查故障燈與暗房。 |
| 物資擴充 | 用[物資試玩場](../../tests/playgrounds/loot_expansion_playground.tscn)確認治療長按、打斷、疊加回血和食物效果。在 Lighting 確認燈光、落地可見度及黑影反應。在 Field repair 確認車板與輪胎維修的操作。在 Salvage 確認廢料外觀、雙手搬運、回收與丙烷罐爆炸。進正式 POI 後確認新物資分布與大件辨識度。 |
| 主管詞庫語音 | 在[調度喇叭試玩場](../../tests/playgrounds/dispatch_speaker_playground.tscn)聽拼字廣播與話筒回覆：開頭的識別音每次都放會不會膩、會不會讓修站上線那一刻失色，每個詞是否清楚、平板音高與字間停頓像不像舊機器、窄頻音色、訊號弱時的斷續；設定的 Audio 頁開啟 Broadcast Captions 後字幕是否與聲音一致。規則見[車內調度喇叭](../systems/rv.md#onboard-dispatch-speaker)，素材見[詞庫說明](../../assets/audio/dispatch_voice/README.md) |
| 修站的建築聲音 | 在[中繼站試玩場](../../tests/playgrounds/relay_run_playground.tscn)按 Give what this station needs 拿電池，裝進調度室的電池座。聽風扇啟動、識別音與站名的先後；廣播時走到別的房間，確認每間都聽得清楚、不會糊成一團；走出大樓後聽屋頂大喇叭再報一次站名。確認風道的風聲不會太吵，且與廢棄站有差別。 |
| 逾期打擊 | 在[中繼站試玩場](../../tests/playgrounds/relay_run_playground.tscn)按 Strike，徒步躲幾發，再開車挨幾發。徒步確認壓力夠不夠：站著或直走會被炸，每發都得轉向；快結束時約 10 秒一發，喘不喘得過氣。白天和夜裡各看幾發，確認燃燒軌跡夠清楚、夜裡不會太刺眼。開車確認爆炸看不看得到、嚇不嚇人，前方會不會太多，車身與視野的震動夠不夠、會不會暈，悶爆聲夠不夠重，彎道與坡地上是否仍落在車旁，高速時被命中的次數合不合理。確認警報切斷、下墜聲接手後能不能聽出來襲方向、來不來得及躲，長時間聽會不會煩。走進大樓確認警報響到命中，聽悶響、看落塵。用 Final strike 看結局是否公平；選 RV that can reprint 聽重印後的急鳴、看車被炸毀，預設車輛看拒絕重印。確認下一個單位從新世界的開局避難所開始（要在正式世界看）。 |
| 中繼站電台與主管插播 | 在[中繼站試玩場](../../tests/playgrounds/relay_run_playground.tscn)用 Esc → Playground 的 Listen to station 聽各站，再自己用平板調頻、轉扇區找一次。確認調準的過程好不好懂、電台與主管的聲音分不分得開、沒聲音時想不想得到站可能已廢棄。用 6 hours left、Overdue、Strike 聽插播，確認提示音不刺耳、不會太常響。 |
| 修站只延長配額 | 在[正式流程試玩場](../../tests/playgrounds/first_run_playground.tscn)從開局玩到第二座站。第一座一定是廢棄站：確認聽得懂修好後還要交一件貨、多一天夠不夠湊貨或趕到下一座、同一座站跑兩趟會不會拖慢節奏。延長時數是 `DispatchProfile` 的 `repair_extension_hours`。 |
| 配方解鎖、地點紀錄與天氣預報 | 在[中繼站試玩場](../../tests/playgrounds/relay_run_playground.tscn)反覆按 Give what this station needs 交貨或修站，再用 Station 1 on the list 前往下一座。確認三座站解鎖一項的節奏合不合適、聽不聽得懂主管念的配方與預報、平板上的舊地點會不會讓你想繞路。按 Let the weather run 看預報是否應驗。 |
| 製造台復活 | 試玩 F7，確認倒地、變暗、黑幕紀錄到開始列印的節奏（前段約 5 秒），眼睛閉合與睜開，以及移動中車內的觀看舒適度 |
| 受傷暈眩 | 手動重撞、近爆或連續受傷時，確認全黑長度、復焦、耳鳴與逃生操作手感 |
| RV 撞擊 | 在[撞樹試玩場](../../tests/playgrounds/tree_impact_playground.tscn)按 F6，確認樹幹倒下、RV 保留前進速度且引擎耐久下降。在 [Raker 撞擊試玩場](../../tests/playgrounds/raker_impact_playground.tscn)按 Space，確認 Raker 受傷倒地後起身且 RV 繼續前進 |
| 加強明暗的燈光 | 天光、門燈、加油站、路燈、手電筒、車燈、車內燈與地堡燈都已調整，RV 綠漆調亮。在正式世界開車走一段白天與夜晚，再進一次地堡：確認夜裡仍有壓迫感、手電筒照近牆不刺眼、RV 背光面認得出來、霧天與陰天切換自然。描邊等這項驗收後再決定要不要做。 |
| 戶外底噪與建築室內聲 | 已接進正式遊戲（使用者選定 Field 組，音量用預設值）。在正式世界確認：無風時走在空地、樹林與沙地枯木，底噪不搶耳也不會覺得斷掉。走進開局基地、平民避難所與 Mile End 時聽得出換了空間，出來時淡出自然。巨人旋律與黑影呼吸仍聽得清楚。音量可在[環境音試聽場](../../tests/playgrounds/ambience_playground.tscn)的 `Quiet air` 微調，微風是否加大也還沒決定。規則見[環境音](../systems/environment.md#ambient-audio) |
| 風聲 | 在[環境音試聽場](../../tests/playgrounds/ambience_playground.tscn)聽平靜到暴風、空地與樹林（樹梢呼嘯的錄音已選定）、車廂內與棚下、室內淡出、RV 嘯聲與拍打、強風蓋過遠處的低吼；規則見[環境的風聲](../systems/environment.md#wind-audio) |
| 雷雨 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)選 Thunderstorm，在路旁和車內各聽幾次，確認遠近雷的延遲與音量、車頂下的悶響，以及黃昏閃光的亮度。 |
| 沙塵畫面 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)看沙霧的濃淡與顏色、飛沙與沙團、車廂與屋簷下沒有沙、夜裡車燈的光束、雨幕隨風傾斜、路旁霧塊順風飄與強風時變薄；同時開大霧、夜晚與沙塵暴，確認畫面沒有暗到不能玩；規則見[環境的沙塵](../systems/environment.md#dust) |
| 側風 | 在[天氣試玩場](../../tests/playgrounds/weather_playground.tscn)的 Driver seat 情境把風力調到強風與暴風，橫風下直線行駛、過彎與停車：偏向下風的程度要能反打修正、側傾看得出但不嚇人、方向盤抖動不惱人，高速急彎加暴風才會翻；Crosswind tuning 可以即時調，Log crosswind values 印出數值。規則見 [RV 的側風](../systems/rv.md#crosswind) |
| 教學基地 | 階段四的建築美術 |
| 公路隨機生成 | 手動輪驅穿越新分布、追擊、玩家拾取、車撞油桶爆炸 |
| 巨型避難所 | 完整自由遊玩與最終美術 |
| 中繼站大樓的牆面與大門 | 在[巨型避難所正式世界試玩場](../../tests/playgrounds/megashelter_world_playground.tscn)用種子 42，分別加 `--relay=0`（廢棄）與 `--relay=4`（在線）。從車道開近再下車走到門前，確認牆面夠厚重、色偏不搶眼，遠遠就看得出左側半開的人員門是入口，夜裡只靠門燈或手電筒也找得到。 |
| 被野地吞沒的中繼站 | 在[巨型避難所正式世界試玩場](../../tests/playgrounds/megashelter_world_playground.tscn)用種子 42，分別加 `--relay=0`（廢棄）、`--relay=4`（在線）與 `--relay=1`（沙地，在線）。開 RV 進出並在門前掉頭，確認車道看得出來、不覺得擠；下車繞大樓一圈，看植物的密度、沙堆的高度、穿進牆面的枝葉與夜裡的門燈。 |
| [Orbit 大型加油站](../../tests/playgrounds/production_gas_station_playground.tscn) | 實際開 RV 在加油島間停靠，從早餐吧經調度窗口走到後場，評估貨架可讀性與搬運距離。 |
| [Mile End 廢棄小站](../../tests/playgrounds/mile_end_playground.tscn) | 開 RV 停靠、徒步搜店再搬油回車，確認油桶人露出的位置與時機。預設種子 25 可遇敵。 |
| [建築 kit](../../tests/playgrounds/building_kit_playground.tscn) | 走過參考建築的三個情境：冷灰材質是否符合想要的調性、牆面貼圖重複是否明顯、門窗框與窗台的比例、破窗與完整玻璃的觀感、戶外樓梯上下的手感、從側面能不能走進樓梯、欄杆會不會卡人，以及素模下量體是否清楚 |
| 軍事地堡 | 長局收益與遭遇節奏、自由遊玩、效能 |
| 駕駛體驗 | 一般操作、UI 瞄準、音效聽感 |
| 環境音（實際遊戲） | 試聽場已驗收。實際遊戲中確認教學基地室內聽到的戶外聲夠悶，開進樹林與靠近公路時挑到的聲音跟看到的一致 |
| 玩家腳步（實際遊戲） | 試聽場已驗收。實際遊戲中從公路走到路肩、草地和土路，確認聽到的材質跟看到的地面一致 |
| 怪物聲音（實際遊戲） | 試聽場已驗收。實際遊戲中再聽一次地堡的 Raker 與霧中的巨人腳步，確認在真實地形與殘響下仍好認 |
| 車輪下陷與絞盤救車 | 在[地塊串流場景](../../tests/playgrounds/grid_streaming_playground.tscn)用種子 42，從 Esc → Playground 選 **Winch**（泥岸）與 **Gully**（深溝）：不看提示能否從空轉、下沉和聲音看出車正在陷進去；下陷快慢與倒車退出的難度；能否一眼判斷哪些東西掛得住鉤子；過溝時收線的速度與側傾。規則見[絞盤](../systems/rv.md#winch-recovery) |
| 爬行者遭遇 | 在[試玩場](../../tests/playgrounds/crawler_encounter_playground.tscn)確認橫爬是否容易看見、轉向追逐的反應，再跨幾個遊戲夜晚確認正式公路、草地和林地的出現頻率及利用遮蔽逃跑的手感 |
| 夜間手電筒 | 在[林地試玩場](../guides/playgrounds.md#reverse-crawler-encounter)快速抬頭、低頭與轉身，確認光束跟得上視線。抬到約 65° 以上時留意燈頭旁的霧中是否有方形亮斑 |
| Slender Speaker 抓取與處決 | 在[巨人試玩場](../guides/playgrounds.md#slender-speaker-runtime)以 `--mode=8 --pov` 留在駕駛座，對照手掌接觸、提舉、切換至第三人稱與處決的時機 |
| Slender Speaker 遠距預警 | 在[喇叭試聽場景](../../tests/playgrounds/slender_speaker_audio_playground.tscn)從 900 m 開近：遠處悶、帶回音、方向較模糊，靠近時持續變響變清楚，最後幾十公尺最有壓迫感；近距離限幅是否刺耳，回音是否太濕；關門與開門的差別。在正式世界確認關門行駛時仍能在看見巨人前聽出方向 |
| Slender Speaker 撞樹追逐 | 每棵樹保速 0.3 已定案。在正式世界的霧中森林，或[撞樹試玩場](../../tests/playgrounds/giant_tree_chase_playground.tscn)確認：倒樹聲能否聽出距離與方向、坡地上直線追逐是否自然、開 RV 時倒木會不會卡住車 |
| Slender Speaker 地形追蹤 | 在[地塊串流場景](../../tests/playgrounds/grid_streaming_playground.tscn)以 `--scenario=Fog` 引牠穿過樹林、坡地與橋頭：是否還會打轉或停在地塊邊界，跨過倒木、轉彎前減速與卡住後的退步看起來是否自然 |
| 中繼站涵蓋範圍 | 在正式世界的霧中森林被巨人追時往在線站開：訊號表回升能否當成快到的提示，牠停在邊界目送、再轉身離開看起來是否自然，修好廢棄站後那一帶有沒有變安全的感覺。半徑約 1.5 公里合不合適，調整值是 `DispatchProfile` 的 `coverage_radius` 與 `coverage_fade`。規則見[派遣系統](../systems/dispatch.md#relay-coverage) |
| [車內調度喇叭](../../tests/playgrounds/dispatch_speaker_playground.tscn) | 駕駛時能否辨認錶針；高音量與引擎、巨人預警的平衡；開關門後車外音量及話筒的機器回覆。用 Esc 的 Playground 頁切換 In coverage、At the edge、Far outside：例行廣播的斷續與雜訊會不會太重或太輕，警告在雜訊下是否每個字都聽得清楚 |
| 短波收音機 | 實際遊玩時的人聲能否聽清、廣播間隔與車內音量 |
| 長途經濟 | 油電與材料的長途平衡；極端載重、外掛力矩與怪物群 |
| 大型物品與攀梯 | 手持大型物品時拒絕攀梯、攀梯中取得大型物品的脫離 |
| 效能 | 串流載入與群怪的幀時間，見[架構重構](architecture-refactor.md#執行效能)的量測清單 |

## 待辦

已知要做、還沒排進計畫的工作。行為不對的 bug 不放這裡，記在[已知問題](../../ISSUES.md)。

| 項目 | 說明 |
|---|---|
| 系統文件逐份改寫 | `docs/systems/` 各檔由舊文件合併而成，要逐份對照程式改寫成現況，刪掉日期、版本史與重複段落。一次一份。尚未改寫：`player`、`rv`、`enemies`；重構會動到的 `player`、`rv`、`enemies` 跟著對應的[重構](architecture-refactor.md)切片改 |
| 存檔重啟 | 2026-11-15 起凍結，規則見[存檔的凍結政策](../systems/saves.md#freeze-policy)。以下任一條件先成立就重啟，一次把所有系統接進存檔：核心循環（開車、搜刮、製作、求生）穩定，或第一次讓別人試玩長時間的版本之前。條件成立時先跟使用者確認 |
| 統一的遊戲結束畫面 | 判定規則見 [GDD 生命與死亡](../../GDD.md#section-4)：玩家死亡，而且製造台無法啟動列印。動工時把[死亡流程](../../player/body_recovery.gd)的原地復活換成失敗，並把[最終打擊的結尾](../../world/strike/strike_ending.gd)併進同一個畫面。動工前跟使用者確認：開局教學還沒裝好製造台時死亡怎麼算、列印到一半缺電或製造台被毀算不算失敗、佇列已滿時身體要不要插隊 |
| 一般座位與丟物手感 | 尚未製作 |
| 中繼站鏈 | 依[找路與推進](../../GDD.md#section-9)規劃。[車載雷達](vehicle-radar.md)不標示中繼站身分。另規劃測向接收機的分工。配額、各站需求、派遣螢幕與逾期打擊見[派遣系統](../systems/dispatch.md) |
| 在線站與廢棄站的室內差異 | 兩種站的雜亂程度與物資量目前相同；廢棄站再加積水與塌落的天花板 |
| 中繼站的遠景燈與電台情報 | 屋頂紅燈只在世界載入範圍內（約 300 公尺）看得到，要更遠得另做不隨區塊載入的光點。電台再加念主管不知道的附近情報，例如起霧或巨人出沒 |
| 火箭彈的爆炸特效 | 目前借用油桶的火焰，要做自己的 |
| 公路事件 | 斷橋改道、前任派遣員的翻車與黑盒子、會響的電話亭、調度喇叭預告前方不通。現有的廢車、釘帶、油桶與油桶人由[世界生成重構](world-generation-overhaul.md)第 4 階段接到路段上 |
| 設定檔統一管理 | 原 GitHub issue #30，只有標題沒有範圍；動工前先跟使用者確認要統一哪些設定 |
| 植被隨風擺動 | 樹、草與布料不隨風擺動，目前沒有任何擺動著色器，所有植被材質都要改；輕物件也不會被吹動。其他風的延伸方向在 [GDD 第 9 節](../../GDD.md#section-9) |
| 休眠 RV 不受側風 | 停到休眠的 RV 不跑 `_integrate_forces`，陣風來時不會晃，要等別的東西喚醒它；若試玩覺得停車時該晃，在底盤的物理步依風力喚醒 |
| 地堡地面入口造型 | 入口外觀是素面的水泥盒加平板門，缺少軍事設施的感覺。動工前需要一張參考圖 |
| 終端指令 | `spawn`、`list`、`freeze`、`camera thirdperson` 尚未實作 |
| 建築改用 kit | 既有建築仍各自用 11 套方塊函式（Orbit、Mile End、巨型避難所三套、避難所牆、POI kit、橋等），要逐棟改用[建築 kit](../guides/building-kit.md)並比較前後。Orbit 的青綠金黃配色不符 GDD 的冷灰低飽和，遷移時一併調整 |
| 建築貼圖重複 | kit 材質以單一照片貼圖平鋪，大面牆看得出重複；需要大尺度的明暗變化或第二層污漬 |
| 敵人 | 怪物在車內主動拆設備或拆出路線；群體遭遇節奏；場址的怪物刷新規則待重新設計（[GDD 第 9 節](../../GDD.md#section-9)） |
