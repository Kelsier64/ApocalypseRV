# 計畫總覽

[文件索引](../README.md) · [遊戲設計](../../GDD.md) · [技術架構](../../architecture.md)

這裡只追蹤還沒完成的事。計畫完成或被取代後，把未結項目搬到下方清單並刪除計畫檔。還沒設計定案的玩法方向在 [GDD 第 9 節](../../GDD.md#section-9)，程式的已知限制在 [architecture 第 6 節](../../architecture.md#section-6)，還沒修的 bug 在[已知問題](../../ISSUES.md)。

## 進行中

| 計畫 | 狀態 | 剩餘工作 |
|---|---|---|
| [合作模式](coop.md) | 規則已定案，要進第一個發售版本。尚未動工 | 先做兩人的連線原型，通過後寫完整計畫並分片改造，最後由使用者驗收一次 |
| [中繼站樓層](relay-floors.md) | 整棟大樓都在真實世界，每座站都能上樓。高射砲塔與階梯塊體已確認，雙塔連橋、筒倉群、頭重腳輕與開局的站已完成、待試玩 | 依試玩結果調整，使用者同意後合併 |
| [車載雷達](vehicle-radar.md) | Open 已有車頂測向天線、平板、行車紀錄與[地形掃描](vehicle-radar.md#地形掃描與地圖下載)，已通過試玩 | [環境收訊、收聽與升級](vehicle-radar.md#後續擴充)。暫緩[從據點下載舊地圖與匯入前任派遣員的行車紀錄](vehicle-radar.md#下載與回收資料) |
| [頻段節目與音樂](signal-programmes.md) | 雜訊、調準聲、收聽跟著訊號、節目表與主管的提醒已實作待試玩。音樂由另一個 agent 製作 | [開車時換台](signal-programmes.md#開車時換台)、[分段的命令與紀錄](signal-programmes.md#分段的命令與紀錄)、[娛樂節目](signal-programmes.md#娛樂節目)與[歌曲](signal-programmes.md#歌曲)的提案待使用者確認、接上音樂、試玩調整、真人錄音 |
| [架構重構](architecture-refactor.md) | 盤點完成，小清理已完成 | 從 main 分片重構；大型變更逐項提案 |
| [物資擴充](loot-expansion.md) | 第 1、2 階段已驗收 | 第 3 階段可修復的野外設備，細節待討論 |
| [終端風格 HUD](terminal-hud.md) | 第 1–3 階段已驗收，第 4 階段的連線狀態待試玩 | 確認第 5 階段的派遣通知，多人連線訊息留待合作模式 |
| [疊印](overprint.md) | 已接進地堡，約三分之一的多層地堡會出現 | 試玩調整數值，再換成專屬錄音 |
| [宣傳鏡頭](promo-shots.md) | 錄影工具完成，前兩顆已試拍，待使用者看過 | 確認畫面風格，再拍其餘五顆 |
| [持物握法原型](hand-grip-archetypes.md) | 圓柱包握與藥板捏握已驗收；彈藥盒、能量棒、牛肉乾、軍糧與膠帶改為側握（`GRASP`），番茄、補胎包、急救箱與藥瓶組平放掌心（`CRADLE`），未試玩 | 其餘形狀的捏握與托握 |

## 待人工驗收

已經實作、自動測試涵蓋不到、還沒有人實際玩過確認的項目。驗收通過就刪掉該列；發現 bug 就記到[已知問題](../../ISSUES.md)，要補做的功能改成待辦或開計畫。

| 項目 | 要看什麼 |
|---|---|
| 雙精度引擎 | 開車離起點 10 公里以上，看儀錶板、後視鏡和控制台還會不會閃；駕駛、物理和畫面跟以前比有沒有異樣。引擎說明見 [Godot engine build](../guides/engine.md) |
| 油耗 | 從開局開到第二站，再走一段公路和一段越野。看還會不會常常擔心沒油、撿到汽油罐還有沒有價值，以及開局站裡的罐數夠不夠。數值見[油耗目標](../systems/economy.md#fuel) |
| 派遣員制服 | 在車內和地堡看列印出的身體與背影，確認白面罩和橙色滾邊融入場景。實際拿手電筒、轉方向盤和攀梯，確認袖口與披肩不遮擋視線。 |
| Slender Speaker 追慢車與伸手 | 在 [Slender Speaker playground](../../tests/playgrounds/slender_speaker_playground.tscn) 的自由模式開慢車，確認牠能並肩走、砸車和抓人，身體沒有推擠 RV。加速或在拳頭落下前轉向，確認能閃開。回到停車模式下座，在車廂來回跑，確認牠會拆完同一片車頂、伸手夠快，玩家也有機會閃過。用移動砸車模式確認拳頭碰到車板時，受損的位置看得清楚。車尾拆開後，拳頭會直接打底盤、扣引擎耐久，看等速行駛時會不會太快被打壞。抓取太難躲時，調 [slender_speaker_settings.gd](../../enemies/slender_speaker/slender_speaker_settings.gd) 的 `cabin_grab_` 開頭各值 |
| 隱藏指令 | 主選單輸入 `cheat god on` 後派遣，確認平板能看到並關閉無敵。試試在牆內輸入 `cheat off`，提示是否說清楚為何仍在飛行。檢查落水與掙脫時的視角和操作 |
| 畫面濾鏡 | 預設就是 Ink，只畫描邊和墨線，不加霧；到 Esc → Video 的 Scene Filter 換成 Original 或 Ink and Layered Fog 對照，也可以調強度。Layered Fog 發售前要不要留；一般陰天沒有霧團，會不會太平；近處地面和建築的顏色自不自然；地面的墨線會不會太多、太重，走路和開車時會不會閃；樹葉線條會不會閃；沙塵、大雨、夜裡開車看不看得清；地堡裡的線條和暗處 |
| 中繼站最後一段路 | 用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `--road-end --world-seed=1`，從車道盡頭出發。走到門口是緊張還是無聊？距離合不合適？霧裡找不找得到門？再開 RV 穿過去，越野的代價夠不夠讓人猶豫？ |
| 會透光的霧 | 用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `'--scenario=Birch forest'` 或 `'--scenario=Marsh'`，再用 [weather_playground](../../tests/playgrounds/weather_playground.tscn) 加 `'--scenario=Driver seat'` 選霧並調到夜裡。Playground 分頁的 Lit mist 開關可以前後對照。霧還假不假；慢慢走近牆或大樓時，近處的霧是飄過去還是整片褪掉，20 到 30 公尺的大樓會不會太早看清楚；走路和開車時霧團像不像固定在世界裡，會不會閃；朝太陽的方向會不會太亮；夜裡車燈的光束會不會擋住前路；白天濃霧裡地面的亮度自不自然、10 到 25 公尺的怪物還認不認得出來，霧會不會太灰太平。中繼站的路上另外加濃：用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 從 RV 走到站門，近處夠不夠看不清、會不會迷路，靠近大樓時霧變薄自不自然；Playground 分頁的 Mist up close 可以現場調。數值在 [world_atmosphere_profile.gd](../../world/world_atmosphere_profile.gd) 的 `lit_mist_*` |
| 中繼站周圍的霧與沙 | 用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `'--scenario=Open grassland'`（沙）或 `'--scenario=Marsh'`（霧），Playground 分頁可換地形、開關、調距離和沙牆。下車後會不會緊張；沙牆來的時候可怕還是煩，間隔合不合適；廢棄站沒有紅燈時是可怕還是單純迷路；回程找不找得到 RV；開車接近時變濃的過程自不自然。數值在 [world_atmosphere_profile.gd](../../world/world_atmosphere_profile.gd) 的 `relay_*` |
| 中繼站周圍與公路兩旁的地形 | 用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 走完兩座站之間的路：前路會不會一段一段露出來，還是仍然太空；翻土丘走向站門是緊張還是拖；把 RV 硬開過土丘的代價夠不夠；路旁土坡會不會太常擋住去路、離開公路時找不找得到缺口。坡度與高度在 [relay_earth.gd](../../world/terrain/relay_earth.gd) 和 [world_field.gd](../../world/terrain/world_field.gd) 的 `BANK_*` |
| 中繼站外的鐵絲網與拒馬 | 用同一個測試場加 `--road-end --mix=fence`，換 `--world-seed=` 看別座站。被網子擋住時會不會自然沿著找破口，還是覺得卡住；網子擋得住人但 RV 壓得過去，合不合理；拒馬在霧裡像不像黑影、開車會不會太容易撞上；兩種東西會不會太多或太少 |
| 中繼站外斷掉的電線 | 用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Wake on the print bed`：順著電線桿走，路上還會不會空；找不找得到圍欄的破口，破口後面就是斷線會不會太擠；高草會不會太擋路；火花夠不夠早看到、聽到，知不知道不能碰；碰到的傷害夠不夠痛。再用 `At the end of the road`：會不會沿著網子找到被電線桿壓垮的破口，打擊下會不會太煩；修好站出來時，注不注意得到斷線開始冒火花，濃霧裡能不能靠它認路。傷害與間隔沿用 [bunker_hazard_settings.tres](../../world/instances/bunker_hazard_settings.tres)，位置與比例在 [relay_line.gd](../../world/terrain/relay_line.gd) |
| 中繼站的舊防線 | 用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `--road-end --mix=front`，或 `--mix=front,grass`（廢棄站，有高草）。會不會想在走上面和走壕溝之間選；霧裡和晚上看不看得到地雷，數量太多還是剛好；踩到的傷害夠不夠痛；溝裡是緊張還是無聊，爬出來順不順；開 RV 過去時找不找得到塌平的缺口。壕溝擋不擋得住打擊和巨人，也要在正式遊戲裡碰到才能判斷。位置與數量在 [relay_front.gd](../../world/terrain/relay_front.gd)，傷害在 [mine_field.gd](../../world/relay/mine_field.gd)。玩過之後再決定要不要加前任派遣員翻覆的 RV |
| 中繼站前的混搭與廢車 | 用同一個測試場加 `--road-end --mix=line,front,wreck --world-seed=141`（電線、舊防線、廢車都有），或 `--mix=line,wreck --world-seed=7`（沙地裡埋了半截的車）。混在一起會不會太擠，每座站走起來像不像不同的地方；霧裡看到車的黑影會不會緊張，走近看不看得出它為什麼停在那裡；會不會為了車旁的東西離開電線桿；躲在車後有沒有用；開 RV 時會不會嫌它擋路。抽選比例在 [relay_mix.gd](../../world/terrain/relay_mix.gd)，廢車在 [relay_wrecks.gd](../../world/terrain/relay_wrecks.gd) |
| SAN 隨處境升降 | 地堡、夜間開車、被追、看到屍體時掉得快慢合不合理；待在亮著燈的 RV 等到一半會不會太慢；SAN 歸零後開車的油門卡住、方向盤偏、換檔失敗會不會太常或太難應付，踩煞車是否都來得及。用 [san_playground](../../tests/playgrounds/san_playground.tscn) 與 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn)，Playground 分頁可設定 SAN 並列出目前速率與原因 |
| 休息椅 | 搬運、擺進 RV 和放在地上順不順；坐下與站起的視角跳動會不會不舒服；站起的位置合不合理；回復速度值不值得帶一張。用 [san_playground](../../tests/playgrounds/san_playground.tscn) 的 Chair 場景 |
| 主畫面與失敗畫面的節奏 | 開機檢查的速度看不看得清、夠不夠襯托 `Failed to reach command`；停頓與清空的長短；失敗畫面約 16 秒才出片名會不會太久；看不看得懂為什麼沒能重印。用 [title_screen_playground](../../tests/playgrounds/title_screen_playground.tscn)，`settings` → Playground 選原因 |
| 主畫面的印錯與小動靜 | 兩個頭、脖子太長、倒立夠不夠嚇人，結束時瞬間恢復會不會太突然；放著不動時的睜眼與歪頭節奏。用 [title_screen_playground](../../tests/playgrounds/title_screen_playground.tscn)，`settings` → Playground 選 |
| 主畫面的指令輸入 | 選單自動打字的速度會不會拖慢操作；開場途中打字就快轉會不會誤觸。直接從主畫面試 |
| 最終打擊的最後一印 | 用 [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn) 的 `RV that can reprint`，Esc → Playground 選 `1 minute to the final strike`，關選單留在室外。聽雙音跟著列印加快、變響後突然停住，看看印頭停回去到切車外是否順、落彈是否來得及看清楚。再玩 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Station supplied`，離站等巨人，看看車外多留的一拍夠不夠看出是第二天早上，霧和巨人也都不在了 |
| 主世界的失敗流程 | 印不出身體就直接失敗會不會太嚴厲，2.2 秒全黑夠不夠。要從標題畫面派出 unit，在主世界實際死一次 |
| 難度三檔 | 簡單和困難的傷害、飢餓、物資、怪物頻率手感對不對；簡單時跌落致死高度與非最後一發的打擊直擊不再致死能否接受。傷害與飢餓用 [loot_expansion_playground](../../tests/playgrounds/loot_expansion_playground.tscn) 的 Treatment 情境，Esc → Playground 切換；物資與怪物要從主選單選難度開新局 |
| 塑膠水桶與馬達改單手 | 第一人稱拿著水桶（47×74 cm）和馬達走路、蹲下、低頭，會不會擋視線、手是否貼在物品上；地堡室內的馬達現在可能放在家具上，位置合不合理；機架與販賣機芯維持雙手，是否接受或要在 Blender 加握把重做 |
| 絞盤新操作 | 同下一列的測試場。按一下 E 開始、再按一下停，F 收回，順不順；邊收線邊看四周時 8 m 的範圍夠不夠；畫面中央那行字看不看得懂、會不會太吵；鋼索擦到地形時停機會不會太頻繁 |
| 地錨與 20 m 絞盤 | 用 [grid_streaming_playground](../../tests/playgrounds/grid_streaming_playground.tscn) 加 `--scenario=Gully` 把車開進溝裡，地錨在快捷欄第二格。打五下的時間和敲打聲對不對；用 F 放下再對著它按住 E 順不順；20 m 夠不夠、會不會常被地形擋線；開局就有絞盤會不會讓越野變得沒風險；手上的地錨擋不擋視線 |
| 停車操作自動拉手煞車 | 停穩後直接用後坡板、換引擎、修引擎、絞盤、掃描與駕駛座平板，拉煞車的聲音和時機自不自然；開走前要記得放手煞車會不會困擾 |
| 充電座 | 30 秒充滿的節奏、耗電有沒有感覺；預裝在道具箱旁的牆上，開局看不看得到、順不順手；自己裝到牆上好不好放、好不好對準；手電筒的電量還有沒有壓力；拿在手上擋不擋視線；小燈看不看得出正在充電。用 [loot_expansion_playground](../../tests/playgrounds/loot_expansion_playground.tscn) 的 Charging dock 場景 |
| 盆栽 | 種子找不找得到、種一次值不值得佔 RV 的位置；約一天半收成和一天澆一次水的節奏；從植物的樣子看不看得懂缺水；拿著搪瓷水壺澆水不會用完會不會怪；捧著盆栽走路擋不擋視線。用 [loot_expansion_playground](../../tests/playgrounds/loot_expansion_playground.tscn) 的 Plant pot 場景 |
| RV 終端五頁改版 | Crafting 用滾輪、方向鍵、Enter 與雙擊找東西和排佇列順不順；雙擊會不會誤觸；Overview 的警告跳頁好不好懂；燈光開關與輪胎換了頁面後找不找得到 |
| 棚屋、檢查哨、貨運點重做 | 九種格局從路上看不看得出是什麼地方；進屋、上貨櫃坡道、上瞭望台、鑽進翻覆的貨櫃會不會卡；物資找得到但不會太顯眼；拖車倒進去好不好停。用 [production_minor_poi_playground](../../tests/playgrounds/production_minor_poi_playground.tscn) 的 `--site=roadside_shed_0` 等參數指定格局 |
| 路面材質與雜物 | 正式遊戲裡開過柏油、碎石、泥土三種路。開快時路面細節會不會閃爍；夜裡開頭燈看不看得清標線和路緣；爛路和好路的比例對不對；路上的草和碎塊沒有碰撞，輾過去會不會覺得假。路況分段在 `world/terrain/road_wear.gd` |

| 點陣終端字的 HUD | 左上角讀數（第一行是天數與連線狀態）、右側按鍵提示（按 J 打開）在你的螢幕解析度下字夠不夠大、會不會太搶眼；HUD 不顯示時間後，陰天、起霧和在室內時抓不抓得到天黑，會不會太煩；亮天空和雪地前讀不讀得清；跟還是平滑字型的訊息列、道具欄放在一起會不會突兀。在主世界直接看 |
| HUD 連線狀態 | 開車離開開局中繼站約 1.5 公里，左上角從 LINK OK 變成琥珀底黑字的 NO CARRIER，往回開約 25 公尺後恢復，在邊緣來回不閃爍；進出涵蓋範圍內外的建築時狀態不變。不想開遠路時用 [dispatch_speaker_playground](../../tests/playgrounds/dispatch_speaker_playground.tscn) 的 Signal 滑桿 |
| 中繼站的五種外觀 | 開車抵達時一眼分不分得出是哪一種、像不像同一個網路蓋的；房車在雙塔之間和懸空的大樓底下掉頭會不會卡；站代號加了深色底後在陰影裡夠不夠清楚；抬頭看懸挑底面、走到筒倉的出料口和檢修門旁邊，細節夠不夠、會不會卡。用 [megashelter_playground](../../tests/playgrounds/megashelter_playground.tscn)，F5 依序換家族 |
| 廢棄中繼站的大型損毀 | 開車抵達時看不看得出這站廢棄；輕度的（只缺一角）會不會太不明顯；瓦礫堆踩上去、開車擦過去會不會怪；晚上和陰影裡的破口像不像大樓的一部分。用 [megashelter_playground](../../tests/playgrounds/megashelter_playground.tscn)，F11 切換損毀、F5 換下一種 |
| 雙塔連橋的真實樓層 | 找不找得到過橋的路，過橋那一刻夠不夠有感覺；橋上的陽台、露天的斷橋值不值得停下來看；兩段樓梯加起來會不會太長；每層像不像不同的地方；屋頂或崩壞區夠不夠有感覺；露天橋面會不會太容易摔死。用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `'--scenario=Twin towers online'` 或 `'--scenario=Twin towers broken open'` |
| 筒倉群的真實樓層 | 走進圓形房間和空筒倉那一刻有沒有感覺；圓形房間好不好走、家具會不會卡；繞著空筒倉的走道時想不想往下看；從前院看不看得到炸開的筒倉、想不想上去；新的外形（筒倉在入口兩側或排在一側）好不好看。用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `'--scenario=Silos online'` 或 `'--scenario=Silos broken open'` |
| 頭重腳輕的真實樓層 | 走進吊貨陽台、從地上的洞往下看前院那一刻有沒有感覺；想不想把東西從洞口丟下去，丟下去找不找得到；欄杆夠不夠擋住失足；從陽台到屋頂那段會不會太長；從前院看不看得到洞口與垮掉的樓角；加寬後的底座還像不像頭重腳輕。用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) 加 `'--scenario=Top-heavy block online'` 或 `'--scenario=Top-heavy block broken open'` |
| 中繼站一樓的擺設與動靜 | 大廳像不像倉促的收容所、各功能房夠不夠滿；搬大件和被黑影追時走道會不會卡；漏水聲與閃燈的頻率。用 [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn)，從 Playground 分頁換情境；也可以從正常開局走進第一座站 |
| 地堡淹水房的深坑避開門到門直線 | 錯開的兩扇門之間直直走過去會不會仍覺得貼著坑緣；深坑變少了一點，還遇不遇得到 |
| 枯松與斷松的樹枝、樹根接地 | 走到枯松、斷松旁邊抬頭看，樹枝的粗細、接到樹幹的地方、斷口和分枝還像不像插上去的棍子；開車撞倒枯松時會不會頓一下；起伏地上的樹根還有沒有懸空。用 [grid_streaming_playground](../../tests/playgrounds/grid_streaming_playground.tscn) 加 `--at=-802,-40` |
| 地堡陷阱旁的通道 | 蒸汽管、垂線、積水旁繞過去會不會卡；家具前方的空位或地上碎屑看起來像不像擋路 |
| 地堡入口 | 開車經過時認不認得出是地堡、夜裡靠門燈找不找得到；走進通道、搬大件出來會不會卡到落石、油桶或矮柱；爬上土丘和從牆頂跳下來順不順；不同地點看不看得出差別。用 [production_minor_poi_playground](../../tests/playgrounds/production_minor_poi_playground.tscn) 的 `--site=bunker`，加 `--index=1` 等換一座 |
| 疊印的追逐 | 聽不聽得出牠在哪、離多遠；門能不能真的救命，直線會不會來不及跑；牠停下來聽的時候夠不夠緊張，蹲著溜不溜得掉；撲過來時躲不躲得掉，被拖進身體看不看得懂；大隻和小隻玩起來差別夠不夠；吵醒後四處遊走會不會太煩；靠太近被發現的距離合不合理；牠睡的位置是不是走進房間才會發現，會不會一進門就被撲；睡著時改成隔牆聽不到、機器聲吵不醒之後，還會不會覺得離很遠牠就醒了，或反而太難吵醒；一半一開始就醒著，會不會太常遇到、太早被追；啟動發電機把牠引來，看不看得出是自己造成的，換到燈光值不值得；調頭看起來順不順；屍體被融進去、從牠身上冒出來看不看得懂；身體彎過轉角、擠門和上下樓梯看起來順不順；正式地堡裡門框的手印會不會讓人起疑，三分之一的機率合不合適，和 Raker、黑影同時出現會不會太難。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Overprint` 場景 |
| 地堡樓梯 | 三種格局上下樓、搬大件轉彎、上樓與下樓時被 Raker 追；欄杆會不會卡人或翻得過去；梯底的雜物會不會礙事，不同種子看不看得出差別。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Stairs` 場景，Esc → Playground 換種子；Raker 要在 `Full bunker` 遇到 |
| 地堡底噪 | 很輕的低頻嗡聲會不會太小聲或太明顯；從樓梯間走進地堡時接得順不順；蓋不蓋得住 Raker 與疊印靠近的聲音 |
| 地堡漏水 | 滴水的間隔與音量夠不夠自然、會不會太吵；水波和天花板水漬在手電筒下看不看得清楚；淹水房多處漏水時順不順。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Flooded rooms` 場景，Esc → Playground 的 `Leaks` |
| 地堡警報 | 遠遠看不看得到紅光、來不來得及停下；蹲下穿過、等它抬頭再走的節奏順不順；警報聲夠不夠嚇人、會不會太吵；Raker 衝向感應器時躲不躲得掉、能不能拿來調虎離山；警報箱找不找得到；每層的數量會不會太煩。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Indoor alarm` 場景 |
| 地堡漏雨房 | 雨滴、水花與漣漪夠不夠像下雨；水聲夠大但不刺耳，從門外聽得出來；進門後聽不見 Raker 靠近的感覺合不合理、會不會不公平；玩家看不看得懂在裡面可以放心跑；出現機率是否太低。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Rain room` 場景 |
| 淹水房的深坑線索 | 拿手電筒照水面，淺水透出的褐色和深坑的黑分不分得出來，會不會太明顯或根本看不出來；走動時水底的光自不自然；倒影夠不夠清楚。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Flooded rooms` 場景，Esc → Playground 的 `Next room with deep water` |
| Raker 面具與防護衣 | 在[地堡](../../tests/playgrounds/bunker_playground.tscn)隔著門框看巡邏、追逐與停步嗅探，確認駝背和爪尖在低光下看得清楚，側照不露牙。用 [Raker 試玩場景](../../tests/playgrounds/raker_playground.tscn)看正面、低姿勢撲抓、咬合、撲空與掙脫，確認裂口、雙手包圍和咬合聲的節奏。開著手電筒被抓時，留意甩動中能不能看清倒鉤，以及咬下前喉嚨突然張開、收緊的動作。另看駕駛座近距離是否穿模。 |
| Raker 追逐與撲抓 | 背對牠逃跑時，能不能靠重腳步和越來越急的粗喘聽出方向、距離，會不會聽不見撲抓前兆；繞過轉角後，能不能從嗅探聲聽出牠跟丟了；抓住和咬空好不好分辨。正面、背後被抓夠不夠嚇人；被抓離地面甩動時畫面會不會太晃，布娃娃身體自不自然；掙脫後落地順不順；側閃後撲空的動作順不順；狹窄走道裡手肘會不會穿牆；在地堡裡繞過道具、長凳和門框時順不順，還會不會卡住，跨過地上的矮道具會不會看起來像穿過去。用 [raker_playground](../../tests/playgrounds/raker_playground.tscn) 或在地堡遇到 |
| Raker 追丟後回房 | 逃出地堡再進來，門口是不是空的、有沒有喘息空間；躲過一次後牠慢慢走回去，來不來得及趁機離開或搜刮，會不會太安全；走回去的路上又撞見牠公不公平。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) 的 `Encounter behavior`，回訪要在正式遊戲裡試 |
| RV 換檔 | 平地和斜坡上按住 W 或 S 從煞車轉為換向是否順手、兩鍵同時按住時是否容易停穩，以及在駕駛座聽到的打齒聲音量是否合適。用 [rv_handling_playground](../../tests/playgrounds/rv_handling_playground.tscn) |
| 路上的油桶 | 大多改到路肩後，開車時看不看得到、會不會想停下來撿；路中間的少數夠不夠閃；油桶人變多後，簡單 15%、普通 30%、困難 40% 的真假比例會不會太煩或太安全；斜坡上真油桶會順著地面微傾、油桶人站得筆直，看不看得出破綻。在正式遊戲開車試 |
| 打擊啞彈 | 按住 E 拔出前提早放手、再拔一次，確認進度會重來。搬運時看前方順不順，靠牆或在 RV 內用 G 放下會不會卡住。從後坡板搬上車，送進回收機，看看回收材料值不值得冒險。重開後試手槍與不同速度的車撞。用 [dispatch_network_playground](../../tests/playgrounds/dispatch_network_playground.tscn) 的 `Strike` |
| 油桶人的追逐與倒數 | 在室內繞櫃子、繞轉角時牠會不會還是卡住或太容易跟丟；5 公尺開始倒數加上桶身抖動，看不看得出要爆了、來不來得及跑；追到最後看到的位置再縮回油桶夠不夠可怕。用 [bunker_playground](../../tests/playgrounds/bunker_playground.tscn)，Esc → Playground 的 `Barrel Man` |
| Demo 的起點 | RV 停在第一座中繼站的路斷掉的地方，離大門 180 公尺，霧裡只看得到樹林後面塔頂三盞紅燈。聽完歡迎詞和主管接話，會不會把「車輛需要修理」誤當成 Demo 的任務（車仍完好），能不能跟著畫面指令往紅燈走；會用走的還是硬開過去；拿完物資再走回 RV 會不會太遠。距離是 [dispatch_demo_profile.gd](../../tests/playgrounds/support/dispatch_demo_profile.gd) 的 `HOME_WALK`。用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Wake on the print bed` |
| Demo 地堡的遭遇 | Raker 睡在淹水房西側通道後的死路，拿物資時沒有動靜，帶著物資走回淹水房時牠才從通道走出來、盯著看、再追：回程遇到牠夠不夠意外、會不會太晚或太像安排好的；進淹水房時有沒有一眼看到牠；衝刺穿過的人只瞥見牠、聽牠從後面追來，夠不夠清楚；沒拿物資就先撞見牠、把牠吵醒，會不會打亂節奏；只拿一件就逃，要再下去面對牠一次會不會太煩；一路逃回門口夠不夠驚險，會不會覺得牠忽快忽慢；反應慢或轉錯彎時逃不逃得掉；關門後的撞門聲像不像撞門。兩隻油桶人都不在主路線上，四處搜的時候不小心撞見夠不夠意外；疊印睡在 B3 自然生成的位置（離樓梯約 39 公尺的大房間）：在 B2 怎麼跑都吵不醒牠，只有搬大獎、啟動發電機或下到 B3 才會，牠還有沒有存在感，偶爾和 Raker 一起追會不會太亂；一隻油桶人在 B3 最深處，走到底值不值得；B3 值不值得下去看。用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Wake on the print bed` |
| Demo 的主管指令 | 用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 從醒來玩到交貨或直接離站：等文字變暗後還看不看得清楚，追逐結束時指令有沒有回來，只看指令能不能找到鋼門、回收材料、製作電池和交膠帶；右側提示有沒有依操作換下一步，按 J 能不能整塊隱藏；瞄準兩個終端時能不能分清 Radar 和 Vehicle Terminal |
| Demo 的測向定位 | 用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Battery ready, before the drive`：坐上駕駛座、開啟 [Radar](../systems/items.md#radar)，只照畫面轉向南方，確認開場尚未鎖定、鎖定後按 Enter 能定位，按 Esc 關閉後能不能依指令找對路；試開車，確認提示會逐步換成發動、放手煞、油門與轉向，開動後收起，轉速高時提醒升檔，路盡頭提醒煞車與離座 |
| 打雷 | 近雷夠不夠嚇人、會不會太亮或太吵；聲音聽不聽得出從哪一側來；一陣一陣的節奏與一兩分鐘的安靜合不合適；車內與室內聽起來夠不夠悶。用 [weather_playground](../../tests/playgrounds/weather_playground.tscn) 的 `Thunderstorm` 場景，Esc → Playground 按 `Close strike` 等按鈕 |
| 巨人只追車才奔跑 | 徒步被追時，大步走來夠不夠有壓迫感；衝刺拉得開、體力用完又被追近的節奏好不好；密林裡撞樹減速後會不會太好逃。車子起步與停下時，跑與走的切換自不自然。速度是 [slender_speaker_settings.gd](../../enemies/slender_speaker/slender_speaker_settings.gd) 的 `walk_chase_speed` |
| 巨人邊走邊掃視 | 遠看認不認得出牠在左右找人；牠看另一側時，來不來得及溜過去；側面更容易被發現，會不會覺得不公平。幅度、速度與停頓是 [slender_speaker_settings.gd](../../enemies/slender_speaker/slender_speaker_settings.gd) 的 `scan_` 開頭各值。用 [monster_audio_playground](../../tests/playgrounds/monster_audio_playground.tscn) 的 `Slender Speaker` |
| 巨人砸行駛中的車 | 一塊完整的車板要挨兩拳才掉：第一拳打中後看不看得出車板受損，兩拳之間約五秒的間隔夠不夠有壓迫感；車子剛起步時第一拳會落空，像不像被你甩開，還是像沒打準；加速逃跑時兩拳可能落在不同車板上，會不會覺得牠砸不動車。用 [slender_speaker_playground](../../tests/playgrounds/slender_speaker_playground.tscn) 加 `-- --mode=5` |
| Demo 廢棄站的最後一段路 | 路在離大門 181 公尺處斷掉，廢棄站沒有亮燈，霧裡看不到大樓：下車後知不知道要往前直走，會不會走偏；打擊下抱著電池走這段會不會太久；硬把 RV 開到門口的話，結尾遇到巨人還夠不夠緊張。用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `At the end of the road` |
| Demo 結尾的巨人 | 出站時霧變濃，只看得到 38 公尺：找不找得到回 RV 的路；看不見巨人時，聽不聽得出旋律和腳步越來越近、從哪一側來；約 35 公尺處的巨大淡影夠不夠嚇人；頭掃過來發現你、邊走邊轉身追來的那一刻順不順；從約 22 到 27 公尺外開始追，來不來得及反應。距離在 [giant_entrance.gd](../../tests/playgrounds/support/giant_entrance.gd) 最上方。回到駕駛座時，確認能從引擎警示看出車子故障，嘗試發動時是否清楚知道開不走。用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Station supplied` |
| Demo 結尾的隔天 | 主控台等製造台的三行和跳一天的時間戳，看不看得出過了一天；房車被炸後，飛出來的身體看不看得出是自己，接失敗畫面時知不知道為什麼結束。用 [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Station supplied` |
| 打擊期間的重印 | REPRINT DENIED 停的那一拍像不像遊戲結束；後面三行看不看得懂主管想關製造台卻連不上；醒來後知不知道打擊還沒解除。用 [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn) 的 `RV that can reprint`，Esc → Playground 按 `Strike` 再按 `Send a round now` |
| 打擊期間進出建築 | 進門時警報斷掉像不像失去訊號，會不會以為打擊解除了；室內的安靜夠不夠喘息；出門警報恢復時有沒有壓迫感。用 [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn)，Esc → Playground 按 `Strike` 再進出中繼站 |
| 燈塔巨人 | 夜裡遠處的光柱是否醒目，巡邏的光是否像隨意到處照、碰巧才照到人，光柱掃到附近時能否及時避開，光柱掃到人後停頓、轉回來找的過程是否自然不黏人，背後開燈不被發現是否合理，被光掃過都有反應，開燈 0.7 秒和關燈 1.5 秒鎖定，整體難度是否剛好，跑出光柱後持續被追能否靠掩護脫身，徒步被踩時能否看懂要在腳落下時停住或轉向。簡單、普通、困難三檔的數值是否合適（Esc → Playground 最上面切換，下面的滑桿調整），試玩定案後才接上遊戲難度。車頂只破一格時能否看懂牠在瞄準自己、及時閃避或跳車，換位置後牠猜的藏身處是否合理，踩垮車頂的力道、聲音與近處電流聲和腳步聲夠不夠。數值在 [lighthouse_giant_settings.gd](../../enemies/lighthouse_giant/lighthouse_giant_settings.gd)，出現機率在 [lighthouse_giant_spawns.gd](../../world/terrain/lighthouse_giant_spawns.gd)。用 [lighthouse_giant_playground](../../tests/playgrounds/lighthouse_giant_playground.tscn)，Esc → Playground 換場景、距離、燈光與時間 |
| 受傷減速、倒退與墜落傷害 | 挨打後和低血量時走路、轉視角會不會太黏或太不明顯，血少時還逃不逃得掉；倒退速度順不順；從屋頂、梯子、土丘跳下和不同車速跳車的扣血合不合理；房車劇烈顛簸時站在車內不應扣血 |
| 平板雜訊與調準聲 | 收起平板後沒有節目的地方完全安靜，會不會讓人以為壞了，重新展開有沒有立刻聽到沙沙聲；對準時穩定音停一下再淡掉聽不聽得出已經調到；駕駛座平板一開始就開著聲音會不會嫌吵 |
| 收聽跟著訊號 | 鎖定中繼站後開車經過、把扇區轉去測別的方向，聲音會不會照播；中繼站 300 公尺內只調頻率就聽到合不合理；離開範圍時突然斷掉會不會突兀 |
| 頻段節目表 | **音樂還沒有，輪到歌曲時只有真空期，所以頻段大半時間安靜，不是壞掉。** 真空期（訊息後 30 秒到 2 分鐘、歌曲後 3 到 6 分鐘）會不會太長、真空期對準時知不知道已經調到；普通頻段比中繼站悶、比主管舊，聽不聽得懂；摩斯碼與故障重複會不會煩；線索懂不懂要從發訊地點算方位；名冊念一輪將近五分鐘會不會太久；中繼站偶爾報巨人聽不聽得出是真的。用 [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn)，Esc → Playground 的 `Station radio` 可以跳段、指定段落並看剩餘秒數 |
| 主管只講重要的事 | 沒事時調度喇叭完全安靜，會不會讓人以為壞了；起霧與天黑的提醒時機對不對；離開開局中繼站後那句「這台車原本是上一號的」聽不聽得懂；巨人進到 500 公尺內時有三分之一機率被念成正常運作的單位，夠不夠詭異、會不會太常聽到；範圍外提醒斷續得剛不剛好。台詞用 [dispatch_speaker_playground](../../tests/playgrounds/dispatch_speaker_playground.tscn) 逐句試聽，時機要在主世界開車才遇得到 |
| 調度室繳交口的三步操作 | 開艙蓋、按 G 或 E 放進去、看著艙蓋按 E 關上，順不順手，會不會放完想關卻又拿了回來；開關的速度會不會嫌慢；連送好幾件時的節奏；送錯被吞掉時看不看得懂、會不會太狠；大小限制合不合理。用 [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn)，Esc → Playground 的 `Delivery port` |
| 檢查點檔名跟著版本 | 主世界按 F6 再按 F9 能存能讀。檔名現在跟著 `Checkpoint.VERSION`，舊的 `rv_checkpoint_v8.save` 不會再被讀取 |
| 地堡往返測試場 | [poi_instance_playground](../../tests/playgrounds/poi_instance_playground.tscn) 開場就在真實地堡入口前；F7 的外觀視角看不看得到門面，F6 往返後停在戶外、場景不關閉。自動的 `--replay` 已通過，這兩個按鍵沒人按過 |
| 車上設備貼圖加上 mipmap | 走動、轉頭時看合成台、置物箱、床鋪、駕駛座、絞盤和訓練終端機的烤漆還會不會閃爍；遠看是否糊掉，儀表與螢幕細節是否仍清楚 |
| 道具箱的新外觀與介面 | 軍用鐵皮箱在車內白天和夜裡看不看得清楚、跟其他設備搭不搭；左右兩欄圖示格順不順手，連點時會不會多搬了下一件；光看圖示認不認得出東西 |
| 高速爆胎失控 | 爆的那一下夠不夠嚇人（聲音、震動、方向盤被扯）；前輪扯向一側、後輪甩尾分不分得出來；鍵盤反打加鬆油門救不救得回來，會不會太難或太簡單；重踩煞車有沒有明顯更糟；時速 40 公里以下是否只是偏向。用 [rv_handling_playground](../../tests/playgrounds/rv_handling_playground.tscn) 加 `--station=7`，Esc → Playground 選輪胎與車速後按 `Run up and burst` |
| 比人高的草 | 草叢從遠處看像不像成片的草原、邊緣與踩過的小徑自不自然；走進去擋視線的程度會不會太煩，貼近鏡頭的草葉會不會怪；蹲在裡面躲巨人有沒有效、好不好懂；沙沙的腳步聲（剪自樹林風聲）像不像草；開車壓過留下的倒伏痕跡。用 [grid_streaming_playground](../../tests/playgrounds/grid_streaming_playground.tscn) 的 `--seed=42 --at=215,-702` 直接到草叢邊 |
| 夜裡的車窗訪客 | 拍窗聲夠不夠輕、聽不聽得出方向；轉頭看到臉時嚇不嚇人、會不會太亮或太暗；退走的速度；早上的手印明不明顯。用 [window_scare_playground](../../tests/playgrounds/window_scare_playground.tscn)：Esc → Playground 選窗，按 Visit 或 Prints only，關選單後轉頭看，再按 Morning 看手印、開 Heavy rain 看它洗掉（先開 Run the clock） |
| 死亡掉落背包物品 | 回到倒下的地方逐件撿回物品好不好玩，還是太費事；濃霧和黑暗中好不好找；物品會不會散得太遠。從標題畫面派出單位，或在 [派遣試玩版](../../tests/playgrounds/dispatch_demo_playground.tscn) 中確認掉落 |
| 手持導航終端 | 從主選單開新局。看得懂第一道指令、找得到物品箱裡的終端嗎；走到中繼站再走回來，只靠它找不找得到 RV；連線距離外的空心標記與 LAST RV 看不看得懂；夜裡和手電筒輪流拿會不會太煩；下車前會不會想先掃描地形；地圖寬 200 公尺夠不夠。數值在 [player_navigation.gd](../../player/player_navigation.gd) 與 [field_terminal_screen.gd](../../props/field_terminal_screen.gd) |

## 待辦

已知要做、還沒排進計畫的工作。行為不對的 bug 不放這裡，記在[已知問題](../../ISSUES.md)。

| 項目 | 說明 |
|---|---|
| 系統文件逐份改寫 | `docs/systems/` 各檔由舊文件合併而成，要逐份對照程式改寫成現況，刪掉日期、版本史與重複段落。一次一份。尚未改寫：`player`、`rv`、`enemies`；重構會動到的 `player`、`rv`、`enemies` 跟著對應的[重構](architecture-refactor.md)切片改 |
| 存檔重啟 | 2026-11-15 起凍結，規則見[存檔的凍結政策](../systems/saves.md#freeze-policy)。以下任一條件先成立就重啟，一次把所有系統接進存檔：核心循環（開車、搜刮、製作、求生）穩定，或第一次讓別人試玩長時間的版本之前。條件成立時先跟使用者確認 |
| SAN 20 到 70 的幻覺 | SAN 在 20 到 70 之間時的輕微幻聽與幻覺，尚未製作。隨機驚嚇（例如窗外的人影）的出現速度要乘上 `PlayerSanity.strange_event_rate` |
| 一般座位與丟物手感 | 尚未製作 |
| 實體工作手冊 | 把操作手冊從野外終端搬到一本放在車上的實體手冊。上線時移除終端的右鍵閱讀，右鍵改成切換地圖遠近，見 [GDD 玩家](../../GDD.md#section-4)的手持導航終端。手冊的外觀與翻閱方式未定 |
| 中繼站鏈 | 依[找路與推進](../../GDD.md#section-9)規劃。[車載雷達](vehicle-radar.md)不標示中繼站身分。中繼站的密度跟著一起調整。另規劃測向接收機的分工。配額、各站需求、派遣螢幕與逾期打擊見[派遣系統](../systems/dispatch.md) |
| 在線站與廢棄站的室內差異 | 兩種站的家具與物資量目前相同；廢棄站再加積水與塌落的天花板 |
| 中繼站的遠景燈與電台情報 | 屋頂紅燈只在世界載入範圍內（約 300 公尺）看得到，要更遠得另做不隨區塊載入的光點。電台念附近的巨人見[頻段節目計畫](signal-programmes.md#各頻段念什麼) |
| 燈塔巨人抓人 | 用手把玩家從地上、車頂或踩破的車頂裡抓起來。模型已有五指與手臂骨架，伸手可用 Slender Speaker 的手臂 IK；抓取、掙脫與處決流程還沒做。設計見 [GDD 怪物](../../GDD.md) |
| 火箭彈的爆炸特效 | 目前借用油桶的火焰，要做自己的 |
| 廢車堵路重做 | 2026-12-26 使用者覺得效果不好，先停用。開關是 `WorldProfile.road_blockades()`，規則見[世界系統](../systems/world.md#road-events)。重做前先問使用者哪裡不好。現有版本用 [grid_streaming_playground](../../tests/playgrounds/grid_streaming_playground.tscn) 的 **Wreck gap** 與 **Blocked road** 看 |
| 月光與雲重做 | 2026-12-26 使用者覺得效果不好，先停用。開關是 `WorldAtmosphereProfile.moon_enabled`，規則見[環境系統](../systems/environment.md#moonlight)。重做前先問使用者哪裡不好。現有版本用 [weather_playground](../../tests/playgrounds/weather_playground.tscn) 的 `Moonlit drive` 看 |
| 公路事件 | 斷橋改道、前任派遣員的翻車與黑盒子、會響的電話亭、調度喇叭預告前方不通。現有的廢車、釘帶、油桶與油桶人已接到路段上，見[世界系統](../systems/world.md#road-events) |
| 設定檔統一管理 | 原 GitHub issue #30，只有標題沒有範圍；動工前先跟使用者確認要統一哪些設定 |
| 植被隨風擺動 | 樹、草與布料不隨風擺動，目前沒有任何擺動著色器，所有植被材質都要改；輕物件也不會被吹動。其他風的延伸方向在 [GDD 第 9 節](../../GDD.md#section-9) |
| 休眠 RV 不受側風 | 停到休眠的 RV 不跑 `_integrate_forces`，陣風來時不會晃，要等別的東西喚醒它；若試玩覺得停車時該晃，在底盤的物理步依風力喚醒 |
| 複雜模型 | 缺少的複雜模型都登記在同一份清單，有空再整批製作。目前是 11 件仍用基本形狀拼的廢料。清單、尺寸與外觀描述在 [image_to_3d.toml](../../art_source/image_to_3d.toml)，做法見[影像轉 3D 流程](../guides/image-to-3d-workflow.md)。使用者說開始就由 agent 整批製作，參考圖由 Codex 生成，新的 `asset.py` 還沒連上 ComfyUI 實際生成過 |
| 地堡地面入口造型 | 入口外觀是素面的水泥盒加平板門，缺少軍事設施的感覺。動工前需要一張參考圖 |
| 終端指令 | `cheat spawn`、`list`、`cheat freeze`、`camera thirdperson` 尚未實作 |
| 建築改用 kit | 既有建築仍各自用 11 套方塊函式（Orbit、Mile End、巨型避難所三套、避難所牆、POI kit、橋等），要逐棟改用[建築 kit](../guides/building-kit.md)並比較前後。Orbit 的青綠金黃配色不符 GDD 的冷灰低飽和，遷移時一併調整 |
| 建築貼圖重複 | kit 材質以單一照片貼圖平鋪，大面牆看得出重複；需要大尺度的明暗變化或第二層污漬 |
| 怪物套用外觀標準 | 依[角色與怪物指南](../guides/character-modeling.md)接著檢查油桶人、燈塔巨人、Slender Speaker。保留三者設計，只調整面數與表面。使用者可能改用指南的新流程重做其中幾隻，哪幾隻與順序未定。油桶人的腳本仍依賴已停用的 Blender MCP，動工時先改成背景腳本。 |
| [新怪物提案](monster-concepts.md) | 擔架班、跟腳、歸位員、清道夫、拆卸班、複誦者、點名員。附七張造型參考圖，玩法與製作順序待定 |
| 敵人 | 怪物在車內主動拆設備或拆出路線；群體遭遇節奏；場址的怪物刷新規則待重新設計（[GDD 第 9 節](../../GDD.md#section-9)） |
| 描邊 | 尚未決定要不要做。燈光已驗收，決定前先討論樣式 |
| 巨型避難所的最終美術 | 可完整自由遊玩，最終美術尚未製作 |
| 用道具堵門 | 大件道具完全塞死門口時，Raker 會一直頂著卻過不來。尚未決定這算不算玩家的堵門手段，還是牠該把道具撞開 |
| 地堡危險與 Raker | 尚未決定 Raker 走進帶電積水或蒸汽時會不會受傷，讓玩家能引牠過去 |
| 巨型避難所的樓層供電 | 漏水與閃爍的燈管已加入。尚未決定要不要套用地堡用機房恢復供電的做法 |
| 地堡內容讀取場址規劃 | 地堡的內容規則只讀室內布局與種子。要讓 `SitePlan` 的進出方式與狀態調整物資與遭遇預算，需另加入口 |
