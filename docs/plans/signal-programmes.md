# 頻段節目與音樂

[計畫總覽](README.md) · [GDD 世界觀](../../GDD.md#世界觀) · [派遣系統](../systems/dispatch.md#supervisor-line-and-station-radio) · [平板](../systems/items.md#radar)

設計意圖在 GDD「每個頻段自己在播東西」。這裡只寫怎麼做、順序與驗收。音樂由另一個 agent 一首一首製作，每首各有一份 prompt，程式不必等它。先做 `empty_ballroom`、`closed_mall`、`training_tape`、`still_rooms` 四首，使用者聽過再決定留哪些、補哪些。娛樂節目（目前選定猜謎節目與晨間體操）的題目、聲音、曲子與長度也跟音樂一樣另外逐一討論，節目表已經留好位置，沒有內容時抽到的訊號只有載波。

## 現況

- [節目表](../systems/dispatch.md#programmes-on-the-bands)已實作：每個訊號依種子與接收機的時鐘播機器訊息、站台報告、摩斯碼或故障重複，段落之間是真空期。歌單是空的，輪到歌曲時只有真空期，所以頻段大半時間安靜。
- [主管的提醒](../systems/dispatch.md#supervisor-line-and-station-radio)已實作：只在起霧、天黑、離開開局避難所與誤認巨人時開口，不再有例行台詞。
- 行駛中不能展開平板，所以開車時聽到的一定是收起後的聲音。
- 駕駛座的平板預設開啟 `Audio`，手持平板關閉。
- `Station` 與 `Band` 匯流排只留很窄的頻段再加失真，適合人聲，會毀掉音樂。兩者的聲音都降速播放，音樂不能共用那個播放器。

## 開車時換台

設計已定案，還沒做，不必等音樂。意圖見 GDD「開車時用一個鍵換台」。

1. **按鍵。** 新增駕駛用的輸入動作，預設 Tab，放開時才判斷短按或長按（約半秒）。坐在駕駛座就有效，停著或行駛都能按。選單、終端或平板展開時不作用，按住 Alt 時不算。不做 Shift+Tab 反向，那是 Steam 介面的快捷鍵。徒步時 Tab 沒有功能。
2. **換台。** [SignalSurvey](../../core/signal_survey.gd) 依頻率找下一個在收訊距離內的訊號，不看扇區與增益，把 `frequency` 設成它的精確頻率並直接跟著它（`followed`）。扇區、寬度與增益不變，也不記錄方位。沒有別的訊號時只響一小段沙沙聲，頻率不變。
3. **開關。** 控制的是儀表板平板的 `Audio`，跟展開畫面的開關是同一個狀態。關閉時響一下短促的開關聲，天線照常收訊。平板被拆走、待機或失聯時，按鍵沒有作用。
4. **小螢幕。** [平板畫面](../../props/survey_display.gd)左下角用深色底加一格：開著顯示頻率，關著顯示暗色的 `OFF`，失聯時跟地圖一起變暗。字高約為畫面的七分之一，從駕駛座看得清楚才算完成。
5. **搜索範圍。** 現在只畫目前頻率的範圍。改成全部未定位完的都畫，目前頻率照舊，其他只畫暗框。試玩覺得亂，再限制成最近幾筆。
6. **連帶修改。** 駕駛按鍵提示、README 的操作表與車上的操作手冊加上這個鍵。[駕駛操控測試場](../../tests/playgrounds/rv_handling_playground.gd)不再用 Tab 開選單，只留 Esc。

驗收：不對準扇區也能換台並聽到節目；換台後正在找的範圍仍在地圖上；關閉再打開時頻率不變；附駕駛座截圖確認頻率讀得清楚。試玩時判斷連按幾次都遇到真空期會不會煩，會的話改成優先停在正在播的訊號。

## 分段的命令與紀錄

已定案，還沒做。意圖見 GDD「戰時的命令還在下」。現在每個訊號永遠只念 [signal_profile](../../core/audio/signal_profile.gd) 裡的一句。

- `orders` 與 `past` 改成一組一組的短篇，每組三到四段。同一組的單位編號、避難所代號等欄位只抽一次，各段共用。
- 同一個訊號永遠播同一組，第一段到最後一段連著講完，段與段之間停 10 到 20 秒，整組播完再安靜 2 到 4 分鐘，然後從頭。會輪流播歌的訊號也一次講完整組，再輪到歌。守則、線索、名冊與摩斯碼的長度和空檔不變。
- 故障設備仍取命令的第一句來重複。
- [節目表測試](../../tests/support/signal_programme_contracts.gd)加上：同組各段的編號一致、順序固定、每個字詞庫都有。

驗收：不換台聽完一組，聽得出是同一件事的經過。試玩時判斷整組後的安靜會不會太久。

### 故事

取代現有的 `orders` 與 `past`。`{unit}`、`{shelter}` 是隨機的字母加兩位數，`{station}` 是不存在的中繼站。使用者看過全部，先照這一版做。「彈藥」與「維修包」較弱，要精簡時先刪這兩組。

| 題材 | 各段 |
|---|---|
| 避難所 | `{shelter} . status open . power nominal . bodies three one two .`<br>`{shelter} . status closed . power nominal . bodies three one two .`<br>`{shelter} . status closed . power offline . bodies three one two .`<br>`evacuation of {shelter} complete . bodies received zero .` |
| 補給 | `all units . resupply arrival in six days .`<br>`all units . resupply arrival in two days .`<br>`all units . resupply arrival in zero days .`<br>`resupply complete . supplies received zero .` |
| 替換 | `unit {letter} {digit} four . status lost . replacement assigned .`<br>`unit {letter} {digit} five . status lost . replacement assigned .`<br>`unit {letter} {digit} six . status lost . replacement assigned .`<br>`unit {letter} {digit} seven . delivery received . status lost .` |
| 任務進度 | `mission progress nominal . units active nine six .`<br>`mission progress nominal . units active four one .`<br>`mission progress nominal . units active three .`<br>`mission progress nominal . units active zero .` |
| 求電池 | `{shelter} . demand received . battery .`<br>`{shelter} . demand denied . power nominal .`<br>`{shelter} . power offline .`<br>`{shelter} . demand completed .` |
| 沒有回應 | `{unit} . report status .`<br>`{unit} . report status .`<br>`{unit} . no response received . status nominal .` |
| 沒有車 | `{unit} . vehicle lost .`<br>`{unit} . replacement vehicle denied .`<br>`{unit} . assignment overdue .`<br>`{unit} . delivery received . vehicle not required .` |
| 天氣 | `forecast . heavy rain in eight hours . evacuation route open .`<br>`forecast . heavy rain in two hours . evacuation route closed .`<br>`forecast . clear . evacuation route open . units active zero .` |
| 不要偏離 | `all units . maintain assigned route . do not deviate .`<br>`all units . road blocked . maintain assigned route .`<br>`all units . road lost . maintain assigned route .`<br>`all units . route ends . do not deviate .` |
| 嘉獎 | `{unit} . delivery received . commendation one .`<br>`{unit} . delivery received . commendation two .`<br>`{unit} . status lost . commendation three .`<br>`{unit} . status lost . commendation four .` |
| 不存在的站 | `{unit} . proceed to {station} .`<br>`{station} . status offline . {unit} . proceed .`<br>`{station} . status abandoned . {unit} . proceed .`<br>`{unit} . arrival overdue .` |
| 死亡證明 | `{unit} . death report received .`<br>`{unit} . death report unverified . assignment active .`<br>`{unit} . report death immediately .`<br>`{unit} . no report received . death denied .` |
| 彈藥 | `{unit} . demand received . ammunition .`<br>`{unit} . demand authorized . ammunition .`<br>`{unit} . delivery complete . ammunition box one . ammunition zero .` |
| 容量 | `{shelter} . capacity two zero zero . bodies one eight zero .`<br>`{shelter} . capacity two zero zero . bodies four five zero .`<br>`{shelter} . capacity two zero zero . entry denied .`<br>`{shelter} . capacity nominal . bodies two zero zero .` |
| 燈 | `{shelter} . lights offline until evacuation complete .`<br>`{shelter} . evacuation in two days . lights offline .`<br>`{shelter} . evacuation complete . lights restored . bodies zero .` |
| 有人進來 | `{shelter} . unauthorized entry . level one .`<br>`{shelter} . unauthorized entry . level two .`<br>`{shelter} . unauthorized entry . level three .`<br>`{shelter} . entry authorized .` |
| 重印 | `{unit} . reprint authorized .`<br>`{unit} . reprint complete . bodies one .`<br>`{unit} . reprint complete . bodies two .`<br>`{unit} . file corrected . bodies one .` |
| 任務期限 | `all units . mission ends in three zero days .`<br>`all units . mission ends in three zero days .`<br>`all units . mission ends in three zero days . days active nine nine nine nine .` |
| 維修包 | `{unit} . engine offline . repair kit required .`<br>`{unit} . repair kit authorized . proceed to {station} .`<br>`{unit} . no arrival . repair kit refused .` |
| 回收 | `all units . recover materials along assigned route .`<br>`all units . recover parts along assigned route .`<br>`all units . recover bodies along assigned route .`<br>`salvage complete . materials restored .` |

### 守則

保留現有兩條，再加下面四條。`off`、`underground`、`run`、`approach`、`unmarked`、`barrels` 要補進[詞庫](../../assets/audio/dispatch_voice/README.md)。怪物的行為改了，守則要跟著改，因為守則永遠是真的。

| 守則 | 根據 |
|---|---|
| `survival rules . heavy fog . remain in relay coverage .` | Slender Speaker 不進在線站的涵蓋範圍 |
| `survival rules . dark hours . all lights off .` | 燈塔巨人會被燈光引來 |
| `survival rules . underground . do not run .` | 疊印與 Raker 聽得到跑步聲 |
| `survival rules . do not approach unmarked barrels .` | Barrel Man 偽裝成油桶 |

## 第 3 階段：接上音樂

1. 歌曲放在 `assets/audio/signal_music/`，單聲道 OGG、不循環，旁邊的 `README.md` 記來源與授權。工程檔放 `art_source/music/signal_music/`。
2. 新增音樂專用的匯流排，頻寬比 `Station` 寬（先試 250 到 4000 Hz）並帶輕微失真，送往 `Voice`，跟平板其他聲音一起受 `Effects` 音量控制。
3. 把歌加進 [signal_profile.tres](../../core/audio/signal_profile.tres) 的 `songs`，節目表就會排出歌曲段落（`Segment.song` 是第幾首）。SurveyMonitor 加一個原速的音樂播放器，從節目表給的位置開始播。收訊變差時跟人聲一樣淡出。
4. 對齊音量：在駕駛座、一般車速下聽得清楚，但巨人的旋律和打擊警報仍蓋得過它。

驗收：調到歌的中間從中間播；主管說完話後，平板從節目當下的位置繼續；修好第一座站後走回車上，平板在播報告或歌；離開車廂後聲音變悶並隨距離消失。

## 第 4 階段：試玩調整

[中繼站路線試玩場](../../tests/playgrounds/relay_run_playground.tscn)的 Esc → Playground 已能跳到下一段、指定段落種類，並顯示目前段落與剩餘秒數。比例與秒數都在 [signal_profile.tres](../../core/audio/signal_profile.tres)。請使用者判斷：

- 真空期會不會太長或太短，歌出現時是否覺得驚喜。
- 引擎聲下聽不聽得清旋律，會不會跟巨人搞混。
- 真空期調準時，聽不聽得出已經對到。
- 修好第一座站後，有沒有注意到平板在播歌。
- 聽到線索時，懂不懂方位要從發訊地點算起。
- 收起平板後的完全安靜會不會讓人以為壞了。

## 第 5 階段：真人錄音

規則見 GDD「真人的聲音只在頻段上」。主管原本的兩句真人插話已刪除，在這裡重做。

1. 節目表新增錄音段落，只有少數訊號會抽到。同一個訊號永遠播同一段。
2. 先寫不求救的短片段，每個說話的人用不同聲音，附字幕，不放網路識別音。
3. 求救內容等據點能放出還在播的錄音機與它的主人後再加。

驗收：同一訊號重聽是完全相同的錄音；主管的喇叭上聽不到任何真人聲音。

## 測試與文件

- 節目表的規則由 [signal_programme_contracts](../../tests/support/signal_programme_contracts.gd) 檢查，平板的播放由 [test_open_world](../../tests/test_open_world.gd) 的收音段落檢查。加入歌曲時，移除「歌單是空的」那條斷言。
- 改到平板聲音時，另跑 `test_item_player` 與 `test_player_ui_physics`；中繼站報告有動到時再跑 `test_poi_transition_persistence`。
- 每階段同步更新[派遣系統](../systems/dispatch.md)、[平板](../systems/items.md#radar)與[聲音說明](../../assets/audio/README.md)。

## 不做

不加新喇叭，主管專線不播音樂，歌曲不報幕，不做廣播劇與念家書，不把節目狀態寫進存檔。求救錄音等據點能放出發送者後再做。
