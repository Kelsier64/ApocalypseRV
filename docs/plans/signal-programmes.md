# 頻段節目與音樂

[計畫總覽](README.md) · [GDD 世界觀](../../GDD.md#世界觀) · [派遣系統](../systems/dispatch.md#supervisor-line-and-station-radio) · [平板](../systems/items.md#survey-tablet)

設計意圖在 GDD「每個頻段自己在播東西」。這裡只寫怎麼做、順序與驗收。音樂由另一個 agent 一首一首製作，每首各有一份 prompt，程式不必等它。先做 `empty_ballroom`、`closed_mall`、`training_tape`、`still_rooms` 四首，使用者聽過再決定留哪些、補哪些。

## 現況

- [SurveyMonitor](../../props/survey_monitor.gd) 只替在線的中繼站播一段循環的站台報告。其他據點只有沙沙聲和一直響的調音聲。
- 收起平板後，沙沙聲和調音聲照播。行駛中不能展開平板，所以開車時聽到的一定是收起後的聲音。
- 平板的 `Audio` 預設關閉（[SurveyAntenna](../../equipment/survey_antenna.gd) 的 `listener` 是空的）。不改的話，多數玩家不會聽到任何節目。
- 收聽跟測向共用同一次取樣（[SignalSurvey](../../core/signal_survey.gd)），訊號一離開扇區就沒有聲音。扇區固定朝地理方位，開過據點就斷。
- `Station` 匯流排只留約 620 到 2300 Hz 再加失真，適合人聲，會毀掉音樂。站台的聲音另以 `PITCH` 降速播放，音樂不能共用那個播放器。

## 移除手持短波收音機

不依賴其他階段。頻段的聲音只從平板出來，主管的聲音只從車上與建築的設備出來。

1. 刪除 `Shortwave Radio` 的場景、腳本、定義、配方、圖示、模型、音效與 `art_source/shortwave_radio/`，並從配方清單、搜刮表、[存檔白名單](../../core/save_scene_catalog.gd)、玩家操作與測試移除。含有它的舊存檔會讀不進來，直接刪掉。
2. 廢料 `Broken Shortwave Radio` 是另一件物品，保留。
3. 同步改寫[物品](../systems/items.md#shortwave-radio)、[物品目錄](../systems/item-catalog.md)、[RV](../systems/rv.md#onboard-dispatch-speaker)、[經濟](../systems/economy.md)、[場址](../systems/poi.md)、[聲音說明](../../assets/audio/dispatch_speaker/README.md)與 GDD 的合成清單。

驗收：遊戲裡做不出、也撿不到手持收音機；車上喇叭與字幕照常。

## 主管只講重要的事

內容分配見 GDD「主管自己送上門，頻段要自己去找」。主管不再抽選例行台詞，每句話都由事件觸發。

1. 起霧與天黑改成狀況發生時提醒一次。
2. 上一任那句每局只播一次，在離開開局避難所後播：`unit kilo four six . status lost . vehicle assigned to unit kilo four seven .`，編號取自 `DispatchNetwork.unit`。
3. 巨人的誤報：每隻巨人第一次進入 RV 周圍一定距離時抽一次，起始機率三分之一，抽中就播，之後不再為牠抽。距離與機率放進資源檔。例：`warning unit sierra four . ahead . status nominal .`。不報距離，因為遊戲只保留玩家周圍 `SlenderSpeakerSpawns.ACTIVE_DISTANCE` 內的巨人。
4. 以上三種提醒用識別音開頭，在範圍外會斷續；配額、需求與打擊照舊，每個字都清楚。
5. 第 2 階段完成時，刪掉 [BroadcastSchedule](../../core/audio/broadcast_schedule.gd) 的例行抽選與念錯編號的異常。台詞移到頻段；「前方道路暢通／封閉」與中繼站狀態直接刪除，前者是亂編的，後者派遣螢幕上已經有。在那之前先保留，否則遊戲裡沒有地方念守則。

驗收：沒有事件時主管完全不說話；起霧與天黑各提醒一次，不重複；附近沒有巨人時絕不播巨人那句，同一隻不播第二次；配額、需求與打擊的內容不受誤報影響。

## 第 1 階段：雜訊與調準聲

不需要音樂，可以先做。

1. 平板知道自己是否正被操作（[SurveyPanel](../../props/survey_panel.gd) 開著）。只有操作時才播沙沙聲與調音聲；收起後只播節目。
2. 鎖定後，穩定的調音聲多留一兩秒再淡掉。改變頻率、扇區或增益後重新計算。
3. 駕駛座的平板預設開啟 `Audio`。手持平板維持關閉，一台接收機仍只有一台平板出聲。

驗收：收起平板後，沒有節目的據點完全無聲；重新展開立刻恢復沙沙聲。真空期調準時聽得到穩定音，之後變安靜。關掉 `Audio` 全部靜音。

## 收聽跟著訊號

不需要音樂，可以跟第 1 階段一起做。

1. 收聽與測向分開判斷。鎖定一次後，接收機記住那個訊號，之後聲音只看距離與頻率，不看扇區；離開範圍、改頻率、斷電或待機才放掉。記錄方位、頻譜與波形維持現在的扇區規則。
2. 中繼站附近（先試 300 公尺）頻率對了就直接收聽，不必先鎖定。增益太高造成的過載不能把近處的收聽變糟。
3. 同頻率有兩個訊號時，繼續播已鎖定的那個。

驗收：開過據點後聲音不斷，直到離開範圍；把扇區轉去測別的方向時聲音不斷，但不能記錄原本那個訊號的方位。

## 第 2 階段：節目表

1. 新增純邏輯的節目表類別：輸入世界種子、訊號 ID 與時間，輸出現在是哪一段、播到哪裡、何時結束。用 `SitePlan.random_for` 的獨立 domain 抽選，不碰遊戲的亂數，也不讀據點種類。
2. 段落分成音樂、機器資訊、娛樂節目、摩斯碼、故障重複、只有載波。普通據點約三分之一有音樂，約十分之一是娛樂節目。在線中繼站輪流播站台報告與歌曲。廢棄站維持只有信標。
3. 每段後面接真空期，不連播兩首歌。比例、秒數放在一個資源檔，起始值：歌後 3 到 6 分鐘，資訊後 30 秒到 2 分鐘。
4. 節目時鐘放在接收機上，所有訊號共用，只在這次遊玩中有效，不進存檔。只有遊戲暫停時停住。主管說話時平板靜音，節目照走，講完後從節目當下的位置繼續，不補播也不重來。
5. 機器資訊用現有詞庫與 [BroadcastSchedule](../../core/audio/broadcast_schedule.gd) 的模板寫法拼出戰時的命令、避難所狀態、撤離路線與預報，不必新錄單字。同一個訊號永遠念同一則。摩斯碼由程式產生。站台報告在每段開始時讀取當下需求。普通頻段的語音走自己的匯流排，頻寬比 `Station` 更窄、更悶，開頭不放識別音。內容見[各頻段念什麼](#各頻段念什麼)。
6. 玩家修好的第一座站保證先播站台報告，再播一首歌。那座站的節目從玩家走出大樓時開播，否則玩家還在樓裡歌就播完了；開播後跟其他訊號一樣自己走。
7. 歌單可以是空的：沒有歌時，音樂段落當成真空期，讓這一階段能單獨合併。

驗收：同一種子與時間得到同一段節目；換據點種類不影響抽選；不連播兩首歌；鎖定跨過真空期時，下一段從頭淡入；切走再切回，節目位置有往前走。

### 各頻段念什麼

意圖見 GDD「三種聲音各說一個時間」。機率與距離是起始值，放進資源檔。

- **中繼站報巨人。** 只報世界上已經生成的巨人，距離在該站的廣播範圍內，方位從站算起，每段最多一隻，有巨人時約三分之一的報告會加。例：`warning unit sierra four . status lost . two kilometers west .`。同一隻巨人的編號由牠的種子決定，主管的誤報也用同一個編號，玩家才對得起來。
- **戰時的過去。** 例：`shelter delta one four . status open . power nominal . bodies three one two .`、`forecast . heavy rain in six hours . evacuation route closed .`、`evacuation of shelter delta one four complete . bodies received zero .`
- **戰時的命令與紀錄。** 原本主管的例行台詞，單位與站代號由種子決定，站代號避開世界上真實的站。例：`all units . maintain assigned route . do not deviate . repeat . do not deviate . end of message .`、`attention unit oscar two two . proceed to relay station tango four . end of message .`、`all units . maintain vehicle . replacement vehicle not provided .`、`all units . recover materials along assigned route .`、`unit oscar two two . delivery received . commendation one .`、`unit oscar two two . status lost . replacement assigned .`、`all units . resupply arrival in zero days .`、`mission progress nominal . days active nine nine nine nine .`
- **晨間體操。** 用現有數字錄音數 `one two three four`，對齊音樂的拍子，不用 `WordBank.compose` 的固定間隔。數幾分鐘後在一輪中間斷掉，安靜很久，再從頭開始。第 3 階段跟音樂一起做，需要一首專用的曲子；在那之前抽到的訊號只有載波。
- **猜謎節目。** 需要真人聲音，在[第 5 階段](#第-5-階段真人錄音)做。
- **守則。** 約五分之一的資訊訊號固定念一則守則，沿用主管現有的兩句：`survival rules . do not look at white figures .`、`survival rules . do not light dark figures .`。離開局 6 公里內至少有一個守則訊號。不加「聽到音樂就開車」。
- **真線索。** 約十分之一的資訊訊號改念線索，用 `survey record` 開頭，跟過去的訊息分得開。只指向詞庫念得出的避難所與廢棄中繼站，距離由種子從真實場址查出，地點保證存在。例：`survey record . shelter delta one four . abandoned . three kilometers east . end of message .`
- **陣亡名冊。** 種子在離開局一定距離內（先試 15 公里）選定一個普通訊號，整個世界只有它播。編號從一號念到 `DispatchNetwork.unit` 的前一號，念完一輪約三分鐘。編號從 99 繞回 1 時改念完整的 99 個。例：`unit kilo four six . status lost .`

驗收：主管不念守則、例行命令、避難所狀態與路況；開局附近找得到守則訊號；中繼站報出的巨人真的在那個方位；線索指的地點存在，而且不是發訊地點自己；名冊最後一號永遠是玩家的前一號。

## 第 3 階段：接上音樂

1. 歌曲放在 `assets/audio/signal_music/`，單聲道 OGG、不循環，旁邊的 `README.md` 記來源與授權。工程檔放 `art_source/music/signal_music/`。
2. 新增音樂專用的匯流排，頻寬比 `Station` 寬（先試 250 到 4000 Hz）並帶輕微失真，送往 `Voice`，跟平板其他聲音一起受 `Effects` 音量控制。
3. SurveyMonitor 加一個原速的音樂播放器，從節目表給的位置開始播。收訊變差時跟人聲一樣淡出。
4. 對齊音量：在駕駛座、一般車速下聽得清楚，但巨人的旋律和打擊警報仍蓋得過它。

驗收：調到歌的中間從中間播；主管插播後，平板從節目當下的位置繼續；修好第一座站後走回車上，平板在播報告或歌；離開車廂後聲音變悶並隨距離消失。

## 第 4 階段：試玩調整

在[中繼站路線試玩場](../../tests/playgrounds/relay_run_playground.tscn)的 Esc → Playground 加上「跳到下一段」與「指定段落種類」，並顯示目前段落與剩餘秒數。請使用者判斷：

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
3. 猜謎節目：一個專用的主持人聲音加一段罐頭掌聲。一集三到四題，每題後固定空五秒，再說答對並放掌聲；題目只問戰時的日常，永遠不說答案。題目草稿待使用者確認，例：`For ten ration stamps: how many blankets does a family of four need?`（五秒）`That's correct!`
4. 求救內容等據點能放出還在播的錄音機與它的主人後再加。

驗收：同一訊號重聽是完全相同的錄音；猜謎的空檔裡完全沒有聲音；主管的喇叭上聽不到任何真人聲音。

## 測試與文件

- 擴充 [test_open_world](../../tests/test_open_world.gd) 的收音段落：節目表的重現性與規則、收起後無雜訊、主管插播後節目往前走。原本「收起平板後繼續播雜訊」與「主管說完後站台從頭播」的斷言要跟著新規則改。
- 平板預設開啟後，另跑 `test_item_player` 與 `test_player_ui_physics`；中繼站報告有動到時再跑 `test_poi_transition_persistence`。
- 每階段同步更新[派遣系統](../systems/dispatch.md)、[平板](../systems/items.md#survey-tablet)與[聲音說明](../../assets/audio/README.md)。

## 不做

不加新喇叭，主管專線不播音樂，歌曲不報幕，不做廣播劇與念家書，不把節目狀態寫進存檔。求救錄音等據點能放出發送者後再做。
