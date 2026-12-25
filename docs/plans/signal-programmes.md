# 頻段節目與音樂

[計畫總覽](README.md) · [GDD 世界觀](../../GDD.md#世界觀) · [派遣系統](../systems/dispatch.md#supervisor-line-and-station-radio) · [平板](../systems/items.md#survey-tablet)

設計意圖在 GDD「每個頻段自己在播東西」。這裡只寫怎麼做、順序與驗收。音樂由另一個 agent 一首一首製作，每首各有一份 prompt，程式不必等它。先做 `empty_ballroom`、`closed_mall`、`training_tape`、`still_rooms` 四首，使用者聽過再決定留哪些、補哪些。娛樂節目（目前選定猜謎節目與晨間體操）的題目、聲音、曲子與長度也跟音樂一樣另外逐一討論，節目表已經留好位置，沒有內容時抽到的訊號只有載波。

## 現況

- [節目表](../systems/dispatch.md#programmes-on-the-bands)已實作：每個訊號依種子與接收機的時鐘播機器訊息、站台報告、摩斯碼或故障重複，段落之間是真空期。歌單是空的，輪到歌曲時只有真空期，所以頻段大半時間安靜。
- 行駛中不能展開平板，所以開車時聽到的一定是收起後的聲音。
- 駕駛座的平板預設開啟 `Audio`，手持平板關閉。
- `Station` 與 `Band` 匯流排只留很窄的頻段再加失真，適合人聲，會毀掉音樂。兩者的聲音都降速播放，音樂不能共用那個播放器。

## 主管只講重要的事

內容分配見 GDD「主管自己送上門，頻段要自己去找」。主管不再抽選例行台詞，每句話都由事件觸發。

1. 起霧與天黑改成狀況發生時提醒一次。
2. 上一任那句每局只播一次，在離開開局避難所後播：`unit kilo four six . status lost . vehicle assigned to unit kilo four seven .`，編號取自 `DispatchNetwork.unit`。
3. 巨人的誤報：每隻巨人第一次進入 RV 周圍一定距離時抽一次，起始機率三分之一，抽中就播，之後不再為牠抽。距離與機率放進資源檔。例：`warning unit sierra four . ahead . status nominal .`。不報距離，因為遊戲只保留玩家周圍 `SlenderSpeakerSpawns.ACTIVE_DISTANCE` 內的巨人。
4. 以上三種提醒用識別音開頭，在範圍外會斷續；配額、需求與打擊照舊，每個字都清楚。
5. 第 2 階段完成時，刪掉 [BroadcastSchedule](../../core/audio/broadcast_schedule.gd) 的例行抽選與念錯編號的異常。台詞移到頻段；「前方道路暢通／封閉」與中繼站狀態直接刪除，前者是亂編的，後者派遣螢幕上已經有。在那之前先保留，否則遊戲裡沒有地方念守則。

驗收：沒有事件時主管完全不說話；起霧與天黑各提醒一次，不重複；附近沒有巨人時絕不播巨人那句，同一隻不播第二次；配額、需求與打擊的內容不受誤報影響。

## 第 3 階段：接上音樂

1. 歌曲放在 `assets/audio/signal_music/`，單聲道 OGG、不循環，旁邊的 `README.md` 記來源與授權。工程檔放 `art_source/music/signal_music/`。
2. 新增音樂專用的匯流排，頻寬比 `Station` 寬（先試 250 到 4000 Hz）並帶輕微失真，送往 `Voice`，跟平板其他聲音一起受 `Effects` 音量控制。
3. 把歌加進 [signal_profile.tres](../../core/audio/signal_profile.tres) 的 `songs`，節目表就會排出歌曲段落（`Segment.song` 是第幾首）。SurveyMonitor 加一個原速的音樂播放器，從節目表給的位置開始播。收訊變差時跟人聲一樣淡出。
4. 對齊音量：在駕駛座、一般車速下聽得清楚，但巨人的旋律和打擊警報仍蓋得過它。

驗收：調到歌的中間從中間播；主管插播後，平板從節目當下的位置繼續；修好第一座站後走回車上，平板在播報告或歌；離開車廂後聲音變悶並隨距離消失。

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
- 每階段同步更新[派遣系統](../systems/dispatch.md)、[平板](../systems/items.md#survey-tablet)與[聲音說明](../../assets/audio/README.md)。

## 不做

不加新喇叭，主管專線不播音樂，歌曲不報幕，不做廣播劇與念家書，不把節目狀態寫進存檔。求救錄音等據點能放出發送者後再做。
